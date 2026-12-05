import 'dart:async';
import 'dart:io';

import '../held_notes.dart';
import '../virtual_midi/virtual_midi_port.dart';
import 'link_frames.dart';

enum ReceiveState { stopped, connecting, receiving }

// Plays a shared keyboard through a virtual MIDI input on this machine,
// connecting again whenever the link drops. Whenever it drops, or receiving
// stops, it lets go of what's held, so nothing is left sounding here.
class KeyboardReceiver {
  KeyboardReceiver({
    required this.port,
    required this.onLog,
    required this.onState,
  });

  final VirtualMidiPort port;
  final void Function(String message) onLog;
  final void Function(ReceiveState state) onState;

  final _held = HeldNotes();
  Socket? _socket;
  Completer<void>? _stopped;

  bool get running => _stopped != null && !_stopped!.isCompleted;

  // Until stop(). `locate` gives where the sharer is now (it may have come
  // back on another address or port), or null while it isn't to be found.
  // Throws when the virtual input can't be made.
  Future<void> run({
    required String name,
    required (String, int)? Function() locate,
  }) async {
    if (running) {
      return;
    }
    final stopped = _stopped = Completer();
    onState(ReceiveState.connecting);
    try {
      await port.open(name);
      onLog('Made the MIDI input "$name".');
      while (!stopped.isCompleted) {
        final where = locate();
        if (where != null) {
          try {
            await _receive(where.$1, where.$2);
          } on SocketException catch (e) {
            onLog('Could not reach ${where.$1}:${where.$2} (${e.message}).');
          } on FormatException catch (e) {
            onLog(e.message);
          }
          _releaseAll();
        }
        if (!stopped.isCompleted) {
          onState(ReceiveState.connecting);
          await Future.any([
            Future<void>.delayed(const Duration(seconds: 2)),
            stopped.future,
          ]);
        }
      }
    } finally {
      _socket?.destroy();
      _releaseAll();
      await port.close();
      if (!stopped.isCompleted) {
        stopped.complete();
      }
      onState(ReceiveState.stopped);
    }
  }

  void stop() {
    if (running) {
      _stopped!.complete();
      _socket?.destroy();
    }
  }

  Future<void> _receive(String host, int at) async {
    final socket = _socket = await Socket.connect(
      host,
      at,
      timeout: const Duration(seconds: 3),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    final reader = FrameReader();
    final done = Completer<void>();
    void end() {
      if (!done.isCompleted) {
        done.complete();
      }
    }

    Timer? watchdog;
    void watch() {
      watchdog?.cancel();
      watchdog = Timer(silentFor, () {
        onLog('$host stopped answering.');
        end();
      });
    }

    watch();
    Object? failure;
    socket.listen(
      (bytes) {
        watch();
        final wasGreeted = reader.greeted;
        final List<List<int>> messages;
        try {
          messages = reader.add(bytes);
        } on FormatException catch (e) {
          failure = e;
          end();
          return;
        }
        if (!wasGreeted && reader.greeted) {
          onLog('Connected to $host.');
          onState(ReceiveState.receiving);
        }
        for (final midi in messages) {
          if (midi.isNotEmpty) {
            _held.track(midi);
            port.send(midi);
          }
        }
      },
      onDone: end,
      onError: (Object _) => end(),
      cancelOnError: true,
    );
    await Future.any([done.future, _stopped!.future]);
    watchdog?.cancel();
    socket.destroy();
    _socket = null;
    if (failure != null) {
      throw failure!;
    }
    if (running && reader.greeted) {
      onLog('Lost $host.');
    }
  }

  void _releaseAll() {
    for (final message in _held.release()) {
      port.send(message);
    }
  }
}

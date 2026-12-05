import 'dart:async';
import 'dart:io';

import 'alsa_input.dart';
import 'aconnect_listing.dart';
import 'apple_midi_session.dart';
import 'held_notes.dart';

enum SenderState { stopped, joining, waitingForKeyboard, sending }

class SendOptions {
  const SendOptions({
    required this.host,
    required this.name,
    this.port = 5004,
    this.device,
  });

  final String host;
  final int port;
  final String name;

  // client:port; null for the first keyboard found.
  final String? device;
}

// Sends a keyboard to a Mac's session until stopped: invites until the
// session is there, waits for the keyboard while it's unplugged, starts again
// when the session ends. Whenever it stops sending it lets go of the keys and
// the pedal still held, so nothing is left sounding on the Mac.
class MidiSender {
  MidiSender({required this.onLog, required this.onState});

  final void Function(String message) onLog;

  // With what it's joining or sending: the Mac's address, the keyboard.
  final void Function(SenderState state, String detail) onState;

  final _held = HeldNotes();
  AppleMidiSession? _session;
  StreamSubscription<List<int>>? _sent;
  Completer<void>? _stopped;

  bool get running => _stopped != null && !_stopped!.isCompleted;

  // Until stop(); throws when the address can't be found or the Mac refuses.
  Future<void> run(SendOptions options) async {
    if (running) {
      return;
    }
    final stopped = _stopped = Completer();
    try {
      final host = await _resolve(options.host);
      while (!stopped.isCompleted) {
        final session = _session = AppleMidiSession(
          host: host,
          port: options.port,
          name: options.name,
          log: onLog,
        );
        onState(SenderState.joining, '${host.address}:${options.port}');
        onLog(
          'Inviting ${host.address}:${options.port} as "${options.name}"...',
        );
        await session.connect();
        if (stopped.isCompleted) {
          break;
        }
        final keyboard = await _keyboard(options.device, session);
        if (keyboard != null) {
          await _sendFrom(keyboard, session);
        }
        await _letGo();
        if (!stopped.isCompleted) {
          onLog('Starting again in 2 s.');
          await _pause(const Duration(seconds: 2));
        }
      }
    } finally {
      await _letGo();
      if (!stopped.isCompleted) {
        stopped.complete();
      }
      onState(SenderState.stopped, '');
    }
  }

  Future<void> stop() async {
    if (!running) {
      return;
    }
    _stopped!.complete();
    await _letGo();
  }

  Future<InternetAddress> _resolve(String name) async {
    final found = await InternetAddress.lookup(name);
    return found.firstWhere(
      (a) => a.type == InternetAddressType.IPv4,
      orElse: () => found.first,
    );
  }

  Future<void> _sendFrom(AlsaPort keyboard, AppleMidiSession session) async {
    onState(SenderState.sending, keyboard.name);
    onLog('Sending ${keyboard.name} (${keyboard.id}).');
    final sent = _sent = keyboardMessages(keyboard.id).listen((midi) {
      _held.track(midi);
      session.send(midi);
    });
    final why = await Future.any([
      sent.asFuture<void>().then(
        (_) => 'The keyboard was unplugged.',
        onError: (Object e) => 'The keyboard stopped: $e',
      ),
      session.ended.then((_) => 'The session ended.'),
      _stopped!.future.then((_) => ''),
    ]);
    if (why.isNotEmpty) {
      onLog(why);
    }
  }

  // The keyboard asked for (or the first), waiting for it while the session
  // lasts; null when the session ends or this stops first.
  Future<AlsaPort?> _keyboard(String? device, AppleMidiSession session) async {
    var told = false;
    while (session.connected && running) {
      // A port asked for by id may be any port.
      final keyboards = await listKeyboards(all: device != null);
      final found = device == null
          ? keyboards.firstOrNull
          : keyboards.where((k) => k.id == device).firstOrNull;
      if (found != null) {
        return found;
      }
      if (!told) {
        onState(SenderState.waitingForKeyboard, device ?? '');
        onLog(
          device == null
              ? 'Waiting for a MIDI keyboard to be plugged in...'
              : 'Waiting for $device to be plugged in...',
        );
        told = true;
      }
      await _pause(const Duration(seconds: 2));
    }
    return null;
  }

  Future<void> _pause(Duration duration) =>
      Future.any([Future<void>.delayed(duration), _stopped!.future]);

  Future<void> _letGo() async {
    await _sent?.cancel();
    _sent = null;
    final session = _session;
    _session = null;
    for (final message in _held.release()) {
      session?.send(message);
    }
    await session?.close();
  }
}

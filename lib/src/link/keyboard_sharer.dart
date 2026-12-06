import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../aconnect_listing.dart';
import '../alsa_input.dart';
import '../held_notes.dart';
import 'broadcast_addresses.dart';
import 'link_frames.dart';
import 'shared_keyboard.dart';

enum ShareState { stopped, waitingForKeyboard, sharing }

// Shares a keyboard with the Network MIDIs that connect: announces it on the
// network every second, sends every receiver each message, and when the
// keyboard goes or sharing stops lets go of what's held on their side.
class KeyboardSharer {
  KeyboardSharer({
    required this.onLog,
    required this.onState,
    required this.onReceivers,
    Future<List<AlsaPort>> Function({bool all})? keyboards,
    Stream<List<int>> Function(String port)? messages,
    Future<List<InternetAddress>> Function()? announceTo,
  }) : _keyboards = keyboards ?? listKeyboards,
       _messages = messages ?? keyboardMessages,
       _announceTo = announceTo ?? broadcastAddresses;

  final void Function(String message) onLog;

  // With the keyboard's name while sharing.
  final void Function(ShareState state, String detail) onState;
  final void Function(List<String> receivers) onReceivers;
  final Future<List<AlsaPort>> Function({bool all}) _keyboards;
  final Stream<List<int>> Function(String port) _messages;
  final Future<List<InternetAddress>> Function() _announceTo;
  List<InternetAddress> _targets = const [];

  final _held = HeldNotes();
  final _receivers = <Socket>{};
  late final _id = List.generate(
    8,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  ServerSocket? _server;
  RawDatagramSocket? _announcer;
  Timer? _beat;
  StreamSubscription<List<int>>? _keys;
  Completer<void>? _stopped;

  bool get running => _stopped != null && !_stopped!.isCompleted;

  int? get port => _server?.port;

  // Until stop(); throws when it can't listen on the network.
  Future<void> run({required String name, String? device}) async {
    if (running) {
      return;
    }
    final stopped = _stopped = Completer();
    try {
      final server = _server = await _listen();
      server.listen(_accept);
      _announcer = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
        ..broadcastEnabled = true;
      var keyboard = '';
      void announce() => _announce(name, keyboard, server.port);
      _targets = await _announceTo();
      var beats = 0;
      _beat = Timer.periodic(heartbeatEvery, (_) async {
        announce();
        _sendAll(heartbeat);
        // A hotspot or a cable may come up after sharing started.
        if (++beats % 5 == 0) {
          _targets = await _announceTo();
        }
      });
      announce();
      onLog('Shared as "$name", on port ${server.port}.');
      while (!stopped.isCompleted) {
        final found = await _keyboard(device);
        if (found == null) {
          break;
        }
        keyboard = found.name;
        announce();
        onState(ShareState.sharing, found.name);
        onLog('Sharing ${found.name} (${found.id}).');
        final keys = _keys = _messages(found.id).listen((midi) {
          _held.track(midi);
          _sendAll(frame(midi));
        });
        final why = await Future.any([
          keys.asFuture<void>().then(
            (_) => 'The keyboard was unplugged.',
            onError: (Object e) => 'The keyboard stopped: $e',
          ),
          stopped.future.then((_) => ''),
        ]);
        await keys.cancel();
        _keys = null;
        _releaseAll();
        keyboard = '';
        if (why.isNotEmpty) {
          onLog(why);
          // Never straight back: a keyboard that fails at once would spin.
          await Future.any([
            Future<void>.delayed(const Duration(seconds: 1)),
            stopped.future,
          ]);
        }
      }
    } finally {
      await _close();
      if (!stopped.isCompleted) {
        stopped.complete();
      }
      onState(ShareState.stopped, '');
    }
  }

  void stop() {
    if (running) {
      _stopped!.complete();
    }
  }

  // The usual port, so an address alone finds it; any port when it's taken.
  Future<ServerSocket> _listen() async {
    try {
      return await ServerSocket.bind(InternetAddress.anyIPv4, linkPort);
    } on SocketException {
      return ServerSocket.bind(InternetAddress.anyIPv4, 0);
    }
  }

  void _accept(Socket socket) {
    socket
      ..setOption(SocketOption.tcpNoDelay, true)
      ..add(magic);
    _receivers.add(socket);
    onLog('${socket.remoteAddress.address} connected.');
    _tellReceivers();
    socket.listen(
      (_) {},
      onDone: () => _drop(socket),
      onError: (Object _) => _drop(socket),
      cancelOnError: true,
    );
  }

  void _drop(Socket socket) {
    if (_receivers.remove(socket)) {
      onLog('${socket.remoteAddress.address} disconnected.');
      socket.destroy();
      _tellReceivers();
    }
  }

  void _tellReceivers() =>
      onReceivers([for (final s in _receivers) s.remoteAddress.address]);

  void _sendAll(Uint8List bytes) {
    for (final socket in _receivers.toList()) {
      try {
        socket.add(bytes);
      } on Object {
        _drop(socket);
      }
    }
  }

  void _releaseAll() {
    for (final message in _held.release()) {
      _sendAll(frame(message));
    }
  }

  void _announce(String name, String keyboard, int port) {
    final announcement = utf8.encode(
      SharedKeyboard.announcement(
        id: _id,
        name: name,
        keyboard: keyboard,
        port: port,
      ),
    );
    for (final target in _targets) {
      try {
        _announcer?.send(announcement, target, discoveryPort);
      } on SocketException {
        // That network is down right now: the next second tries again.
      }
    }
  }

  // The keyboard asked for (or the first), waiting for it; null once stopped.
  Future<AlsaPort?> _keyboard(String? device) async {
    var told = false;
    while (running) {
      // A port asked for by id may be any port.
      final keyboards = await _keyboards(all: device != null);
      final found = device == null
          ? keyboards.firstOrNull
          : keyboards.where((k) => k.id == device).firstOrNull;
      if (found != null) {
        return found;
      }
      if (!told) {
        onState(ShareState.waitingForKeyboard, device ?? '');
        onLog('Waiting for a keyboard to be plugged in...');
        told = true;
      }
      await Future.any([
        Future<void>.delayed(const Duration(seconds: 2)),
        _stopped!.future,
      ]);
    }
    return null;
  }

  Future<void> _close() async {
    _beat?.cancel();
    await _keys?.cancel();
    _keys = null;
    _releaseAll();
    for (final socket in _receivers.toList()) {
      // close, not destroy: the releases just sent still go out.
      unawaited(socket.close().catchError((Object _) => socket));
    }
    _receivers.clear();
    _tellReceivers();
    await _server?.close();
    _server = null;
    _announcer?.close();
    _announcer = null;
  }
}

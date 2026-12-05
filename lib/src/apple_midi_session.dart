import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'apple_midi.dart';

// Joins a network session another machine hosts (on a Mac, a session of
// Audio MIDI Setup's network window) and sends it MIDI. Invites its control
// port, then its data port, keeps the clocks synced, and says goodbye.
class AppleMidiSession {
  AppleMidiSession({
    required this.host,
    required this.port,
    required this.name,
    this.log = print,
  });

  final InternetAddress host;

  // The control port; data is the next one.
  final int port;
  final String name;
  final void Function(String message) log;

  final _random = Random.secure();
  final _clock = Stopwatch()..start();
  late final int _ssrc = _random.nextInt(1 << 32);
  late int _token;
  int _sequence = 0;
  int _unanswered = 0;

  RawDatagramSocket? _control;
  RawDatagramSocket? _data;
  Timer? _syncTimer;
  int _syncs = 0;
  Completer<void>? _ended;
  bool _closing = false;

  // The answer each port's invitation waits for.
  Completer<AppleMidiPacket>? _controlAnswer;
  Completer<AppleMidiPacket>? _dataAnswer;

  bool get connected => _ended != null && !_ended!.isCompleted;

  // Completes when the session ends: the other side left, or stopped
  // answering clock syncs.
  Future<void> get ended => _ended?.future ?? Future.value();

  // 100 µs since the session started.
  int get _now => _clock.elapsedMicroseconds ~/ 100;

  // Invites until both ports accept, or until closed; throws when the host
  // refuses.
  Future<void> connect({Duration retry = const Duration(seconds: 2)}) async {
    await _bind();
    _control!.listen((_) => _receiveControl());
    _data!.listen((_) => _receiveData());
    _token = _random.nextInt(1 << 32);
    final invitation = Invitation(token: _token, ssrc: _ssrc, name: name);
    await _invite(control: true, invitation, retry);
    if (_closing) {
      return;
    }
    await _invite(control: false, invitation, retry);
    if (_closing) {
      return;
    }
    _ended = Completer();
    _unanswered = 0;
    _syncs = 0;
    _sync();
  }

  void send(List<int> midi) {
    final data = _data;
    if (!connected || data == null) {
      return;
    }
    data.send(
      midiPacket(
        sequence: _sequence++,
        timestamp: _now,
        ssrc: _ssrc,
        midi: midi,
      ),
      host,
      port + 1,
    );
  }

  Future<void> close() async {
    _closing = true;
    for (final answer in [_controlAnswer, _dataAnswer]) {
      if (answer != null && !answer.isCompleted) {
        answer.complete(const Goodbye(token: 0, ssrc: 0));
      }
    }
    if (connected) {
      _control?.send(Goodbye(token: _token, ssrc: _ssrc).encode(), host, port);
      _ended!.complete();
    }
    _syncTimer?.cancel();
    _control?.close();
    _data?.close();
    _control = null;
    _data = null;
  }

  // Control on a free port and data on the next, as the protocol pairs them.
  Future<void> _bind() async {
    for (var tries = 0; tries < 20; tries++) {
      final control = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      try {
        final data = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          control.port + 1,
        );
        _control = control;
        _data = data;
        return;
      } on SocketException {
        control.close();
      }
    }
    throw const SocketException('No two free UDP ports in a row');
  }

  Future<void> _invite(
    Invitation invitation,
    Duration retry, {
    required bool control,
  }) async {
    final socket = control ? _control! : _data!;
    final toPort = control ? port : port + 1;
    while (!_closing) {
      final answer = Completer<AppleMidiPacket>();
      if (control) {
        _controlAnswer = answer;
      } else {
        _dataAnswer = answer;
      }
      socket.send(invitation.encode(), host, toPort);
      final packet = await answer.future.timeout(
        retry,
        onTimeout: () => const Goodbye(token: 0, ssrc: 0),
      );
      switch (packet) {
        case Accepted(:final token, :final name) when token == _token:
          if (control) {
            log('Joined ${name.isEmpty ? host.address : '"$name"'}.');
          }
          return;
        case Rejected(:final token) when token == _token:
          throw StateError(
            'The session at ${host.address}:$port refused to connect. '
            'Check "Who may connect" in Audio MIDI Setup.',
          );
        default:
          if (control && !_closing) {
            log('No answer from ${host.address}:$port yet, inviting again...');
          }
      }
    }
  }

  // Often at first, then every 10 s; three unanswered in a row end it.
  void _sync() {
    if (!connected) {
      return;
    }
    if (_unanswered >= 3) {
      log('The session stopped answering.');
      _end();
      return;
    }
    _unanswered++;
    _data!.send(
      Sync(ssrc: _ssrc, count: 0, timestamps: [_now, 0, 0]).encode(),
      host,
      port + 1,
    );
    _syncs++;
    _syncTimer = Timer(
      _syncs < 6
          ? const Duration(milliseconds: 1500)
          : const Duration(seconds: 10),
      _sync,
    );
  }

  // An invitation's answer, while one waits on this port.
  bool _answering(AppleMidiPacket? packet, {required bool control}) {
    final answer = control ? _controlAnswer : _dataAnswer;
    if ((packet is Accepted || packet is Rejected) &&
        answer != null &&
        !answer.isCompleted) {
      answer.complete(packet);
      return true;
    }
    return false;
  }

  void _receiveData() {
    final datagram = _data?.receive();
    if (datagram == null) {
      return;
    }
    final packet = AppleMidiPacket.decode(datagram.data);
    if (_answering(packet, control: false) || !connected) {
      return;
    }
    switch (packet) {
      case Sync(count: 1, :final timestamps):
        _unanswered = 0;
        _data!.send(
          Sync(
            ssrc: _ssrc,
            count: 2,
            timestamps: [timestamps[0], timestamps[1], _now],
          ).encode(),
          host,
          port + 1,
        );
      case Sync(count: 0, :final timestamps):
        _data!.send(
          Sync(
            ssrc: _ssrc,
            count: 1,
            timestamps: [timestamps[0], _now, 0],
          ).encode(),
          host,
          port + 1,
        );
      case Goodbye():
        _end();
      default:
    }
  }

  void _receiveControl() {
    final datagram = _control?.receive();
    if (datagram == null) {
      return;
    }
    final packet = AppleMidiPacket.decode(datagram.data);
    if (_answering(packet, control: true) || !connected) {
      return;
    }
    if (packet is Goodbye) {
      log('The session was closed on the other side.');
      _end();
    }
  }

  void _end() {
    _syncTimer?.cancel();
    if (connected) {
      _ended!.complete();
    }
    _control?.close();
    _data?.close();
    _control = null;
    _data = null;
  }
}

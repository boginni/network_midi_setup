import 'dart:async';
import 'dart:io';

import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

// Plays the Mac: a session on two ports that accepts (or refuses)
// invitations, answers clock syncs and keeps the MIDI it gets.
class _FakeMac {
  _FakeMac._(this.control, this.data, {required this.accept});

  static Future<_FakeMac> start({bool accept = true}) async {
    for (var tries = 0; tries < 20; tries++) {
      final control = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      try {
        final data = await RawDatagramSocket.bind(
          InternetAddress.loopbackIPv4,
          control.port + 1,
        );
        return _FakeMac._(control, data, accept: accept).._listen();
      } on SocketException {
        control.close();
      }
    }
    throw StateError('no ports');
  }

  final RawDatagramSocket control;
  final RawDatagramSocket data;
  final bool accept;
  final midi = StreamController<List<int>>.broadcast();
  final syncs = <int>[];
  InternetAddress? peer;
  int? peerControl;
  int? peerData;
  int token = 0;

  int get port => control.port;

  void _listen() {
    control.listen((_) => _receive(control, isControl: true));
    data.listen((_) => _receive(data, isControl: false));
  }

  void _receive(RawDatagramSocket socket, {required bool isControl}) {
    final d = socket.receive();
    if (d == null) {
      return;
    }
    peer = d.address;
    if (isControl) {
      peerControl = d.port;
    } else {
      peerData = d.port;
    }
    final packet = AppleMidiPacket.decode(d.data);
    switch (packet) {
      case Invitation(:final token):
        this.token = token;
        socket.send(
          (accept
                  ? Accepted(token: token, ssrc: 42, name: 'Fake Mac')
                  : Rejected(token: token, ssrc: 42))
              .encode(),
          d.address,
          d.port,
        );
      case Sync(count: 0, :final timestamps):
        syncs.add(0);
        socket.send(
          Sync(ssrc: 42, count: 1, timestamps: [timestamps[0], 5, 0]).encode(),
          d.address,
          d.port,
        );
      case Sync(:final count):
        syncs.add(count);
      case null when d.data.length > 13 && d.data[1] == 0x61:
        final length = d.data[12] & 0x0F;
        midi.add(d.data.sublist(13, 13 + length));
      default:
    }
  }

  void sayGoodbye() => control.send(
    Goodbye(token: token, ssrc: 42).encode(),
    peer!,
    peerControl!,
  );

  void close() {
    control.close();
    data.close();
  }
}

void main() {
  late _FakeMac mac;

  tearDown(() => mac.close());

  AppleMidiSession session({List<String>? log}) => AppleMidiSession(
    host: InternetAddress.loopbackIPv4,
    port: mac.port,
    name: 'Linux keyboard',
    log: (m) => log?.add(m),
  );

  test(
    'given a Mac hosting a session '
    'when the keyboard joins and plays a note '
    'then both ports are joined, the clocks synced and the note arrives',
    () async {
      mac = await _FakeMac.start();
      final log = <String>[];
      final s = session(log: log);
      final received = mac.midi.stream.first;

      await s.connect();
      s.send([0x90, 60, 100]);

      expect(await received.timeout(const Duration(seconds: 2)), [
        0x90,
        60,
        100,
      ]);
      expect(log, ['Joined "Fake Mac".']);
      expect(mac.peerData, mac.peerControl! + 1);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(mac.syncs, [0, 2]);
      await s.close();
    },
  );

  test('given a joined session '
      'when the Mac closes it '
      'then the session ends', () async {
    mac = await _FakeMac.start();
    final s = session();
    await s.connect();

    mac.sayGoodbye();

    await s.ended.timeout(const Duration(seconds: 2));
    expect(s.connected, isFalse);
  });

  test('given a Mac that refuses '
      'when the keyboard tries to join '
      'then it says so', () async {
    mac = await _FakeMac.start(accept: false);

    expect(session().connect(), throwsA(isA<StateError>()));
  });

  test('given nothing listening yet '
      'when the keyboard tries to join '
      'then it keeps inviting until the Mac is there', () async {
    mac = await _FakeMac.start();
    final port = mac.port;
    mac.close();
    final log = <String>[];
    final s = AppleMidiSession(
      host: InternetAddress.loopbackIPv4,
      port: port,
      name: 'x',
      log: log.add,
    );

    final joining = s.connect(retry: const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(log.first, contains('inviting again'));
    final control = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      port,
    );
    final data = await RawDatagramSocket.bind(
      InternetAddress.loopbackIPv4,
      port + 1,
    );
    mac = _FakeMac._(control, data, accept: true).._listen();

    await joining.timeout(const Duration(seconds: 2));
    expect(s.connected, isTrue);
    await s.close();
  });

  test('given nothing answering '
      'when the session is closed while inviting '
      'then joining stops at once', () async {
    mac = await _FakeMac.start();
    final port = mac.port;
    mac.close();
    final s = AppleMidiSession(
      host: InternetAddress.loopbackIPv4,
      port: port,
      name: 'x',
      log: (_) {},
    );

    final joining = s.connect(retry: const Duration(seconds: 30));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await s.close();

    await joining.timeout(const Duration(seconds: 1));
    expect(s.connected, isFalse);
  });
}

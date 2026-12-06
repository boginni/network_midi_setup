import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:network_midi_setup/src/link/keyboard_receiver.dart';
import 'package:network_midi_setup/src/link/keyboard_sharer.dart';
import 'package:network_midi_setup/src/link/shared_keyboard.dart';
import 'package:network_midi_setup/src/link/shared_keyboard_finder.dart';
import 'package:network_midi_setup/src/virtual_midi/virtual_midi_port.dart';

class _FakePort implements VirtualMidiPort {
  String? name;
  final sent = <List<int>>[];
  final arrived = StreamController<List<int>>.broadcast();
  bool closed = false;

  @override
  Future<void> open(String name) async => this.name = name;

  @override
  void send(List<int> midi) {
    sent.add(midi);
    arrived.add(midi);
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  late StreamController<List<int>> keys;
  late KeyboardSharer sharer;
  late Future<void> sharing;
  final receivers = <List<String>>[];

  setUp(() async {
    keys = StreamController<List<int>>();
    receivers.clear();
    sharer = KeyboardSharer(
      onLog: (_) {},
      onState: (_, _) {},
      onReceivers: receivers.add,
      keyboards: ({all = false}) async => const [AlsaPort('40:0', 'CASIO')],
      messages: (_) => keys.stream,
      announceTo: () async => [InternetAddress.loopbackIPv4],
    );
    sharing = sharer.run(name: 'Studio PC');
  });

  tearDown(() async {
    sharer.stop();
    await sharing;
  });

  test('given a keyboard shared on this network '
      'when the finder listens '
      'then it is found, with its keyboard and port', () async {
    final found = Completer<SharedKeyboard>();
    final finder = SharedKeyboardFinder(
      onChange: (list) {
        final k = list.where((k) => k.keyboard == 'CASIO').firstOrNull;
        if (k != null && !found.isCompleted) {
          found.complete(k);
        }
      },
    );
    await finder.start();

    final keyboard = await found.future.timeout(const Duration(seconds: 4));

    expect(keyboard.title, 'Studio PC – CASIO');
    expect(keyboard.port, sharer.port);
    expect(finder.byId(keyboard.id), keyboard);
    finder.stop();
  });

  test(
    'given a receiver connected and a key and the pedal held '
    'when sharing stops '
    'then the notes arrive and then are let go on the receiving side',
    () async {
      final port = _FakePort();
      final states = <ReceiveState>[];
      final receiver = KeyboardReceiver(
        port: port,
        onLog: (_) {},
        onState: states.add,
      );
      final receiving = receiver.run(
        name: 'Studio PC – CASIO',
        locate: () => ('127.0.0.1', sharer.port!),
      );
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return !states.contains(ReceiveState.receiving);
      }).timeout(const Duration(seconds: 4));

      keys
        ..add([0x90, 60, 100])
        ..add([0xB0, 64, 127]);
      await port.arrived.stream
          .take(2)
          .toList()
          .timeout(const Duration(seconds: 2));
      sharer.stop();
      await sharing;
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return port.sent.length < 4;
      }).timeout(const Duration(seconds: 2));

      expect(port.name, 'Studio PC – CASIO');
      expect(port.sent, [
        [0x90, 60, 100],
        [0xB0, 64, 127],
        [0x80, 60, 64],
        [0xB0, 64, 0],
      ]);
      expect(receivers.first, ['127.0.0.1']);
      receiver.stop();
      await receiving;
      expect(port.closed, isTrue);
      expect(states.last, ReceiveState.stopped);
    },
  );

  test('given a receiver whose link goes silent '
      'when it notices '
      'then it lets go of what was held and connects again', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final connections = <Socket>[];
    silent.listen((s) {
      connections.add(s);
      s.add([...'NMI1'.codeUnits, 3, 0x90, 64, 90]);
    });
    final port = _FakePort();
    final receiver = KeyboardReceiver(
      port: port,
      onLog: (_) {},
      onState: (_) {},
    );

    final receiving = receiver.run(
      name: 'x',
      locate: () => ('127.0.0.1', silent.port),
    );
    await Future<void>.delayed(const Duration(milliseconds: 6500));

    expect(port.sent.take(2), [
      [0x90, 64, 90],
      [0x80, 64, 64],
    ]);
    expect(connections.length, greaterThanOrEqualTo(2));
    receiver.stop();
    await receiving;
    await silent.close();
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('given a keyboard whose messages end at once '
      'when it is shared '
      'then it is started again calmly, not in a tight loop', () async {
    sharer.stop();
    await sharing;
    var starts = 0;
    final failing = KeyboardSharer(
      onLog: (_) {},
      onState: (_, _) {},
      onReceivers: (_) {},
      keyboards: ({all = false}) async => const [AlsaPort('40:0', 'CASIO')],
      messages: (_) {
        starts++;
        return const Stream.empty();
      },
      announceTo: () async => const [],
    );

    final run = failing.run(name: 'x');
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    failing.stop();
    await run;

    expect(starts, inInclusiveRange(2, 4));
  });
}

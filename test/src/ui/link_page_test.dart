import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:network_midi_setup/src/link/shared_keyboard.dart';
import 'package:network_midi_setup/src/link/shared_keyboard_finder.dart';
import 'package:network_midi_setup/src/ui/link_page.dart';
import 'package:network_midi_setup/src/ui/link_store.dart';
import 'package:network_midi_setup/src/virtual_midi/virtual_midi_port.dart';

class _FakeFinder extends SharedKeyboardFinder {
  _FakeFinder(void Function(List<SharedKeyboard>) onChange)
    : super(onChange: onChange);

  List<SharedKeyboard> shown = const [];
  bool started = false;

  void show(List<SharedKeyboard> list) {
    shown = list;
    onChange(list);
  }

  @override
  Future<void> start() async => started = true;

  @override
  void stop() => started = false;

  @override
  List<SharedKeyboard> get found => shown;

  @override
  SharedKeyboard? byId(String id) => shown.where((k) => k.id == id).firstOrNull;
}

class _NoPort implements VirtualMidiPort {
  @override
  Future<void> open(String name) async {}

  @override
  void send(List<int> midi) {}

  @override
  Future<void> close() async {}
}

void main() {
  late Directory dir;
  late SettingsFile settings;
  late _FakeFinder finder;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('network_midi');
    settings = SettingsFile(File('${dir.path}/settings.conf'));
  });

  tearDown(() => dir.deleteSync(recursive: true));

  Future<LinkStore> open(WidgetTester tester) async {
    final store = LinkStore(
      settings: settings,
      keyboards: ({all = false}) async => const [
        AlsaPort('40:0', 'CASIO USB-MIDI MIDI 1'),
      ],
      virtualPort: _NoPort.new,
      finder: (onChange) => finder = _FakeFinder(onChange),
      canShare: true,
      canReceive: true,
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(home: LinkPage(store: store)));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    return store;
  }

  testWidgets('given nothing kept '
      'when the window opens '
      'then it shares, with the keyboard picked and nothing running', (
    tester,
  ) async {
    await open(tester);

    expect(find.textContaining('CASIO USB-MIDI MIDI 1'), findsOneWidget);
    expect(find.text('Start sharing'), findsOneWidget);
    expect(find.textContaining('Not sharing.'), findsOneWidget);
    expect(finder.started, isFalse);
  });

  testWidgets('given receive picked '
      'when a keyboard is shared nearby '
      'then it is listed to connect to, and the mode is kept', (tester) async {
    await open(tester);

    await tester.tap(find.text('Receive a keyboard'));
    await tester.pump();
    expect(find.text('Looking...'), findsOneWidget);
    finder.show(const [
      SharedKeyboard(
        id: 'a',
        name: 'Studio PC',
        keyboard: 'CASIO',
        address: '192.168.0.5',
        port: 5097,
      ),
    ]);
    await tester.pump();

    expect(finder.started, isTrue);
    expect(find.text('Studio PC – CASIO'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Connect'), findsOneWidget);
    expect(settings.read()['mode'], 'receive');
  });

  testWidgets('given it was receiving a keyboard when last closed '
      'when that keyboard shows up again '
      'then it connects to it by itself', (tester) async {
    settings.write({'mode': 'receive', 'receive': 'a', 'running': 'true'});
    final store = await open(tester);

    await tester.runAsync(() async {
      finder.show(const [
        SharedKeyboard(
          id: 'a',
          name: 'Studio PC',
          keyboard: 'CASIO',
          address: '127.0.0.1',
          port: 1,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(store.receivingId, 'a');
    expect(find.text('Disconnect'), findsOneWidget);
    await tester.runAsync(() async {
      await store.stopReceiving();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
  });
}

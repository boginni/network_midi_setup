import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/src/link/shared_keyboard.dart';

void main() {
  test('given an announcement '
      'when it is read from an address '
      'then it is that keyboard there', () {
    final text = SharedKeyboard.announcement(
      id: 'ab12',
      name: 'Studio PC',
      keyboard: 'CASIO USB-MIDI MIDI 1',
      port: 5097,
    );

    final keyboard = SharedKeyboard.fromAnnouncement(text, '192.168.0.5')!;

    expect(keyboard.title, 'Studio PC – CASIO USB-MIDI MIDI 1');
    expect(
      (keyboard.id, keyboard.address, keyboard.port),
      ('ab12', '192.168.0.5', 5097),
    );
  });

  test('given other traffic on the port '
      'when it is read '
      'then it is no keyboard', () {
    expect(SharedKeyboard.fromAnnouncement('hello', '1.2.3.4'), isNull);
    expect(SharedKeyboard.fromAnnouncement('{"app":"x"}', '1.2.3.4'), isNull);
  });
}

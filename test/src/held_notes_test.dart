import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('given two keys down, one let go, the pedal down on channel 2 '
      'when everything is let go '
      'then the key still down and the pedal are released, once', () {
    final held = HeldNotes()
      ..track([0x90, 60, 100])
      ..track([0x90, 64, 100])
      ..track([0x90, 60, 0])
      ..track([0xB2, 64, 127]);

    expect(held.release(), [
      [0x80, 64, 64],
      [0xB2, 64, 0],
    ]);
    expect(held.release(), isEmpty);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/src/link/link_frames.dart';

void main() {
  test('given the greeting, a note, a heartbeat and a pedal in odd pieces '
      'when they are read '
      'then each message comes out once, whole', () {
    final bytes = [
      ...magic,
      ...frame([0x90, 60, 100]),
      ...heartbeat,
      ...frame([0xB0, 64, 127]),
    ];
    final reader = FrameReader();

    final messages = [
      ...reader.add(bytes.sublist(0, 2)),
      ...reader.add(bytes.sublist(2, 7)),
      ...reader.add(bytes.sublist(7)),
    ];

    expect(messages, [
      [0x90, 60, 100],
      <int>[],
      [0xB0, 64, 127],
    ]);
  });

  test('given something that is not a Network MIDI '
      'when it is read '
      'then it is refused', () {
    expect(() => FrameReader().add('HTTP'.codeUnits), throwsFormatException);
  });
}

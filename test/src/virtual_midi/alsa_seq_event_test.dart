import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/src/virtual_midi/alsa_seq_event.dart';

void main() {
  test('given a note on channel 3 '
      'when it becomes an ALSA event '
      'then it goes straight to the port\'s subscribers', () {
    final event = alsaEventOf([0x93, 60, 100], port: 0)!;

    expect(event, hasLength(28));
    expect(event.sublist(0, 4), [6, 0, 0, 253]);
    expect(event.sublist(12, 20), [0, 0, 254, 253, 3, 60, 100, 0]);
  });

  test('given a note on at velocity 0, a pedal and the wheel down '
      'when they become ALSA events '
      'then they are a note off, a controller and a signed bend', () {
    expect(alsaEventOf([0x90, 62, 0], port: 0)![0], 7);
    final pedal = alsaEventOf([0xB0, 64, 127], port: 0)!;
    expect((pedal[0], pedal[20], pedal[24]), (10, 64, 127));
    final bend = alsaEventOf([0xE0, 0, 0], port: 0)!;
    expect(bend[0], 13);
    expect(bend.sublist(24), [0x00, 0xE0, 0xFF, 0xFF]);
    expect(alsaEventOf([0xF8], port: 0), isNull);
  });
}

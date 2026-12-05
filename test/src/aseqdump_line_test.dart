import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('given what aseqdump prints for each message '
      'when it is read '
      'then it gives back the bytes that were sent', () {
    // Captured from `aseqsend -p 14:0 90 3C 64 80 3C 40 B0 40 7F B3 07 64
    // E0 00 00 E0 7F 7F E0 00 40 C1 05 D2 30 A0 3C 20 90 3E 00`.
    const dump = '''
Waiting for data. Press Ctrl+C to end.
Source  Event                  Ch  Data
 14:0   Note on                 0, note 60, velocity 100
 14:0   Note off                0, note 60, velocity 64
 14:0   Control change          0, controller 64, value 127
 14:0   Control change          3, controller 7, value 100
 14:0   Pitch bend              0, value -8192
 14:0   Pitch bend              0, value 8191
 14:0   Pitch bend              0, value 0
 14:0   Program change          1, program 5
 14:0   Channel aftertouch      2, value 48
 14:0   Polyphonic aftertouch   0, note 60, value 32
 14:0   Note off                0, note 62''';

    final bytes = [for (final line in dump.split('\n')) ...?midiBytesOf(line)];

    expect(bytes, [
      0x90, 0x3C, 0x64, 0x80, 0x3C, 0x40, 0xB0, 0x40, 0x7F, 0xB3, 0x07, 0x64, //
      0xE0, 0x00, 0x00, 0xE0, 0x7F, 0x7F, 0xE0, 0x00, 0x40, 0xC1, 0x05, //
      0xD2, 0x30, 0xA0, 0x3C, 0x20, 0x80, 0x3E, 0x40,
    ]);
  });
}

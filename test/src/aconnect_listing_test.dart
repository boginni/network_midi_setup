import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('given the system ports, MIDI Through and a keyboard '
      'when aconnect -i is read '
      'then only the keyboard is listed', () {
    const listing = '''
client 0: 'System' [type=kernel]
    0 'Timer           '
    1 'Announce        '
client 14: 'Midi Through' [type=kernel]
    0 'Midi Through Port-0'
client 40: 'CASIO USB-MIDI' [type=kernel,card=6]
    0 'CASIO USB-MIDI MIDI 1'
''';

    final ports = hardwarePortsOf(listing);

    expect([for (final p in ports) '$p'], ['40:0  CASIO USB-MIDI MIDI 1']);
    expect(
      [for (final p in hardwarePortsOf(listing, all: true)) p.id],
      ['0:0', '0:1', '14:0', '40:0'],
    );
  });
}

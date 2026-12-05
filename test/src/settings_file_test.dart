import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('given a kept file with a comment and spaces '
      'when it is read '
      'then each key gets its value', () {
    const text = '# network-midi\nhost = my-mac.local\nport=5006\nname=a=b\n';

    expect(parseSettings(text), {
      'host': 'my-mac.local',
      'port': '5006',
      'name': 'a=b',
    });
  });
}

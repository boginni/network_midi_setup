import 'package:flutter_test/flutter_test.dart';
import 'package:network_midi_setup/src/link/broadcast_addresses.dart';

void main() {
  test('given a cable and a hotspot '
      'when `ip -o -4 addr show` is read '
      'then each network\'s broadcast address is found, loopback none', () {
    // From a PC sharing its cable connection over a Wi-Fi hotspot.
    const output = '''
1: lo    inet 127.0.0.1/8 scope host lo\\       valid_lft forever preferred_lft forever
2: eno1    inet 192.168.0.66/24 brd 192.168.0.255 scope global dynamic noprefixroute eno1\\       valid_lft 6000sec preferred_lft 6000sec
3: wlp6s0    inet 10.42.0.1/24 brd 10.42.0.255 scope global noprefixroute wlp6s0\\       valid_lft forever preferred_lft forever
''';

    expect(broadcastAddressesOf(output), ['192.168.0.255', '10.42.0.255']);
  });
}

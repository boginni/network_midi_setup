// A MIDI input port of a sound card in the output of `aconnect -i`.
class AlsaPort {
  const AlsaPort(this.id, this.name);

  // client:port, as aseqdump -p takes it.
  final String id;
  final String name;

  @override
  String toString() => '$id  $name';
}

final _client = RegExp(r"^client (\d+): '(.*)' \[(.*)\]$");
final _port = RegExp(r"^\s+(\d+) '(.*?)\s*'$");

// Only sound cards: skips the system timer, MIDI Through and the ports
// other programs expose. With `all`, every port.
List<AlsaPort> hardwarePortsOf(String listing, {bool all = false}) {
  final ports = <AlsaPort>[];
  String? client;
  for (final line in listing.split('\n')) {
    final c = _client.firstMatch(line);
    if (c != null) {
      client = all || c.group(3)!.contains('card=') ? c.group(1) : null;
      continue;
    }
    final p = _port.firstMatch(line);
    if (p != null && client != null) {
      ports.add(AlsaPort('$client:${p.group(1)}', p.group(2)!));
    }
  }
  return ports;
}

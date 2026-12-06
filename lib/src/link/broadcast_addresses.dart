import 'dart:io';

// Where an announcement reaches every network this machine is on: each
// network's own broadcast address, as `ip -o -4 addr show` gives it, and the
// general one. The general one alone only goes out by the default route, so
// a Mac on this machine's hotspot would never hear it.
Future<List<InternetAddress>> broadcastAddresses() async {
  try {
    final result = await Process.run('ip', ['-o', '-4', 'addr', 'show']);
    if (result.exitCode == 0) {
      return [
        for (final address in broadcastAddressesOf(result.stdout as String))
          InternetAddress(address),
        InternetAddress('255.255.255.255'),
      ];
    }
  } on ProcessException {
    // No `ip`: the general broadcast only.
  }
  return [InternetAddress('255.255.255.255')];
}

final _brd = RegExp(r'\sbrd\s+(\d+\.\d+\.\d+\.\d+)');

List<String> broadcastAddressesOf(String ipOutput) => [
  for (final line in ipOutput.split('\n'))
    if (_brd.firstMatch(line) case final match?) match.group(1)!,
];

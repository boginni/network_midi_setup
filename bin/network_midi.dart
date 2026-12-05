import 'dart:async';
import 'dart:io';

import 'package:network_midi_setup/network_midi_setup.dart';

const _usage = '''
Sends a MIDI keyboard on this Linux machine to a Mac over the network.

  network-midi list
      The keyboards connected here.

  network-midi set --host <address> [--port 5004] [--device <client:port>]
                   [--name <name>]
      Keeps these options (shared with the app) in
      ~/.config/network_midi/settings.conf, so
      `send` needs none. Options given to `send` win over them.

  network-midi show
      The options kept.

  network-midi send --host <address> [--port 5004] [--device <client:port>]
                    [--name <name>]
      Joins the network session the Mac hosts (Audio MIDI Setup > MIDI Studio >
      Network) and sends it the keyboard. --host is the Mac's address
      (e.g. 192.168.0.12 or my-mac.local); --port the session's port as the
      Mac shows it (5004 by default); --device the keyboard or any ALSA
      port (the first keyboard when left out); --name how the Mac lists
      this machine.
      Stop with Ctrl+C.
''';

Future<void> main(List<String> args) async {
  try {
    switch (args.firstOrNull) {
      case 'list':
        await _list();
      case 'set':
        final options = {
          ..._settings.read(),
          ..._options(args.skip(1).toList()),
        };
        _checkHost(options);
        _settings.write(options);
        stdout.writeln('Kept in ${_settings.file.path}:');
        _show(options);
      case 'show':
        _show(_settings.read());
      case 'send':
        final options = {
          ..._settings.read(),
          ..._options(args.skip(1).toList()),
        };
        _checkHost(options);
        await _send(options);
      default:
        stdout.write(_usage);
        exitCode = args.isEmpty || args.first == 'help' ? 0 : 64;
    }
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n');
    stderr.write(_usage);
    exitCode = 64;
  }
}

final _settings = defaultSettingsFile();

void _show(Map<String, String> options) {
  if (options.isEmpty) {
    stdout.writeln('Nothing kept yet: network-midi set --host <address>');
  }
  for (final MapEntry(:key, :value) in options.entries) {
    stdout.writeln('  $key: $value');
  }
}

void _checkHost(Map<String, String> options) {
  if (options['host'] == null) {
    throw const FormatException(
      '--host is needed (the Mac\'s address): give it, or keep it with set.',
    );
  }
}

Map<String, String> _options(List<String> args) {
  final options = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (!arg.startsWith('--')) {
      throw FormatException('Unexpected "$arg".');
    }
    final eq = arg.indexOf('=');
    if (eq > 0) {
      options[arg.substring(2, eq)] = arg.substring(eq + 1);
    } else if (i + 1 < args.length) {
      options[arg.substring(2)] = args[++i];
    } else {
      throw FormatException('$arg needs a value.');
    }
  }
  const known = {'host', 'port', 'device', 'name'};
  for (final key in options.keys) {
    if (!known.contains(key)) {
      throw FormatException('Unknown option --$key.');
    }
  }
  if (options['port'] != null && int.tryParse(options['port']!) == null) {
    throw const FormatException('--port must be a number.');
  }
  return options;
}

Future<void> _list() async {
  final keyboards = await listKeyboards();
  if (keyboards.isEmpty) {
    stdout.writeln('No MIDI keyboard found. Plug one in and try again.');
    return;
  }
  keyboards.forEach(stdout.writeln);
}

Future<void> _send(Map<String, String> options) async {
  final sender = MidiSender(onLog: stdout.writeln, onState: (_, _) {});
  void stop() {
    stdout.writeln('\nStopping.');
    unawaited(sender.stop());
  }

  final signals = [
    ProcessSignal.sigint.watch().listen((_) => stop()),
    ProcessSignal.sigterm.watch().listen((_) => stop()),
  ];
  try {
    await sender.run(
      SendOptions(
        host: options['host']!,
        port: int.parse(options['port'] ?? '5004'),
        device: options['device'],
        name: options['name'] ?? '${Platform.localHostname} keyboard',
      ),
    );
  } on StateError catch (e) {
    stderr.writeln(e.message);
    exitCode = 1;
  } on SocketException catch (e) {
    stderr.writeln('Could not find ${options['host']}: ${e.message}');
    exitCode = 1;
  } finally {
    for (final s in signals) {
      await s.cancel();
    }
  }
}

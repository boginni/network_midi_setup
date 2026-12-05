import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'aconnect_listing.dart';
import 'aseqdump_line.dart';

// The keyboard through the ALSA sequencer's command-line tools, as Vaibe
// Piano reads it: shared with other programs, no native library needed.
const _environment = {'LC_ALL': 'C'};

// The sound cards' ports; with `all`, any port (a virtual keyboard, MIDI
// Through, another program's).
Future<List<AlsaPort>> listKeyboards({bool all = false}) async {
  final result = await Process.run('aconnect', [
    '-i',
  ], environment: _environment);
  if (result.exitCode != 0) {
    throw ProcessException(
      'aconnect',
      ['-i'],
      '${result.stderr}'.trim(),
      result.exitCode,
    );
  }
  return hardwarePortsOf(result.stdout as String, all: all);
}

// The MIDI messages of `port` until it's unplugged (or aseqdump fails).
// Cancelling kills aseqdump straight away: waiting on its output to wind
// down first hangs.
Stream<List<int>> keyboardMessages(String port) {
  Process? process;
  StreamSubscription<String>? lines;
  late final StreamController<List<int>> controller;

  Future<void> start() async {
    try {
      final started = process = await Process.start('aseqdump', [
        '-p',
        port,
      ], environment: _environment);
      if (controller.isClosed) {
        started.kill();
        return;
      }
      final errors = started.stderr.transform(systemEncoding.decoder).join();
      lines = started.stdout
          .transform(systemEncoding.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              final bytes = midiBytesOf(line);
              if (bytes != null) {
                controller.add(bytes);
              }
            },
            onDone: () async {
              final code = await started.exitCode;
              if (code != 0 && !controller.isClosed) {
                controller.addError(
                  ProcessException(
                    'aseqdump',
                    ['-p', port],
                    (await errors).trim(),
                    code,
                  ),
                );
              }
              await controller.close();
            },
          );
    } on ProcessException catch (e, s) {
      controller.addError(e, s);
      await controller.close();
    }
  }

  controller = StreamController<List<int>>(
    onListen: start,
    onCancel: () {
      process?.kill();
      unawaited(lines?.cancel());
    },
  );
  return controller.stream;
}

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../aconnect_listing.dart';
import '../alsa_input.dart';
import '../link/keyboard_receiver.dart';
import '../link/keyboard_sharer.dart';
import '../link/link_frames.dart';
import '../link/shared_keyboard.dart';
import '../link/shared_keyboard_finder.dart';
import '../settings_file.dart';
import '../virtual_midi/virtual_midi_port.dart';

enum LinkMode { share, receive }

// What the window shows, in both modes, and what's kept for next time: the
// mode, the keyboard and name shared, the keyboard received, and whether it
// was running, so opening the app carries on.
class LinkStore extends ChangeNotifier {
  LinkStore({
    SettingsFile? settings,
    Future<List<AlsaPort>> Function({bool all})? keyboards,
    VirtualMidiPort Function()? virtualPort,
    SharedKeyboardFinder Function(void Function(List<SharedKeyboard>))? finder,
    bool? canShare,
    bool? canReceive,
  }) : _settings = settings ?? defaultSettingsFile(),
       _listKeyboards = keyboards ?? listKeyboards,
       _virtualPort = virtualPort ?? VirtualMidiPort.forThisPlatform,
       canShare = canShare ?? Platform.isLinux,
       canReceive = canReceive ?? VirtualMidiPort.supported {
    _finder = (finder ?? _newFinder)(_found);
  }

  static SharedKeyboardFinder _newFinder(
    void Function(List<SharedKeyboard>) onChange,
  ) => SharedKeyboardFinder(onChange: onChange);

  final SettingsFile _settings;
  final Future<List<AlsaPort>> Function({bool all}) _listKeyboards;
  final VirtualMidiPort Function() _virtualPort;
  final bool canShare;
  final bool canReceive;
  late final SharedKeyboardFinder _finder;

  late final _sharer = KeyboardSharer(
    onLog: _log,
    onState: (state, keyboard) {
      shareState = state;
      sharedKeyboard = keyboard;
      notifyListeners();
    },
    onReceivers: (list) {
      receivers = list;
      notifyListeners();
    },
    keyboards: _listKeyboards,
  );
  KeyboardReceiver? _receiver;

  LinkMode mode = LinkMode.share;
  Map<String, String> kept = const {};
  String? error;
  final log = <String>[];

  ShareState shareState = ShareState.stopped;
  String sharedKeyboard = '';
  List<String> receivers = const [];
  List<AlsaPort> keyboards = const [];
  List<String> addresses = const [];

  // client:port; null for the first keyboard found.
  String? device;

  ReceiveState receiveState = ReceiveState.stopped;
  List<SharedKeyboard> found = const [];
  String? receivingId;
  String receivingTitle = '';

  // Connected to as soon as it's found.
  String? _wanted;

  bool get sharing => shareState != ShareState.stopped;

  bool get receiving => receiveState != ReceiveState.stopped;

  Future<void> load() async {
    kept = _settings.read();
    mode = switch (kept['mode']) {
      'receive' when canReceive => LinkMode.receive,
      'share' when canShare => LinkMode.share,
      _ => canShare ? LinkMode.share : LinkMode.receive,
    };
    device = kept['device'];
    notifyListeners();
    if (canShare) {
      await refreshKeyboards();
    }
    await _findAddresses();
    if (mode == LinkMode.receive) {
      await _startFinding();
    }
    if (kept['running'] == 'true') {
      switch (mode) {
        case LinkMode.share:
          await share(name: kept['name'] ?? Platform.localHostname);
        case LinkMode.receive:
          _wanted = kept['receive'];
          final manual = _manual(_wanted);
          if (manual != null) {
            await receiveAt(manual.$1, manual.$2);
          } else {
            _found(_finder.found);
          }
      }
    }
  }

  Future<void> setMode(LinkMode mode) async {
    if (mode == this.mode) {
      return;
    }
    await stopSharing();
    await stopReceiving();
    this.mode = mode;
    error = null;
    _keep({'mode': mode.name});
    if (mode == LinkMode.receive) {
      await _startFinding();
    } else {
      _finder.stop();
    }
    notifyListeners();
  }

  Future<void> refreshKeyboards() async {
    try {
      keyboards = await _listKeyboards();
    } on Exception catch (e) {
      error =
          'Could not list the MIDI keyboards (is alsa-utils installed?): $e';
    }
    notifyListeners();
  }

  void pickDevice(String? id) {
    device = id;
    notifyListeners();
  }

  Future<void> share({required String name}) async {
    error = null;
    _keep({
      'mode': LinkMode.share.name,
      'name': name,
      'device': device,
      'running': 'true',
    });
    notifyListeners();
    try {
      await _sharer.run(name: name, device: device);
    } on SocketException catch (e) {
      error = 'Could not share on the network: ${e.message}';
      notifyListeners();
    }
  }

  Future<void> stopSharing() async {
    if (sharing) {
      _keep({'running': 'false'});
      _sharer.stop();
    }
  }

  Future<void> receive(SharedKeyboard keyboard) => _receive(
    id: keyboard.id,
    title: keyboard.title,
    locate: () {
      final now = _finder.byId(keyboard.id);
      return now == null ? null : (now.address, now.port);
    },
  );

  Future<void> receiveAt(String host, int port) => _receive(
    id: 'manual:$host:$port',
    title: 'Network MIDI – $host',
    locate: () => (host, port),
  );

  Future<void> stopReceiving() async {
    _wanted = null;
    if (receiving) {
      _keep({'running': 'false'});
      _receiver?.stop();
    }
  }

  // Closing the window: stops, but keeps whether it was running.
  Future<void> close() async {
    _sharer.stop();
    _receiver?.stop();
    _finder.stop();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }

  Future<void> _receive({
    required String id,
    required String title,
    required (String, int)? Function() locate,
  }) async {
    if (receiving) {
      await stopReceiving();
      await Future.doWhile(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return receiving;
      });
    }
    error = null;
    _wanted = id;
    receivingId = id;
    receivingTitle = title;
    _keep({'mode': LinkMode.receive.name, 'receive': id, 'running': 'true'});
    final receiver = _receiver ??= KeyboardReceiver(
      port: _virtualPort(),
      onLog: _log,
      onState: (state) {
        receiveState = state;
        if (state == ReceiveState.stopped) {
          receivingId = null;
        }
        notifyListeners();
      },
    );
    try {
      await receiver.run(name: title, locate: locate);
    } on Exception catch (e) {
      error = 'Could not make the MIDI input "$title": $e';
      notifyListeners();
    } on Error catch (e) {
      error = 'Could not make the MIDI input "$title": $e';
      notifyListeners();
    }
  }

  Future<void> _startFinding() async {
    try {
      await _finder.start();
    } on SocketException catch (e) {
      error =
          'Could not look for shared keyboards (UDP port $discoveryPort): '
          '${e.message}';
      notifyListeners();
    }
  }

  void _found(List<SharedKeyboard> list) {
    found = list;
    notifyListeners();
    final wanted = _wanted;
    if (wanted != null && !receiving) {
      final keyboard = _finder.byId(wanted);
      if (keyboard != null) {
        receive(keyboard);
      }
    }
  }

  Future<void> _findAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      addresses = [
        for (final i in interfaces)
          for (final a in i.addresses)
            if (!a.isLoopback) a.address,
      ];
    } on SocketException {
      addresses = const [];
    }
  }

  static (String, int)? _manual(String? id) {
    final parts = id?.split(':');
    if (parts == null || parts.length != 3 || parts[0] != 'manual') {
      return null;
    }
    final port = int.tryParse(parts[2]);
    return port == null ? null : (parts[1], port);
  }

  void _keep(Map<String, String?> changes) {
    final next = {...kept};
    for (final MapEntry(:key, :value) in changes.entries) {
      if (value == null) {
        next.remove(key);
      } else {
        next[key] = value;
      }
    }
    kept = next;
    _settings.write(kept);
  }

  void _log(String message) {
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    log.add('${two(now.hour)}:${two(now.minute)}:${two(now.second)}  $message');
    if (log.length > 200) {
      log.removeAt(0);
    }
    notifyListeners();
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'link_frames.dart';
import 'shared_keyboard.dart';

// The keyboards shared on this network, from their announcements; one not
// heard from for a few seconds is gone.
class SharedKeyboardFinder {
  SharedKeyboardFinder({required this.onChange});

  final void Function(List<SharedKeyboard> found) onChange;

  final _seen = <String, (SharedKeyboard, DateTime)>{};
  RawDatagramSocket? _socket;
  Timer? _prune;

  List<SharedKeyboard> get found => [for (final (k, _) in _seen.values) k];

  SharedKeyboard? byId(String id) => _seen[id]?.$1;

  // Throws when the discovery port can't be listened on.
  Future<void> start() async {
    if (_socket != null) {
      return;
    }
    final socket = _socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
      // Several receivers on one machine; Windows has no SO_REUSEPORT.
      reusePort: !Platform.isWindows,
    );
    socket.listen((_) => _read());
    _prune = Timer.periodic(const Duration(seconds: 1), (_) => _forgetOld());
  }

  void stop() {
    _prune?.cancel();
    _socket?.close();
    _socket = null;
    if (_seen.isNotEmpty) {
      _seen.clear();
      onChange(found);
    }
  }

  void _read() {
    final datagram = _socket?.receive();
    if (datagram == null) {
      return;
    }
    final keyboard = SharedKeyboard.fromAnnouncement(
      utf8.decode(datagram.data, allowMalformed: true),
      datagram.address.address,
    );
    if (keyboard == null) {
      return;
    }
    final before = _seen[keyboard.id]?.$1;
    _seen[keyboard.id] = (keyboard, DateTime.now());
    if (before != keyboard) {
      onChange(found);
    }
  }

  void _forgetOld() {
    final now = DateTime.now();
    final before = _seen.length;
    _seen.removeWhere((_, seen) => now.difference(seen.$2) > silentFor);
    if (_seen.length != before) {
      onChange(found);
    }
  }
}

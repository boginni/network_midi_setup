import 'dart:async';

import 'package:flutter/services.dart';

import 'virtual_midi_port.dart';

// A CoreMIDI virtual source, made in the Mac runner
// (macos/Runner/MainFlutterWindow.swift): every Mac app lists it as a MIDI
// input.
class CoreMidiVirtualPort implements VirtualMidiPort {
  static const _channel = MethodChannel('network_midi/virtual_midi');

  bool _open = false;

  @override
  Future<void> open(String name) async {
    await _channel.invokeMethod<void>('open', name);
    _open = true;
  }

  @override
  void send(List<int> midi) {
    if (_open) {
      unawaited(_channel.invokeMethod<void>('send', Uint8List.fromList(midi)));
    }
  }

  @override
  Future<void> close() async {
    _open = false;
    await _channel.invokeMethod<void>('close');
  }
}

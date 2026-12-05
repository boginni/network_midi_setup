import 'dart:io';

import 'alsa_virtual_midi_port.dart';
import 'core_midi_virtual_port.dart';

// A MIDI input every app on this machine sees, named as asked, that plays
// what's sent to it.
abstract interface class VirtualMidiPort {
  // ALSA's sequencer on Linux, CoreMIDI on the Mac. Windows has no way to
  // make one without a driver (loopMIDI).
  factory VirtualMidiPort.forThisPlatform() {
    if (Platform.isLinux) {
      return AlsaVirtualMidiPort();
    }
    if (Platform.isMacOS) {
      return CoreMidiVirtualPort();
    }
    throw UnsupportedError(
      'Receiving needs Linux or a Mac: this system cannot make a MIDI input.',
    );
  }

  static bool get supported => Platform.isLinux || Platform.isMacOS;

  Future<void> open(String name);

  // On the notes' path: nothing slow, nothing awaited.
  void send(List<int> midi);

  Future<void> close();
}

// What is down on each channel (keys and the sustain pedal), so it can all
// be let go when the connection or the keyboard is lost: the other side
// would otherwise keep those notes sounding.
class HeldNotes {
  final _notes = <int, Set<int>>{};
  final _pedals = <int>{};

  void track(List<int> midi) {
    if (midi.length < 3) {
      return;
    }
    final type = midi[0] & 0xF0;
    final channel = midi[0] & 0x0F;
    switch (type) {
      case 0x90 when midi[2] > 0:
        (_notes[channel] ??= {}).add(midi[1]);
      case 0x80 || 0x90:
        _notes[channel]?.remove(midi[1]);
      case 0xB0 when midi[1] == 64:
        midi[2] >= 64 ? _pedals.add(channel) : _pedals.remove(channel);
    }
  }

  // The messages that let everything go, and forget it.
  List<List<int>> release() {
    final messages = [
      for (final MapEntry(key: channel, value: notes) in _notes.entries)
        for (final note in notes) [0x80 | channel, note, 64],
      for (final channel in _pedals) [0xB0 | channel, 64, 0],
    ];
    _notes.clear();
    _pedals.clear();
    return messages;
  }
}

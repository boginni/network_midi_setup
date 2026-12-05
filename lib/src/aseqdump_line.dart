// The MIDI bytes of a line `aseqdump` prints (with LC_ALL=C), e.g.
// ` 40:0   Note on                 0, note 60, velocity 100`; null for lines
// that aren't channel messages. A note on with velocity 0 is printed as
// `Note off 0, note 62`, with no velocity.
List<int>? midiBytesOf(String line) {
  for (final (pattern, bytes) in _messages) {
    final match = pattern.firstMatch(line);
    if (match != null) {
      return bytes([
        for (var i = 1; i <= match.groupCount; i++)
          int.parse(match.group(i) ?? '64'),
      ]);
    }
  }
  return null;
}

final _messages = <(RegExp, List<int> Function(List<int>))>[
  (
    RegExp(r'Note on\s+(\d+), note (\d+), velocity (\d+)'),
    (v) => [0x90 | v[0], v[1], v[2]],
  ),
  (
    RegExp(r'Note off\s+(\d+), note (\d+)(?:, velocity (\d+))?'),
    (v) => [0x80 | v[0], v[1], v[2]],
  ),
  (
    RegExp(r'Polyphonic aftertouch\s+(\d+), note (\d+), value (\d+)'),
    (v) => [0xA0 | v[0], v[1], v[2]],
  ),
  (
    RegExp(r'Control change\s+(\d+), controller (\d+), value (\d+)'),
    (v) => [0xB0 | v[0], v[1], v[2]],
  ),
  (
    RegExp(r'Program change\s+(\d+), program (\d+)'),
    (v) => [0xC0 | v[0], v[1]],
  ),
  (
    RegExp(r'Channel aftertouch\s+(\d+), value (\d+)'),
    (v) => [0xD0 | v[0], v[1]],
  ),
  (
    RegExp(r'Pitch bend\s+(\d+), value (-?\d+)'),
    // -8192..8191 around the centre, sent as 14 bits, low 7 first.
    (v) => [0xE0 | v[0], (v[1] + 8192) & 0x7F, (v[1] + 8192) >> 7],
  ),
];

import 'dart:typed_data';

// The connection between a sharing and a receiving Network MIDI: the sharer
// greets with `magic`, then sends frames, a length byte and that many MIDI
// bytes. A frame of length 0 is a heartbeat, sent every second so a silent
// drop is noticed.
const linkPort = 5097;
const discoveryPort = 5098;
const heartbeatEvery = Duration(seconds: 1);
const silentFor = Duration(milliseconds: 3500);

final magic = Uint8List.fromList('NMI1'.codeUnits);
final heartbeat = Uint8List.fromList(const [0]);

Uint8List frame(List<int> midi) => Uint8List.fromList([midi.length, ...midi]);

// Turns what arrives, in whatever pieces, back into messages; a heartbeat
// comes out as an empty one.
class FrameReader {
  final _buffer = <int>[];
  bool _greeted = false;

  bool get greeted => _greeted;

  // Throws a FormatException when the other side isn't a Network MIDI.
  List<List<int>> add(List<int> bytes) {
    _buffer.addAll(bytes);
    if (!_greeted) {
      if (_buffer.length < magic.length) {
        return const [];
      }
      for (var i = 0; i < magic.length; i++) {
        if (_buffer[i] != magic[i]) {
          throw const FormatException('That is not a shared Network MIDI.');
        }
      }
      _buffer.removeRange(0, magic.length);
      _greeted = true;
    }
    final messages = <List<int>>[];
    var at = 0;
    while (at < _buffer.length && at + 1 + _buffer[at] <= _buffer.length) {
      messages.add(_buffer.sublist(at + 1, at + 1 + _buffer[at]));
      at += 1 + _buffer[at];
    }
    _buffer.removeRange(0, at);
    return messages;
  }
}

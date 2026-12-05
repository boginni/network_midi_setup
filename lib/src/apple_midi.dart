import 'dart:convert';
import 'dart:typed_data';

// The packets of an AppleMIDI (RTP-MIDI) network session, as macOS's
// Audio MIDI Setup speaks it. A session has two UDP ports, control and
// data (control + 1). Exchange packets start 0xFFFF and a two-letter
// command; MIDI goes in RTP packets. Times count 100 µs.

const _signature = 0xFFFF;
const _version = 2;

// RTP payload type for MIDI.
const _midiPayload = 0x61;

sealed class AppleMidiPacket {
  const AppleMidiPacket();

  // Null when it isn't one of the exchange packets.
  static AppleMidiPacket? decode(Uint8List bytes) {
    if (bytes.length < 4) {
      return null;
    }
    final data = ByteData.sublistView(bytes);
    if (data.getUint16(0) != _signature) {
      return null;
    }
    final command = ascii.decode(bytes.sublist(2, 4), allowInvalid: true);
    switch (command) {
      case 'IN' || 'OK' || 'NO' || 'BY' when bytes.length >= 16:
        final token = data.getUint32(8);
        final ssrc = data.getUint32(12);
        return switch (command) {
          'IN' => Invitation(token: token, ssrc: ssrc, name: _name(bytes)),
          'OK' => Accepted(token: token, ssrc: ssrc, name: _name(bytes)),
          'NO' => Rejected(token: token, ssrc: ssrc),
          _ => Goodbye(token: token, ssrc: ssrc),
        };
      case 'CK' when bytes.length >= 36:
        return Sync(
          ssrc: data.getUint32(4),
          count: data.getUint8(8),
          timestamps: [
            data.getUint64(12),
            data.getUint64(20),
            data.getUint64(28),
          ],
        );
      default:
        return null;
    }
  }

  static String _name(Uint8List bytes) {
    if (bytes.length <= 16) {
      return '';
    }
    final end = bytes.indexOf(0, 16);
    return utf8.decode(
      bytes.sublist(16, end < 0 ? bytes.length : end),
      allowMalformed: true,
    );
  }

  Uint8List encode();
}

// IN, OK, NO and BY share their layout; only IN and OK carry a name.
Uint8List _exchange(String command, int token, int ssrc, [String? name]) {
  final nameBytes = name == null ? const <int>[] : [...utf8.encode(name), 0];
  final data = ByteData(16 + nameBytes.length)
    ..setUint16(0, _signature)
    ..setUint8(2, command.codeUnitAt(0))
    ..setUint8(3, command.codeUnitAt(1))
    ..setUint32(4, _version)
    ..setUint32(8, token)
    ..setUint32(12, ssrc);
  final bytes = data.buffer.asUint8List();
  bytes.setRange(16, bytes.length, nameBytes);
  return bytes;
}

class Invitation extends AppleMidiPacket {
  const Invitation({required this.token, required this.ssrc, this.name = ''});

  final int token;
  final int ssrc;
  final String name;

  @override
  Uint8List encode() => _exchange('IN', token, ssrc, name);
}

class Accepted extends AppleMidiPacket {
  const Accepted({required this.token, required this.ssrc, this.name = ''});

  final int token;
  final int ssrc;
  final String name;

  @override
  Uint8List encode() => _exchange('OK', token, ssrc, name);
}

class Rejected extends AppleMidiPacket {
  const Rejected({required this.token, required this.ssrc});

  final int token;
  final int ssrc;

  @override
  Uint8List encode() => _exchange('NO', token, ssrc);
}

class Goodbye extends AppleMidiPacket {
  const Goodbye({required this.token, required this.ssrc});

  final int token;
  final int ssrc;

  @override
  Uint8List encode() => _exchange('BY', token, ssrc);
}

// Clock sync, three steps: count 0 carries the sender's time, count 1 adds
// the other side's, count 2 closes with the sender's again.
class Sync extends AppleMidiPacket {
  const Sync({
    required this.ssrc,
    required this.count,
    required this.timestamps,
  });

  final int ssrc;
  final int count;
  final List<int> timestamps;

  @override
  Uint8List encode() {
    final data = ByteData(36)
      ..setUint16(0, _signature)
      ..setUint8(2, 'C'.codeUnitAt(0))
      ..setUint8(3, 'K'.codeUnitAt(0))
      ..setUint32(4, ssrc)
      ..setUint8(8, count);
    for (final (i, t) in timestamps.indexed) {
      data.setUint64(12 + i * 8, t);
    }
    return data.buffer.asUint8List();
  }
}

// One RTP packet carrying one MIDI message, with no recovery journal: a
// short header, then its bytes, each status byte written out.
Uint8List midiPacket({
  required int sequence,
  required int timestamp,
  required int ssrc,
  required List<int> midi,
}) {
  final long = midi.length > 15;
  final header = ByteData(12)
    ..setUint8(0, 0x80)
    ..setUint8(1, _midiPayload)
    ..setUint16(2, sequence & 0xFFFF)
    ..setUint32(4, timestamp & 0xFFFFFFFF)
    ..setUint32(8, ssrc);
  return Uint8List.fromList([
    ...header.buffer.asUint8List(),
    if (long) ...[
      0x80 | (midi.length >> 8) & 0x0F,
      midi.length & 0xFF,
    ] else
      midi.length,
    ...midi,
  ]);
}

import 'dart:typed_data';

// A MIDI message as ALSA's snd_seq_event_t (28 bytes, little-endian):
// type, flags, tag, queue, time (8), source (client, port), dest (client,
// port), then 12 bytes of data. Sent straight away (queue DIRECT) to whoever
// subscribed to `port`. Null for what isn't a channel message.
Uint8List? alsaEventOf(List<int> midi, {required int port}) {
  if (midi.length < 2) {
    return null;
  }
  final channel = midi[0] & 0x0F;
  final data1 = midi[1] & 0x7F;
  final data2 = midi.length > 2 ? midi[2] & 0x7F : 0;
  final event = ByteData(28)
    ..setUint8(3, _queueDirect)
    ..setUint8(13, port)
    ..setUint8(14, _subscribers)
    ..setUint8(15, _unknownPort);

  void note(int type) => event
    ..setUint8(0, type)
    ..setUint8(16, channel)
    ..setUint8(17, data1)
    ..setUint8(18, data2);

  void control(int type, {required int param, required int value}) => event
    ..setUint8(0, type)
    ..setUint8(16, channel)
    ..setUint32(20, param, Endian.little)
    ..setInt32(24, value, Endian.little);

  switch (midi[0] & 0xF0) {
    case 0x90 when data2 > 0:
      note(_noteOn);
    case 0x80 || 0x90:
      note(_noteOff);
    case 0xA0:
      note(_keyPressure);
    case 0xB0:
      control(_controller, param: data1, value: data2);
    case 0xC0:
      control(_programChange, param: 0, value: data1);
    case 0xD0:
      control(_channelPressure, param: 0, value: data1);
    case 0xE0:
      control(_pitchBend, param: 0, value: (data2 << 7 | data1) - 8192);
    default:
      return null;
  }
  return event.buffer.asUint8List();
}

const _queueDirect = 253;
const _subscribers = 254;
const _unknownPort = 253;

const _noteOn = 6;
const _noteOff = 7;
const _keyPressure = 8;
const _controller = 10;
const _programChange = 11;
const _channelPressure = 12;
const _pitchBend = 13;

import 'dart:typed_data';

import 'package:network_midi_setup/network_midi_setup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('given an invitation '
      'when it is written '
      'then it is the AppleMIDI layout, and reads back', () {
    const invitation = Invitation(
      token: 0x01020304,
      ssrc: 0x0A0B0C0D,
      name: 'Pi',
    );

    final bytes = invitation.encode();

    expect(bytes, [
      0xFF, 0xFF, 0x49, 0x4E, 0, 0, 0, 2, 1, 2, 3, 4, 10, 11, 12, 13, //
      0x50, 0x69, 0,
    ]);
    final read = AppleMidiPacket.decode(bytes)! as Invitation;
    expect((read.token, read.ssrc, read.name), (0x01020304, 0x0A0B0C0D, 'Pi'));
  });

  test('given a clock sync '
      'when it is written and read '
      'then the count and the three times come back', () {
    const sync = Sync(ssrc: 7, count: 1, timestamps: [1, 1 << 40, 3]);

    final read = AppleMidiPacket.decode(sync.encode())! as Sync;

    expect(sync.encode(), hasLength(36));
    expect((read.ssrc, read.count), (7, 1));
    expect(read.timestamps, [1, 1 << 40, 3]);
  });

  test(
    'given a note on '
    'when it is put in an RTP packet '
    'then the header is version 2, payload 97, then its length and bytes',
    () {
      final packet = midiPacket(
        sequence: 0x10001,
        timestamp: 0x100000002,
        ssrc: 9,
        midi: [0x90, 60, 100],
      );

      expect(packet, [
        0x80, 0x61, 0, 1, 0, 0, 0, 2, 0, 0, 0, 9, //
        3, 0x90, 60, 100,
      ]);
      expect(AppleMidiPacket.decode(packet), isNull);
    },
  );

  test('given a message longer than 15 bytes '
      'when it is put in an RTP packet '
      'then its length takes two bytes', () {
    final packet = midiPacket(
      sequence: 0,
      timestamp: 0,
      ssrc: 0,
      midi: List.filled(20, 0),
    );

    expect(packet.sublist(12, 14), [0x80, 20]);
  });

  test('given bytes that are not an exchange packet '
      'when they are read '
      'then nothing comes back', () {
    expect(AppleMidiPacket.decode(Uint8List.fromList([1, 2, 3])), isNull);
    expect(
      AppleMidiPacket.decode(Uint8List.fromList([0xFF, 0xFF, 0x58, 0x58])),
      isNull,
    );
  });
}

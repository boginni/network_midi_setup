import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'alsa_seq_event.dart';
import 'virtual_midi_port.dart';

typedef _Open =
    Int32 Function(Pointer<Pointer<Void>>, Pointer<Utf8>, Int32, Int32);
typedef _OpenDart =
    int Function(Pointer<Pointer<Void>>, Pointer<Utf8>, int, int);
typedef _Name = Int32 Function(Pointer<Void>, Pointer<Utf8>);
typedef _NameDart = int Function(Pointer<Void>, Pointer<Utf8>);
typedef _Port = Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint32, Uint32);
typedef _PortDart = int Function(Pointer<Void>, Pointer<Utf8>, int, int);
typedef _Output = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef _OutputDart = int Function(Pointer<Void>, Pointer<Uint8>);
typedef _Close = Int32 Function(Pointer<Void>);
typedef _CloseDart = int Function(Pointer<Void>);

// A port of the ALSA sequencer, through libasound, that other programs
// (Vaibe Piano, a DAW, `aconnect`) can read from.
class AlsaVirtualMidiPort implements VirtualMidiPort {
  static final _lib = DynamicLibrary.open('libasound.so.2');
  static final _open = _lib.lookupFunction<_Open, _OpenDart>('snd_seq_open');
  static final _setName = _lib.lookupFunction<_Name, _NameDart>(
    'snd_seq_set_client_name',
  );
  static final _createPort = _lib.lookupFunction<_Port, _PortDart>(
    'snd_seq_create_simple_port',
  );
  static final _output = _lib.lookupFunction<_Output, _OutputDart>(
    'snd_seq_event_output_direct',
  );
  static final _close = _lib.lookupFunction<_Close, _CloseDart>(
    'snd_seq_close',
  );

  static const _openOutput = 1;
  // READ | SUBS_READ: others read from it and subscribe to it.
  static const _caps = 0x01 | 0x20;
  // MIDI_GENERIC | APPLICATION.
  static const _type = 0x02 | 0x100000;

  Pointer<Void> _seq = nullptr;
  int _port = -1;
  Pointer<Uint8> _event = nullptr;
  late Uint8List _eventBytes;

  @override
  Future<void> open(String name) async {
    await close();
    final handle = calloc<Pointer<Void>>();
    final device = 'default'.toNativeUtf8();
    final client = name.toNativeUtf8();
    try {
      _check(_open(handle, device, _openOutput, 0), 'snd_seq_open');
      _seq = handle.value;
      _check(_setName(_seq, client), 'snd_seq_set_client_name');
      _port = _createPort(_seq, client, _caps, _type);
      _check(_port, 'snd_seq_create_simple_port');
      _event = calloc<Uint8>(28);
      _eventBytes = _event.asTypedList(28);
    } catch (_) {
      await close();
      rethrow;
    } finally {
      calloc
        ..free(handle)
        ..free(device)
        ..free(client);
    }
  }

  @override
  void send(List<int> midi) {
    if (_seq == nullptr) {
      return;
    }
    final event = alsaEventOf(midi, port: _port);
    if (event != null) {
      _eventBytes.setAll(0, event);
      _output(_seq, _event);
    }
  }

  @override
  Future<void> close() async {
    if (_seq != nullptr) {
      _close(_seq);
      _seq = nullptr;
    }
    if (_event != nullptr) {
      calloc.free(_event);
      _event = nullptr;
    }
    _port = -1;
  }

  static void _check(int result, String call) {
    if (result < 0) {
      throw StateError('ALSA: $call failed ($result).');
    }
  }
}

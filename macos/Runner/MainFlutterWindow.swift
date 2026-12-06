import Cocoa
import CoreMIDI
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let virtualMidi = VirtualMidiSource()

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width: 560, height: 820))
    self.center()

    let channel = FlutterMethodChannel(
      name: "network_midi/virtual_midi",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [virtualMidi] call, result in
      virtualMidi.handle(call, result: result)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  // The close button and Cmd+W only hide the window; the app keeps running
  // with its icon in the menu bar (see AppDelegate).
  override func performClose(_ sender: Any?) {
    if let delegate = NSApp.delegate as? AppDelegate {
      delegate.hideWindow()
    } else {
      super.performClose(sender)
    }
  }
}

// A CoreMIDI virtual source: every Mac app lists it as a MIDI input, and
// plays what lib/src/virtual_midi/core_midi_virtual_port.dart sends it.
final class VirtualMidiSource {
  private var client = MIDIClientRef()
  private var source = MIDIEndpointRef()

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "open":
      close()
      let name = (call.arguments as? String) ?? "Network MIDI"
      var status = MIDIClientCreateWithBlock("Network MIDI" as CFString, &client, nil)
      if status == noErr {
        status = MIDISourceCreate(client, name as CFString, &source)
      }
      if status == noErr {
        result(nil)
      } else {
        close()
        result(FlutterError(
          code: "coremidi", message: "CoreMIDI could not make the input (\(status)).",
          details: nil))
      }
    case "send":
      if let data = call.arguments as? FlutterStandardTypedData {
        send([UInt8](data.data))
      }
      result(nil)
    case "close":
      close()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func send(_ bytes: [UInt8]) {
    guard source != 0, !bytes.isEmpty else { return }
    var packets = MIDIPacketList()
    var packet = MIDIPacketListInit(&packets)
    // Timestamp 0: now.
    packet = MIDIPacketListAdd(
      &packets, MemoryLayout<MIDIPacketList>.size, packet, 0, bytes.count, bytes)
    MIDIReceived(source, &packets)
  }

  private func close() {
    if source != 0 {
      MIDIEndpointDispose(source)
      source = 0
    }
    if client != 0 {
      MIDIClientDispose(client)
      client = 0
    }
  }
}

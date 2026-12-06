# network_midi_setup

**Network MIDI** plays a MIDI keyboard plugged into one computer on another,
over the local network. The same app runs on both:

- **Share this keyboard** (Linux): reads the keyboard and announces it on the
  network.
- **Receive a keyboard** (Linux, macOS): lists the keyboards shared nearby;
  pick one and it becomes a MIDI input on this computer, named after it, that
  any app can use (GarageBand, Logic, Vaibe Piano, a DAW...).

No addresses, no Audio MIDI Setup. What was picked is kept, and both sides
carry on by themselves when opened again.

## Install

On Linux (needs Flutter and `alsa-utils`):

```bash
./install.sh              # build and add "Network MIDI" to the app menu
./install.sh --uninstall
```

On the Mac (needs Flutter and Xcode):

```bash
./install_macos.sh              # build and install into ~/Applications
./install_macos.sh --uninstall
```

## Use

1. On the computer with the keyboard: open Network MIDI, keep **Share this
   keyboard**, press **Start sharing**.
2. On the other: open Network MIDI, pick **Receive a keyboard**, press
   **Connect** next to the keyboard that shows up. The first time, macOS asks
   whether Network MIDI may find devices on the local network: allow it.
3. In any app there, choose the MIDI input it names.

Both need to be on the same network. If the keyboard doesn't show up (some
Wi-Fi networks block finding devices), open **Not in the list? Connect by
address** and type the address the sharing computer shows under its button.

On Linux, closing the window doesn't stop it: it goes on in the background,
with an icon in the top bar's tray. Click the icon for **Show Network MIDI**
or **Quit**; opening the app from the menu also brings the window back. (This
needs a tray: Ubuntu has one; plain GNOME needs the AppIndicator extension.
Without one, closing the window quits.)

On the Mac it's the same, with a piano-keys icon in the menu bar: a closed
window leaves the Dock and Cmd+Tab until you pick **Show Network MIDI** there
(or open the app again).

Settings are kept in `~/.config/network_midi/settings.conf`.

## How it works

- **Finding:** the sharer broadcasts a small announcement every second on UDP
  port 5098; one not heard from for 3.5 s is gone.
- **Notes:** over TCP (port 5097, or any free one), with delays switched off.
  TCP never loses a message, so a note off can't go missing. A heartbeat every
  second lets a silent drop be noticed within 3.5 s.
- **No stuck notes:** when the link drops, the keyboard is unplugged or either
  side stops, every key and pedal still held is let go on the receiving side.
  The receiver connects again by itself.
- **The virtual input:** an ALSA sequencer port on Linux (libasound through
  FFI), a CoreMIDI virtual source on the Mac
  (`macos/Runner/MainFlutterWindow.swift`). Windows has no way to make one
  without a driver such as loopMIDI, so it isn't supported there.
- A firewall on the sharing computer must let in TCP 5097; on the receiving
  one, UDP 5098.

## From a terminal: a Mac's network session

`network-midi` sends a Linux keyboard straight into a session of the Mac's
Audio MIDI Setup (RTP-MIDI), with nothing installed on the Mac:

```bash
./network-midi list                                # the keyboards here
./network-midi set --host 192.168.0.12 --port 5004 # the Mac's address
./network-midi send                                # Ctrl+C to stop
```

On the Mac: Audio MIDI Setup > Window > Show MIDI Studio > Network; add a
session under My Sessions, tick it, and set "Who may connect to me" to Anyone.
`show` prints the kept options; `--device` picks any ALSA port; `--name` is how
the Mac lists this machine.

## Development

```bash
flutter analyze
flutter test     # includes a real link on localhost and a stand-in Mac session
flutter run -d linux
```

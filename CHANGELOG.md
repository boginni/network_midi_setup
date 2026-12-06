## Unreleased

- Linux: closing the window hides it in the panel's tray and the app carries
  on sharing or receiving; the tray icon shows it again or quits. Opening the
  app again brings back the one running. Where the desktop has no tray,
  closing quits as before.
- macOS: the same with an icon in the menu bar; a closed window leaves the
  Dock and Cmd+Tab until shown again.

## 0.3.1

- Announces on every network this machine is on, so a Mac on its Wi-Fi
  hotspot finds it (the general broadcast only leaves by the default route).
- A keyboard that stops at once is started again after a second, not in a
  tight loop.

## 0.3.0

- Two modes in the window: share a keyboard (Linux) or receive one (Linux,
  macOS) as a virtual MIDI input. The receiver finds sharers by itself;
  their own link over TCP, with heartbeats and every held note let go when it
  drops. Picks are kept and carried on at the next start.
- A macOS build, with `install_macos.sh`.
- The Audio MIDI Setup way moved to the terminal command only.
- Fixed: stopping left `aseqdump` running and never finished.

## 0.2.0

- A window: the Mac's address and port, the keyboard, Start/Stop, the status
  and a log, with the Mac's setup steps. `install.sh` adds it to the app menu.
- Options kept in `~/.config/network_midi/settings.conf`, shared with the
  command.
- Stopping while still inviting the Mac stops at once.

## 0.1.0

- `list`, `set`, `show` and `send`: a Linux MIDI keyboard to a Mac's network
  MIDI session.

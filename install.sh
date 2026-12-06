#!/usr/bin/env bash
# Builds Network MIDI and installs it for the current user, so it shows up in
# the desktop's app menu. Run it again after changing the code to update it.
#
#   ./install.sh              build and install (or update)
#   ./install.sh --uninstall  remove the app and its menu entry
set -euo pipefail

app_id=com.example.network_midi_setup
install_dir="$HOME/.local/share/network_midi"
desktop_file="$HOME/.local/share/applications/$app_id.desktop"
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

refresh_menu() {
  if command -v update-desktop-database >/dev/null; then
    update-desktop-database "$(dirname "$desktop_file")" || true
  fi
}

if [[ "${1:-}" == --uninstall ]]; then
  rm -rf "$install_dir"
  rm -f "$desktop_file"
  refresh_menu
  echo "Network MIDI uninstalled."
  exit 0
elif [[ $# -gt 0 ]]; then
  echo "usage: $0 [--uninstall]" >&2
  exit 2
fi

if pgrep -x network_midi_se >/dev/null; then
  echo "Network MIDI is running; quit it first (tray icon > Quit) so it can be replaced." >&2
  exit 1
fi

echo "Building..."
(cd "$project_dir" && flutter build linux --release)

# Copy next to the old install and swap, so a failed copy never leaves a
# half-updated app behind.
staging="$install_dir.new"
rm -rf "$staging"
cp -a "$project_dir/build/linux/x64/release/bundle/." "$staging/"
rm -rf "$install_dir"
mv "$staging" "$install_dir"

mkdir -p "$(dirname "$desktop_file")"
cat >"$desktop_file" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Network MIDI
Comment=Play a MIDI keyboard on another computer over the network
Exec=$install_dir/network_midi_setup
Icon=network-wireless
Categories=AudioVideo;Audio;Music;
Keywords=midi;network;mac;keyboard;rtp;
StartupWMClass=$app_id
Terminal=false
DESKTOP
refresh_menu

echo "Network MIDI installed to $install_dir"

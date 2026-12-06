#!/usr/bin/env bash
# Builds Network MIDI on a Mac and installs it into ~/Applications, so it
# opens from Launchpad or Spotlight. Run it again to update it.
#
#   ./install_macos.sh              build and install (or update)
#   ./install_macos.sh --uninstall  remove it
set -euo pipefail

app="Network MIDI.app"
install_dir="$HOME/Applications"
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ "$(uname)" != Darwin ]]; then
  echo "This is for macOS; on Linux use ./install.sh" >&2
  exit 1
fi

if [[ "${1:-}" == --uninstall ]]; then
  rm -rf "$install_dir/$app"
  echo "Network MIDI uninstalled."
  exit 0
elif [[ $# -gt 0 ]]; then
  echo "usage: $0 [--uninstall]" >&2
  exit 2
fi

if pgrep -x "Network MIDI" >/dev/null; then
  echo "Network MIDI is running; quit it first (menu bar icon > Quit) so it can be replaced." >&2
  exit 1
fi

echo "Building..."
(cd "$project_dir" && flutter build macos --release)

mkdir -p "$install_dir"
staging="$install_dir/.$app.new"
rm -rf "$staging"
cp -R "$project_dir/build/macos/Build/Products/Release/$app" "$staging"
rm -rf "$install_dir/$app"
mv "$staging" "$install_dir/$app"

echo "Network MIDI installed to $install_dir/$app"

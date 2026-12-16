#!/usr/bin/env bash
# Install or uninstall dictation-key.
#
# Usage: ./install.sh [--uninstall]
set -eu

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dictation-key"
CONFIG="$CONFIG_DIR/config.conf"
TARGET="$BIN_DIR/dictation-key"
STATE_DIR="${XDG_RUNTIME_DIR:-/tmp/dictation-key-$UID}"

usage() {
  cat <<'EOF'
Usage: ./install.sh [--uninstall]

Without options, installs dictation-key to ~/.local/bin and copies
config.example.conf to ~/.config/dictation-key/config.conf if no config
exists yet.

  --uninstall   Remove the installed script (the config is kept)
  -h, --help    Show this help
EOF
}

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

case "${1:-}" in
  "")
    install -d "$BIN_DIR"
    install -m 755 "$SCRIPT_DIR/dictation-key" "$TARGET"
    echo "Installed $TARGET"

    if [[ -e "$CONFIG" ]]; then
      echo "Config already exists: $CONFIG"
    else
      install -d "$CONFIG_DIR"
      install -m 644 "$SCRIPT_DIR/config.example.conf" "$CONFIG"
      echo "Created default config: $CONFIG"
    fi

    case ":$PATH:" in
      *":$BIN_DIR:"*) ;;
      *) echo "Note: $BIN_DIR is not in your PATH" ;;
    esac
    ;;
  --uninstall)
    if [[ -e "$TARGET" ]]; then
      rm -f "$TARGET"
      echo "Removed $TARGET"
    else
      echo "Not installed: $TARGET"
    fi
    rm -f "$STATE_DIR/dictation-key.state"
    rm -f "$STATE_DIR/dictation-key.lock"
    if [[ -e "$CONFIG" ]]; then
      echo "Config kept at $CONFIG; delete it manually if you no longer need it."
    fi
    ;;
  -h|--help)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

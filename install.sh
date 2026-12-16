#!/usr/bin/env bash
# Install or uninstall dictation-key.
#
# Usage: ./install.sh [--uninstall]
#        curl -fsSL <install.sh url> | bash
set -eu

# Companion files come from this directory when running a checkout, and from
# RAW_BASE when install.sh is piped from curl.
SCRIPT_PATH="${BASH_SOURCE[0]:-}"
SCRIPT_DIR=""
if [[ -n "$SCRIPT_PATH" && -f "$SCRIPT_PATH" ]]; then
  SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
fi
RAW_BASE="${DICTATION_KEY_RAW_BASE:-https://raw.githubusercontent.com/cbenz/dictation-key/main}"

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dictation-key"
CONFIG="$CONFIG_DIR/config.conf"
TARGET="$BIN_DIR/dictation-key"
STATE_DIR="${XDG_RUNTIME_DIR:-/tmp/dictation-key-$UID}"

usage() {
  cat <<'EOF'
Usage: ./install.sh [--uninstall]
       curl -fsSL <install.sh url> | bash
       curl -fsSL <install.sh url> | bash -s -- --uninstall

Without options, installs dictation-key to ~/.local/bin and copies
config.example.conf to ~/.config/dictation-key/config.conf if no config
exists yet. Set DICTATION_KEY_RAW_BASE to fetch the files from another URL
when install.sh is piped.

  --uninstall   Remove the installed script (the config is kept)
  -h, --help    Show this help
EOF
}

require_curl() {
  if ! command -v curl >/dev/null 2>&1; then
    echo "curl is required to install from the published script" >&2
    exit 1
  fi
}

install_file() {
  local name="$1" dest="$2" mode="$3"
  if [[ -n "$SCRIPT_DIR" && -r "$SCRIPT_DIR/$name" ]]; then
    install -m "$mode" "$SCRIPT_DIR/$name" "$dest"
    return
  fi
  require_curl
  local tmp
  tmp="$(mktemp "${dest}.XXXXXX")"
  if ! curl -fsSL "$RAW_BASE/$name" -o "$tmp"; then
    rm -f "$tmp"
    echo "Failed to download $RAW_BASE/$name" >&2
    exit 1
  fi
  chmod "$mode" "$tmp"
  mv -f "$tmp" "$dest"
}

if [[ $# -gt 1 ]]; then
  usage >&2
  exit 2
fi

case "${1:-}" in
  "")
    install -d "$BIN_DIR"
    install_file dictation-key "$TARGET" 755
    echo "Installed $TARGET"

    if [[ -e "$CONFIG" ]]; then
      echo "Config already exists: $CONFIG"
    else
      install -d "$CONFIG_DIR"
      install_file config.example.conf "$CONFIG" 644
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

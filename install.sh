#!/usr/bin/env bash
# Install or uninstall dictation-key.
#
# Usage: ./install.sh [--sway] [--uninstall]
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
SWAY_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/sway/config"
SWAY_START="# >>> dictation-key >>>"
SWAY_END="# <<< dictation-key <<<"

usage() {
  cat <<'EOF'
Usage: ./install.sh [--sway] [--uninstall]
       curl -fsSL <install.sh url> | bash
       curl -fsSL <install.sh url> | bash -s -- --sway
       curl -fsSL <install.sh url> | bash -s -- --uninstall

Without options, installs dictation-key to ~/.local/bin and copies
config.example.conf to ~/.config/dictation-key/config.conf if no config
exists yet. Set DICTATION_KEY_RAW_BASE to fetch the files from another URL
when install.sh is piped.

  --sway        Add or update the key bindings in ~/.config/sway/config
  --uninstall   Remove the installed script and Sway block (config is kept)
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

sway_block() {
  cat <<EOF
$SWAY_START
# Managed by dictation-key install.sh; do not edit.
bindsym --no-repeat Print exec $TARGET press
bindsym --release Print exec $TARGET release
bindsym Shift+Print exec $TARGET cancel
$SWAY_END
EOF
}

sway_conflicts() {
  awk '
    $1 == "bindsym" {
      i = 2
      while (i <= NF && $i ~ /^--/) i++
      if ($i == "Print" || $i == "Shift+Print") {
        print
        found = 1
      }
    }
    END { exit !found }
  ' "$SWAY_CONFIG"
}

check_sway_config() {
  [[ -f "$SWAY_CONFIG" ]] || return 0
  if grep -qF "$SWAY_START" "$SWAY_CONFIG"; then
    if ! grep -qF "$SWAY_END" "$SWAY_CONFIG"; then
      echo "Refusing to modify $SWAY_CONFIG: $SWAY_START has no matching $SWAY_END" >&2
      exit 1
    fi
    return 0
  fi
  if grep -qF "$SWAY_END" "$SWAY_CONFIG"; then
    echo "Refusing to modify $SWAY_CONFIG: $SWAY_END has no matching $SWAY_START" >&2
    exit 1
  fi
  local conflicts
  if conflicts="$(sway_conflicts)"; then
    echo "Refusing to modify $SWAY_CONFIG: an existing binding uses Print:" >&2
    printf '%s\n' "$conflicts" >&2
    exit 1
  fi
}

sway_temp() {
  local tmp
  tmp="$(mktemp "${SWAY_CONFIG}.XXXXXX")"
  if [[ -e "$SWAY_CONFIG" ]]; then
    chmod --reference="$SWAY_CONFIG" "$tmp"
  else
    chmod 644 "$tmp"
  fi
  printf '%s\n' "$tmp"
}

reload_sway() {
  if [[ -n "${SWAYSOCK:-}" ]] && command -v swaymsg >/dev/null 2>&1; then
    swaymsg reload >/dev/null 2>&1 || true
    echo "Reloaded Sway"
  fi
}

install_sway_config() {
  check_sway_config
  install -d "$(dirname -- "$SWAY_CONFIG")"
  local block tmp
  block="$(mktemp)"
  sway_block > "$block"
  tmp="$(sway_temp)"
  if [[ ! -e "$SWAY_CONFIG" ]]; then
    cp "$block" "$tmp"
    mv -f "$tmp" "$SWAY_CONFIG"
    echo "Added dictation-key key bindings to $SWAY_CONFIG"
  elif grep -qF "$SWAY_START" "$SWAY_CONFIG"; then
    awk -v bf="$block" -v s="$SWAY_START" -v e="$SWAY_END" '
      $0 == s {
        while ((getline line < bf) > 0) print line
        close(bf)
        skip = 1
        next
      }
      $0 == e { skip = 0; next }
      !skip
    ' "$SWAY_CONFIG" > "$tmp"
    mv -f "$tmp" "$SWAY_CONFIG"
    echo "Updated dictation-key key bindings in $SWAY_CONFIG"
  else
    {
      cat "$SWAY_CONFIG"
      if [[ -s "$SWAY_CONFIG" ]]; then
        [[ "$(tail -c 1 "$SWAY_CONFIG"; printf x)" == $'\nx' ]] || printf '\n'
        printf '\n'
      fi
      cat "$block"
    } > "$tmp"
    mv -f "$tmp" "$SWAY_CONFIG"
    echo "Added dictation-key key bindings to $SWAY_CONFIG"
  fi
  rm -f "$block"
  reload_sway
}

remove_sway_config() {
  [[ -f "$SWAY_CONFIG" ]] || return 0
  grep -qF "$SWAY_START" "$SWAY_CONFIG" || return 0
  if ! grep -qF "$SWAY_END" "$SWAY_CONFIG"; then
    echo "Refusing to modify $SWAY_CONFIG: $SWAY_START has no matching $SWAY_END" >&2
    exit 1
  fi
  local tmp
  tmp="$(sway_temp)"
  awk -v s="$SWAY_START" -v e="$SWAY_END" '
    $0 == s { skip = 1; next }
    $0 == e { skip = 0; next }
    !skip
  ' "$SWAY_CONFIG" > "$tmp"
  mv -f "$tmp" "$SWAY_CONFIG"
  echo "Removed dictation-key key bindings from $SWAY_CONFIG"
  reload_sway
}

install_sway=0
uninstall=0
for arg in "$@"; do
  case "$arg" in
    --sway) install_sway=1 ;;
    --uninstall) uninstall=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

if (( uninstall == 1 )); then
  if [[ -e "$TARGET" ]]; then
    rm -f "$TARGET"
    echo "Removed $TARGET"
  else
    echo "Not installed: $TARGET"
  fi
  rm -f "$STATE_DIR/dictation-key.state"
  rm -f "$STATE_DIR/dictation-key.lock"
  remove_sway_config
  if [[ -e "$CONFIG" ]]; then
    echo "Config kept at $CONFIG; delete it manually if you no longer need it."
  fi
  exit 0
fi

if (( install_sway == 1 )); then
  check_sway_config
fi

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

if (( install_sway == 1 )); then
  install_sway_config
fi

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "Note: $BIN_DIR is not in your PATH" ;;
esac

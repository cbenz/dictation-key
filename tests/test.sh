#!/usr/bin/env bash
# Tests for dictation-key, run with ./tests/test.sh
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/dictation-key"
unset SWAYSOCK

fail() {
  echo "  FAIL: $*" >&2
  exit 1
}

write_config() {
  local mode="$1" hold_ms="$2" double_tap_ms="$3" latch_ms="${4:-1000}"
  cat > "$XDG_CONFIG_HOME/dictation-key/config.conf" <<EOF
mode=$mode
hold_ms=$hold_ms
double_tap_ms=$double_tap_ms
latch_ms=$latch_ms
cmd_start="echo start >> '$LOG'"
cmd_stop="echo stop >> '$LOG'"
cmd_cancel="echo cancel >> '$LOG'"
EOF
}

# Dictation timestamps come from a fake date on PATH so the timing assertions
# do not depend on how fast the CI runner starts bash.
new_env() {
  local mode="$1" hold_ms="$2" double_tap_ms="$3" latch_ms="${4:-1000}"
  T="$(mktemp -d)"
  trap 'rm -rf "$T"' EXIT
  export XDG_CONFIG_HOME="$T/config"
  export XDG_RUNTIME_DIR="$T/run"
  mkdir -p "$XDG_CONFIG_HOME/dictation-key" "$XDG_RUNTIME_DIR" "$T/bin"
  printf '#!/bin/sh\ncat "$CLOCK_FILE"\n' > "$T/bin/date"
  chmod +x "$T/bin/date"
  export PATH="$T/bin:$PATH"
  export CLOCK_FILE="$T/clock"
  clock 1000
  LOG="$T/log"
  : > "$LOG"
  write_config "$mode" "$hold_ms" "$double_tap_ms" "$latch_ms"
}

clock() {
  printf '%s\n' "$1" > "$CLOCK_FILE"
}

wait_line() {
  local line="$1" i
  for ((i = 0; i < 200; i++)); do
    grep -qx "$line" "$LOG" 2>/dev/null && return 0
    sleep 0.01
  done
  return 1
}

wait_count() {
  local want="$1" i got
  for ((i = 0; i < 200; i++)); do
    got=$(wc -l < "$LOG" 2>/dev/null || echo 0)
    (( got >= want )) && return 0
    sleep 0.01
  done
  return 1
}

assert_log() {
  local want="$1" got
  got=$(cat "$LOG")
  [[ "$got" == "$want" ]] || fail "log: want [$want], got [$got]"
}

double_tap() {
  "$SCRIPT" press
  "$SCRIPT" release
  "$SCRIPT" press
  "$SCRIPT" release
}

test_hold_starts_and_release_stops() {
  new_env auto 50 600
  "$SCRIPT" press
  wait_line start || fail "start not called after hold_ms"
  clock 3001
  "$SCRIPT" release
  wait_line stop || fail "stop not called on release"
  assert_log $'start\nstop'
}

test_release_past_threshold_before_timer() {
  new_env auto 5000 300
  "$SCRIPT" press
  clock 8000
  "$SCRIPT" release
  assert_log $'start\nstop'
}

test_auto_hold_release_within_latch_window_keeps_recording() {
  new_env auto 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called after hold_ms"
  clock 1500
  "$SCRIPT" release
  sleep 0.05
  assert_log $'start'
  clock 3000
  "$SCRIPT" press
  sleep 0.1
  clock 4500
  "$SCRIPT" release
  wait_line stop || fail "stop not called on next release"
  assert_log $'start\nstop'
}

test_auto_hold_release_after_latch_window_stops() {
  new_env auto 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called after hold_ms"
  clock 3001
  "$SCRIPT" release
  wait_line stop || fail "stop not called after the latch window"
  assert_log $'start\nstop'
}

test_auto_latch_stop_press_and_double_tap() {
  new_env auto 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called after hold_ms"
  clock 1500
  "$SCRIPT" release
  sleep 0.05
  clock 2000
  "$SCRIPT" press
  clock 2100
  "$SCRIPT" release
  wait_line stop || fail "stop not called on the stop press"
  assert_log $'start\nstop'
  clock 3000
  double_tap
  wait_count 3 || fail "double-tap did not start in auto"
  "$SCRIPT" cancel
  wait_line cancel || fail "cancel not called"
  assert_log $'start\nstop\nstart\ncancel'
}

test_single_tap_does_nothing_in_auto() {
  new_env auto 5000 600
  "$SCRIPT" press
  clock 1050
  "$SCRIPT" release
  assert_log ""
}

test_auto_double_tap_starts_and_single_tap_stops() {
  new_env auto 5000 600
  double_tap
  wait_line start || fail "start not called on double-tap"
  clock 2000
  "$SCRIPT" press
  clock 2050
  "$SCRIPT" release
  wait_line stop || fail "single tap did not stop the recording"
  assert_log $'start\nstop'
  clock 3000
  double_tap
  wait_count 3 || fail "double-tap did not start again after stop"
  assert_log $'start\nstop\nstart'
}

test_hold_does_not_stop_double_tap_recording() {
  new_env auto 50 600
  double_tap
  wait_line start || fail "start not called on double-tap"
  clock 2000
  "$SCRIPT" press
  sleep 0.1
  clock 3000
  "$SCRIPT" release
  assert_log $'start'
  clock 4000
  "$SCRIPT" press
  clock 4020
  "$SCRIPT" release
  wait_line stop || fail "single tap did not stop the recording"
  assert_log $'start\nstop'
}

test_push_to_talk_ignores_taps_and_double_taps() {
  new_env push-to-talk 5000 600
  "$SCRIPT" press
  clock 1020
  "$SCRIPT" release
  double_tap
  assert_log ""
  write_config push-to-talk 50 600
  clock 2000
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  "$SCRIPT" release
  wait_line stop || fail "stop not called on release"
  assert_log $'start\nstop'
}

test_double_tap_mode_hold_does_nothing_and_single_tap_stops() {
  new_env double-tap 5000 600
  "$SCRIPT" press
  clock 6000
  "$SCRIPT" release
  clock 7000
  "$SCRIPT" press
  clock 7050
  "$SCRIPT" release
  assert_log ""
  clock 8000
  double_tap
  wait_line start || fail "start not called on double-tap"
  # Holding while a double-tap recording runs must not stop it.
  clock 9000
  "$SCRIPT" press
  sleep 0.05
  clock 15000
  "$SCRIPT" release
  assert_log $'start'
  # A single tap stops it, then a new double-tap starts again.
  clock 16000
  "$SCRIPT" press
  clock 16050
  "$SCRIPT" release
  wait_line stop || fail "single tap did not stop the recording"
  assert_log $'start\nstop'
  clock 17000
  double_tap
  wait_count 3 || fail "double-tap did not start again after stop"
  "$SCRIPT" cancel
  wait_line cancel || fail "cancel not called"
  assert_log $'start\nstop\nstart\ncancel'
}

test_double_tap_mode_ignores_taps_outside_window() {
  new_env double-tap 5000 600
  clock 1000
  "$SCRIPT" press
  clock 1050
  "$SCRIPT" release
  clock 1800
  "$SCRIPT" press
  clock 1850
  "$SCRIPT" release
  sleep 0.05
  assert_log ""
}

test_latch_release_within_window_keeps_recording() {
  new_env latch 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 1500
  "$SCRIPT" release
  sleep 0.05
  assert_log $'start'
  clock 3000
  "$SCRIPT" press
  sleep 0.1
  clock 4500
  "$SCRIPT" release
  wait_line stop || fail "stop not called on next release"
  assert_log $'start\nstop'
}

test_latch_release_after_window_stops() {
  new_env latch 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 3001
  "$SCRIPT" release
  wait_line stop || fail "stop not called on late release"
  assert_log $'start\nstop'
}

test_latch_deadline_anchored_to_press() {
  new_env latch 50 600 1000
  "$SCRIPT" press
  clock 1500
  wait_line start || fail "start not called on hold"
  # Deadline is press_ts + hold_ms + latch_ms = 2050 even though the hold
  # timer woke up at clock 1500; 2060 must stop, not latch.
  clock 2060
  "$SCRIPT" release
  wait_line stop || fail "deadline shifted with a delayed hold timer"
  assert_log $'start\nstop'
}

test_latch_stop_press_held_long_still_stops() {
  new_env latch 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 1500
  "$SCRIPT" release
  sleep 0.05
  clock 2000
  "$SCRIPT" press
  sleep 0.1
  clock 5000
  "$SCRIPT" release
  wait_line stop || fail "stop not called after holding the stop press"
  assert_log $'start\nstop'
}

test_latch_short_tap_and_double_tap_do_nothing() {
  new_env latch 5000 600 1000
  "$SCRIPT" press
  clock 1050
  "$SCRIPT" release
  double_tap
  sleep 0.05
  assert_log ""
}

test_latch_release_at_threshold_before_timer_latches() {
  new_env latch 5000 600 1000
  "$SCRIPT" press
  clock 6100
  "$SCRIPT" release
  wait_line start || fail "start not called on release past threshold"
  sleep 0.05
  assert_log $'start'
  clock 7000
  "$SCRIPT" press
  clock 7100
  "$SCRIPT" release
  wait_line stop || fail "stop not called on next release"
  assert_log $'start\nstop'
}

test_latch_release_past_threshold_and_window_stops() {
  new_env latch 5000 600 500
  "$SCRIPT" press
  clock 7000
  "$SCRIPT" release
  wait_line start || fail "start not called on release past threshold"
  wait_line stop || fail "stop not called when window also elapsed"
  assert_log $'start\nstop'
}

test_cancel_clears_latched_state() {
  new_env latch 50 600 1000
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 1500
  "$SCRIPT" release
  sleep 0.05
  "$SCRIPT" cancel
  wait_line cancel || fail "cancel not called"
  assert_log $'start\ncancel'
  clock 2000
  "$SCRIPT" press
  clock 2020
  "$SCRIPT" release
  sleep 0.05
  assert_log $'start\ncancel'
  clock 3000
  "$SCRIPT" press
  wait_count 3 || fail "hold after cancel did not start"
  clock 5000
  "$SCRIPT" release
  wait_line stop || fail "stop not called"
  assert_log $'start\ncancel\nstart\nstop'
}

test_cancel_stops_hold_and_clears_state() {
  new_env auto 50 600
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 2000
  "$SCRIPT" cancel
  wait_line cancel || fail "cancel not called"
  "$SCRIPT" release
  assert_log $'start\ncancel'
}

test_cancel_clears_double_tap_state() {
  new_env auto 50 600
  double_tap
  wait_line start || fail "start not called on double-tap"
  "$SCRIPT" cancel
  wait_line cancel || fail "cancel not called"
  clock 2000
  "$SCRIPT" press
  wait_count 3 || fail "hold ignored after cancel cleared double-tap state"
  clock 4001
  "$SCRIPT" release
  wait_line stop || fail "stop not called"
  assert_log $'start\ncancel\nstart\nstop'
}

test_repeated_press_is_ignored() {
  new_env auto 50 600
  "$SCRIPT" press
  "$SCRIPT" press
  wait_line start || fail "start not called on hold"
  clock 3001
  "$SCRIPT" release
  wait_line stop || fail "stop not called on release"
  assert_log $'start\nstop'
}

test_empty_commands_are_noops() {
  new_env auto 50 600
  cat > "$XDG_CONFIG_HOME/dictation-key/config.conf" <<'EOF'
mode=auto
hold_ms=50
double_tap_ms=600
cmd_start=""
cmd_stop=""
cmd_cancel=""
EOF
  "$SCRIPT" press
  sleep 0.1
  clock 2000
  "$SCRIPT" release
  "$SCRIPT" cancel
}

test_invalid_config_falls_back_to_defaults() {
  new_env auto 50 600
  cat > "$XDG_CONFIG_HOME/dictation-key/config.conf" <<EOF
mode=bogus
hold_ms=250
double_tap_ms=600
cmd_start="echo start >> '$LOG'"
EOF
  double_tap
  wait_line start || fail "fallback did not keep auto mode"
  assert_log $'start'
}

test_help_and_bad_usage() {
  "$SCRIPT" --help >/dev/null || fail "--help did not exit 0"
  if "$SCRIPT" bogus >/dev/null 2>&1; then
    fail "bad argument did not fail"
  else
    [[ $? -eq 2 ]] || fail "bad argument should exit 2"
  fi
}

new_install_env() {
  T="$(mktemp -d)"
  trap 'rm -rf "$T"' EXIT
  export HOME="$T"
  export XDG_CONFIG_HOME="$T/config"
  export XDG_RUNTIME_DIR="$T/run"
  mkdir -p "$XDG_CONFIG_HOME/sway" "$XDG_RUNTIME_DIR"
  SWAY_CONF="$XDG_CONFIG_HOME/sway/config"
}

test_install_sway_adds_block_idempotently() {
  new_install_env
  printf 'bindsym $mod+Return exec foot\n' > "$SWAY_CONF"
  "$ROOT/install.sh" --sway >/dev/null
  grep -qF '# >>> dictation-key >>>' "$SWAY_CONF" || fail "block not added"
  grep -qF 'bindsym $mod+Return exec foot' "$SWAY_CONF" || fail "user config lost"
  cp "$SWAY_CONF" "$T/once"
  "$ROOT/install.sh" --sway >/dev/null
  cmp -s "$T/once" "$SWAY_CONF" || fail "second install changed the config"
  [[ $(grep -cF '# >>> dictation-key >>>' "$SWAY_CONF") -eq 1 ]] || fail "duplicate blocks"
}

test_install_sway_replaces_outdated_block() {
  new_install_env
  cat > "$SWAY_CONF" <<'EOF'
# my config
bindsym $mod+Return exec foot
# >>> dictation-key >>>
# stale content
bindsym --no-repeat Print exec /old/path press
# <<< dictation-key <<<
# trailing user line
bindsym $mod+d exec fuzzel
EOF
  "$ROOT/install.sh" --sway >/dev/null
  grep -qF '# stale content' "$SWAY_CONF" && fail "stale block kept"
  grep -qF '# my config' "$SWAY_CONF" || fail "leading user content lost"
  grep -qF '# trailing user line' "$SWAY_CONF" || fail "trailing user content lost"
  grep -qF "exec $T/.local/bin/dictation-key press" "$SWAY_CONF" || fail "new binding missing"
  [[ $(grep -cF '# >>> dictation-key >>>' "$SWAY_CONF") -eq 1 ]] || fail "duplicate blocks"
}

test_install_sway_allows_modified_print_bindings() {
  new_install_env
  printf 'bindsym $mod+Print exec annotate\nbindsym $mod+Shift+Print exec screen\n' > "$SWAY_CONF"
  "$ROOT/install.sh" --sway >/dev/null || fail "unrelated Print bindings blocked install"
  grep -qF '# >>> dictation-key >>>' "$SWAY_CONF" || fail "block not added"
  grep -qF 'bindsym $mod+Print exec annotate' "$SWAY_CONF" || fail "existing bindings lost"
}

test_install_sway_refuses_conflict() {
  new_install_env
  printf 'bindsym --no-repeat Print exec something\n' > "$SWAY_CONF"
  cp "$SWAY_CONF" "$T/orig"
  if "$ROOT/install.sh" --sway >/dev/null 2>&1; then
    fail "install should refuse conflicting binding"
  fi
  cmp -s "$T/orig" "$SWAY_CONF" || fail "config modified on conflict"
  [[ ! -e "$T/.local/bin/dictation-key" ]] || fail "script installed despite conflict"
}

test_uninstall_removes_sway_block() {
  new_install_env
  printf 'bindsym $mod+Return exec foot\n' > "$SWAY_CONF"
  "$ROOT/install.sh" --sway >/dev/null
  "$ROOT/install.sh" --uninstall >/dev/null
  grep -qF '# >>> dictation-key >>>' "$SWAY_CONF" && fail "block not removed"
  grep -qF 'bindsym $mod+Return exec foot' "$SWAY_CONF" || fail "user config lost"
  [[ ! -e "$T/.local/bin/dictation-key" ]] || fail "script not removed"
}

tests=(
  test_hold_starts_and_release_stops
  test_release_past_threshold_before_timer
  test_auto_hold_release_within_latch_window_keeps_recording
  test_auto_hold_release_after_latch_window_stops
  test_auto_latch_stop_press_and_double_tap
  test_single_tap_does_nothing_in_auto
  test_auto_double_tap_starts_and_single_tap_stops
  test_hold_does_not_stop_double_tap_recording
  test_push_to_talk_ignores_taps_and_double_taps
  test_double_tap_mode_hold_does_nothing_and_single_tap_stops
  test_double_tap_mode_ignores_taps_outside_window
  test_latch_release_within_window_keeps_recording
  test_latch_release_after_window_stops
  test_latch_deadline_anchored_to_press
  test_latch_stop_press_held_long_still_stops
  test_latch_short_tap_and_double_tap_do_nothing
  test_latch_release_at_threshold_before_timer_latches
  test_latch_release_past_threshold_and_window_stops
  test_cancel_clears_latched_state
  test_cancel_stops_hold_and_clears_state
  test_cancel_clears_double_tap_state
  test_repeated_press_is_ignored
  test_empty_commands_are_noops
  test_invalid_config_falls_back_to_defaults
  test_help_and_bad_usage
  test_install_sway_adds_block_idempotently
  test_install_sway_replaces_outdated_block
  test_install_sway_allows_modified_print_bindings
  test_install_sway_refuses_conflict
  test_uninstall_removes_sway_block
)

passed=0
failed=0
for t in "${tests[@]}"; do
  if ( set -eu; "$t" ); then
    echo "ok $t"
    passed=$((passed + 1))
  else
    echo "not ok $t"
    failed=$((failed + 1))
  fi
done

echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]

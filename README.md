# dictation-key

Turn one key into a dictation trigger for any dictation tool: hold it to
talk or latch it on, or double-tap to start and single-tap to stop. It is a
small bash script driven by the key press and release events of your
compositor, so it never reads `/dev/input`, needs no extra group or
permission, and works with anything that exposes start/stop/cancel commands.

```mermaid
flowchart LR
    config["config.conf<br/>mode + commands"]
    keys["Compositor key bindings<br/>(Sway, niri, ...)"]

    keys -->|press / release / cancel| script["dictation-key"]
    config --> script
    script -->|start / stop / cancel| tool["Dictation tool<br/>Vicinae Dictate, ..."]
    script -->|read / write state + lock| runtime["$XDG_RUNTIME_DIR"]
```

It keeps the keyboard gesture logic in one place:

- **auto** (default): double-tap starts recording and a single short tap
  stops it; holding the key past `hold_ms` also starts recording, releasing
  within `latch_ms` of the start keeps it running (next press stops), releasing
  later stops it like push-to-talk.
- **push-to-talk**: only holding the key past `hold_ms` records; release
  stops. Short taps and double taps do nothing.
- **double-tap**: two short taps within `double_tap_ms` start recording, a
  single tap stops it; holding does nothing.
- **latch**: the same hold as auto, without double-tap or single-tap
  handling. Short taps and double taps do nothing.

A dictation started by double-tap is stopped by a single tap: holding the key
does not stop it. `cancel` aborts a recording or a transcription in progress.

```mermaid
sequenceDiagram
    actor User
    participant Comp as Compositor (Sway)
    participant Script as dictation-key
    participant Tool as Dictation tool (Vicinae Dictate)

    Note over User,Tool: Hold past hold_ms
    User->>Comp: hold key
    Comp->>Script: press
    Script->>Script: schedule held after hold_ms
    Script->>Script: held (timer): start recording
    Script->>Tool: start
    User->>Comp: release
    Comp->>Script: release
    alt released within latch_ms
        Script->>Script: latch until next press
    else released later
        Script->>Tool: stop
    end

    Note over User,Tool: Double-tap starts, single tap stops
    User->>Comp: short tap
    Comp->>Script: press
    Comp->>Script: release
    Script->>Script: remember last tap
    User->>Comp: short tap again
    Comp->>Script: press
    Comp->>Script: release
    Script->>Script: second tap within double_tap_ms
    Script->>Tool: start
    Note over User,Tool: Single tap stops it
    User->>Comp: short tap
    Comp->>Script: press / release
    Script->>Tool: stop
```

## Requirements

- [bash](https://www.gnu.org/software/bash/)
- [GNU coreutils](https://www.gnu.org/software/coreutils/) (`date +%s%3N` for
  millisecond timestamps)
- `flock` from [util-linux](https://github.com/util-linux/util-linux)
- a compositor that can bind both key press and key release, or a shortcut
  tool that fires on press and release

## Install

From a checkout:

```bash
./install.sh
```

Or directly from GitHub (needs `curl`):

```bash
curl -fsSL https://raw.githubusercontent.com/cbenz/dictation-key/main/install.sh | bash
```

It installs `dictation-key` to `~/.local/bin` and creates
`~/.config/dictation-key/config.conf` from `config.example.conf` if it does
not exist yet.

Add `--sway` to also add or update the key bindings in
`~/.config/sway/config` (see [Sway](https://swaywm.org/) below):

```bash
./install.sh --sway
curl -fsSL https://raw.githubusercontent.com/cbenz/dictation-key/main/install.sh | bash -s -- --sway
```

The block is delimited by `# >>> dictation-key >>>` and
`# <<< dictation-key <<<`, so running the installer again replaces it in
place. Installation refuses to touch the Sway config if a binding already
uses Print outside that block.

To uninstall, run `./install.sh --uninstall`, or with curl:

```bash
curl -fsSL https://raw.githubusercontent.com/cbenz/dictation-key/main/install.sh | bash -s -- --uninstall
```

The script and its Sway block are removed and the config is kept.

## Tests

Run the test suite, which exercises the hold, double-tap, cancel and mode
state machine with fake dictation commands:

```bash
./tests/test.sh
```

## Configuration

The config lives in `~/.config/dictation-key/config.conf`
(`$XDG_CONFIG_HOME/dictation-key/config.conf`). It is a shell file sourced
as-is, so it can contain comments and shell syntax; `config.example.conf`
shows every key:

```sh
mode=auto
double_tap_ms=300
hold_ms=150
latch_ms=1000

cmd_start="vicinae dictation start"
cmd_stop="vicinae dictation stop"
cmd_cancel="vicinae dictation cancel"
```

The `cmd_*` variables hold shell commands run on each event, so you can bind
any dictation tool. Leave one empty to make that event a no-op.

## Sway

[Sway](https://swaywm.org/) consumes a bound key, so the key no longer
reaches clients while it is bound. `./install.sh --sway` adds the three dictation bindings below as a
managed block in `~/.config/sway/config`. To add them by hand, use these
lines:

```
# Print Screen drives dictation through ~/.local/bin/dictation-key.
# --no-repeat is required: sway repeats held bindings by default, and a
# repeated press would reset the hold state before release.
bindsym --no-repeat Print exec ~/.local/bin/dictation-key press
bindsym --release Print exec ~/.local/bin/dictation-key release
bindsym Shift+Print exec ~/.local/bin/dictation-key cancel
bindsym $mod+Ctrl+Print exec vicinae vicinae://launch/dictation/history
```

With this setup:

- hold Print Screen past `hold_ms`: recording starts; releasing within
  `latch_ms` keeps it running until the next press, releasing later stops it
  and starts transcription;
- double-tap Print Screen: starts recording, and a single tap stops it;
- Shift+Print Screen: cancels, including a transcription still in progress.
  Releasing after the latch window starts transcribing at once, and a quick
  Shift+Print right after throws that transcription away;
- `$mod+Ctrl+Print` opens [Vicinae](https://vicinae.com/)'s dictation
  history (a plain Vicinae deeplink, not part of this script).

The same `press`/`release` pair maps to other compositors or desktop shortcut
settings as long as both events can be bound (for example
[niri](https://github.com/YaLTeR/niri)'s `press {}`/`release {}` bindings, or
a shortcut tool that fires on press and release).

## Vicinae example

[Vicinae](https://github.com/vicinaehq/vicinae)'s dictation is controlled
from the command line, which is what the example commands use:

```bash
vicinae dictation start
vicinae dictation stop
vicinae dictation cancel
```

Vicinae's built-in push-to-talk only works on
[Hyprland](https://hypr.land/) for now, so on Sway this script supplies the
gesture handling and calls the CLI above.

## Other dictation tools

Set `cmd_*` to any tool with start/stop commands, for example
[Voxtype](https://voxtype.io/):

```sh
cmd_start="voxtype record start"
cmd_stop="voxtype record stop"
cmd_cancel="voxtype record cancel"
```

Empty commands are skipped, so a tool without a cancel command still works:

```sh
cmd_start="my-dictation start"
cmd_stop="my-dictation stop"
cmd_cancel=""
```

## State and locking

State is kept in `$XDG_RUNTIME_DIR/dictation-key.state`, guarded by a lock on
`$XDG_RUNTIME_DIR/dictation-key.lock` so overlapping key events are handled
one at a time. When `XDG_RUNTIME_DIR` is unset, it falls back to
`/tmp/dictation-key-$UID`. Nothing persists across logout.

## License

MIT

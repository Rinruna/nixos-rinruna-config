# nixos-verbose Plymouth theme

A dedicated native Plymouth boot-splash renderer plugin (`plugin/nixos-verbose.c`)
plus a self-contained theme package implementing:

- black full-screen Plymouth background;
- two-tone NixOS snowflake watermark (boot) and logo (shutdown/reboot);
- full-screen real journal log stream with UTF-8 sanitising and width clipping;
- real-event determinate progress bar with an indeterminate sweep fallback;
- passphrase field/bullet dialog and centred message strip;
- retained-splash handoff to the Wayland greeter.

## Layout

- `plugin/nixos-verbose.c` — dedicated Plymouth splash plugin implementing the
  built-in `ply_boot_splash_plugin_interface_t` (`display_message`,
  `display_password`, `display_question`, `display_normal`, `hide_message`,
  `show_splash_screen`, `add/remove_pixel_display`, etc.).
- `plugin/config.h` — minimal runtime configuration macros for the plugin.
- `theme.plymouth` — theme descriptor (`ModuleName` points at the installed
  theme `.so`; `ImageDir` is filled at install time).
- `*.png` — static theme assets; regenerate with `generator/make_assets.py`
  (requires `PIL` and the NixOS icons source) only when visuals change.
- `scripts/feeder.sh` — initrd/stage-2 journal feeder; installed as
  `nixos-verbose-feeder`. It reads journalctl lines, sanitises them and sends
  private `@L`/`@T`/`@P` messages through `plymouth display-message`.
- `scripts/quit-plymouth.sh` — installed as `nixos-verbose-quit`; waits up to
  2 s for the feeder's final `@P1000` handoff marker (so the last log batch can
  be sent before `@P1000` on slow boots), then calls
  `plymouth quit --retain-splash` after a brief render delay.
- `default.nix` — Nix package derivation; builds the plugin with the native
  `stdenv` C compiler against the `plymouth` (dev), `libevdev`,
  `libxkbcommon` and Linux headers, installs the theme files and helper
  binaries, and fills in the theme image directory.

## Plugin protocol and drawing

The plugin keeps the feeder protocol so the systemd wiring in `boot.nix`
does not change:

- `@L<style><text>` — scrolled, styled full-screen log line;
- `@T<centiseconds>` — monotonic clock for journal-paced log replay;
- `@P<permille>` — real boot progress; the first value arms the switch from
  the sweep fallback to determinate fill, which is held for at least 1.5 s of
  visible sweep+logs (the final `@P1000` handoff switches immediately) so the
  loading-bar screen cannot be skipped on fast boots or delayed displays;
- any other text — centred full-width message strip;
- `hide-message` — hides the message strip;
- password callbacks hide logs/bar and show the logo, passphrase field and
  bullets; `display_normal` returns to the boot view and progress bar.

The plugin renders on a 50 Hz event-loop timeout. Log rows, watermark/logo,
message text and cursor are cached as pixel buffers; the progress fill is
resized from the existing `bar-fill.png` asset. The feeder sends a batch's
`@L` log rows before its `@P` update, so the sweep screen already has
scrolling journal lines when the first real milestone arrives.

## Loader path note

Plymouth's external plugin loader prefixes `ModuleName` with the runtime
plugin directory (`/run/plymouth/plugins/`) and appends `.so`; it has no
absolute-path syntax. That directory ultimately resolves to the read-only
plymouth store plugin directory. The installed `ModuleName` therefore backs
out through `..` path components and loads the installed theme plugin via
`/etc/plymouth/themes/nixos-verbose/nixos-verbose.so`, which exists in both
initrd and stage-2 roots.

## NixOS wiring

The theme package only installs the theme and helper binaries. The required
systemd services (`nixos-verbose-feeder` in initrd/stage2, the `plymouth-quit`
wrapper and the `greetd` `Type=exec` boot fix) are intentionally declared in
`boot.nix` because that is the NixOS configuration-owned service layer.

Real progress values are stage weights in permille (`@P0000`–`@P1000`),
derived from actual systemd journal milestones; they are not a literal
workload percentage.

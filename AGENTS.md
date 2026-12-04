# AGENTS.md

Context for AI agents (and future-hailey) working in this repo. This is a
personal dotfiles repo for **hailey**'s Linux desktop, hosted at
`github.com:haileyok/dotfiles`. Read this before making changes — several
things here look like they "should" be simplified but are deliberately not,
for reasons documented below.

## What this repo is

A Sway (Wayland) desktop environment for **openSUSE Tumbleweed**, managed
with a hybrid of Nix (user-space packages) and plain symlinks (dotfiles).
There is also light, unautomated support for a secondary **macOS** machine
(`.aerospace.toml`, `.zshrc-macos`) — see "Multi-machine notes" below.

Primary hardware: a **Framework Laptop 16** with an **AMD GPU** (Mesa/radeonsi),
a BOE `eDP-1` panel at 2560x1600@165Hz (no output scaling configured — cursor
sizes etc. are chosen for 1x), and a **Logitech MX Master 3S** mouse used
alongside the built-in touchpad.

## Architecture: three tiers, don't blur them

1. **Nix flake (`flake.nix`)** — user-space CLI tools, desktop utilities,
   apps, fonts, zsh plugins. Installed into a single profile entry:
   ```bash
   nix profile install .#default   # first time only — creates profile "dotfiles"
   nix profile upgrade dotfiles    # after any flake.nix edit
   ```
   **Do not re-run `nix profile install .#default` (or `.#desktopTools` etc.)
   after the first install.** The profile entry is already named `dotfiles`
   and tracks `packages.default` (= `allPackages`, the union of every group).
   Installing an attribute again creates a second, colliding package and
   nix will refuse with a "file already provided" error. Always use
   `nix profile upgrade dotfiles` to pick up `flake.nix` changes. (We hit
   this exact error while adding `bibata-cursors` — `upgrade` is the fix.)

2. **System package manager (zypper) — sway, waybar, swayidle, hyprlock,
   swaync are intentionally NOT in the nix flake.** Nix-built versions of
   these link against nix's Mesa, which lacks the `radeonsi_dri.so` AMD
   driver. Running the nix version crashes sway immediately after login
   ("Failed to create renderer" / login loop), and because
   `~/.nix-profile/bin` is early in `PATH`, a nix-installed sway would
   silently shadow the working system one. **Never add these packages to
   `flake.nix`.** They're installed via `sudo zypper install sway gtkgreet
   greetd waybar swayidle hyprlock swaync` and updated via `zypper`, outside
   this repo's control.

3. **`setup.sh`** — idempotent symlink + bootstrap script. Symlinks repo
   files into `~/.config/*` and `~/`, clones tpm (tmux) and the adi1090x rofi
   theme, patches `.desktop` files to launch GUI/Electron apps through
   `nixGL` (see below), cleans up a known-bad `environment.d` entry, and
   handles SELinux relabeling for the nix store. Safe to re-run.

Because configs are symlinked, editing `~/.config/sway/config` and
`~/dotfiles/sway/config` is editing **the same file** — there is no separate
"deployed" copy to sync.

## Directory map

```
sway/                 Sway compositor config (symlinked to ~/.config/sway)
  config              Main config: keybinds, colors, exec_always, includes config.d/*
  config.d/mouse       Physical mouse (type:pointer) + seat cursor theme
  config.d/touchpad    Touchpad (type:touchpad) — separate natural_scroll policy, see below
  config.d/keyboard    Keyboard input config
  config.d/monitors    Output/resolution config — currently only eDP-1
  config.d/keybinds    Additional keybindings
  config.d/assignments Workspace app assignments
waybar/                Status bar (style.css + config, JSON modules)
swaync/                Notification center (swaync = sway-notification-center)
swayidle/              Idle daemon config (locks via hyprlock)
hypr/                  hyprlock.conf — the screen locker ($lock in sway/config; also
                       swayidle). zypper-installed, never nix. Does not daemonize:
                       always launch as `pidof hyprlock || hyprlock`. Fingerprint
                       touch-to-unlock via fprintd.
greetd/                Display manager config (config.toml, environment) — installed to
                       /etc/greetd/config.toml manually, not symlinked by setup.sh
ghostty/               Terminal emulator config
zellij/, .tmux.conf    Terminal multiplexers
nvim/                  Neovim config (kickstart.nvim-based)
starship.toml          Shell prompt
bin/                   Scripts on $PATH via .zshrc (e.g. power-profiles.sh for
                       Framework battery charge thresholds; used by waybar).
                       nixgl-vulkan: `nixGL nixgl-vulkan <cmd>` points a nix
                       program's Vulkan loader at nixGL's Mesa RADV driver
                       (Chromium WebGPU; see constraints below).
gamemode/              gamemode.ini → ~/.config/gamemode.ini. Game mode on this
                       APU = PPD *balanced* (not performance): CPU and iGPU share
                       one power/thermal budget, and performance lets the cores
                       throttle the iGPU. Hooks via bin/gamemode-hook.sh.
                       Per game (Steam launch options): `gamemoderun %command%`.
                       MangoHud was tried and removed: it dropped Slay the Spire 2
                       to ~1 fps (Godot/Xwayland/Steam runtime), limiter or not.
selinux/               Custom SELinux module (.te) for nix store execution
flake.nix / flake.lock Nix package definitions (see tiers above)
setup.sh               Symlink/bootstrap script
bootstrap.sh           Coder workspace bootstrap — runs on every workspace start
                       instead of setup.sh (outranks it in Coder's lookup order);
                       installs the single-user nix + `.#minimal` profile
.zshrc                 Linux shell config (this machine)
.zshrc-macos           macOS shell config — NOT wired into setup.sh
.aerospace.toml         macOS tiling WM config (AeroSpace) — NOT wired into setup.sh
README.md              Human-facing install instructions (numbered steps)
```

## Constraints agents must respect

- **Never add sway/waybar/swayidle/hyprlock/swaync to `flake.nix`.** See tier
  2 above — this breaks AMD GPU rendering and causes a login loop.
- **Never `zypper remove swaylock`** (or other sway-pattern members) even though
  hyprlock is the locker. The chain `sway-branding-openSUSE` → `patterns-sway-sway`
  → `swaylock` means removal takes out `sway-run.sh` (gtkgreet's session
  launcher) and `sway` itself, leaving greetd unable to log in. swaylock stays
  installed but unused. Check `zypper info --requires` before removing anything.
- **GPU/Electron apps need the nixGL wrapper.** Chromium, Slack, Discord,
  Spotify, 1Password, Signal, and ghostty are all patched in `setup.sh` to
  launch via `nixGL <binary>` because nix builds link against nix's Mesa,
  not the system driver. If you add a new nix-installed GUI app, follow the
  same pattern (see the "Patch desktop files for nix compatibility" section
  of `setup.sh`) rather than assuming it'll just work.
- **Chromium WebGPU needs two things, and deliberately not the obvious flags.**
  (1) `nixGL bin/nixgl-vulkan chromium ...` in the patched `.desktop` file: nix
  Chromium can't load the system's `/usr/lib64/libvulkan_radeon.so` (system
  glibc/LLVM), so without it `navigator.gpu.requestAdapter()` is `null` ("Found no
  drivers" in the GPU log). `bin/nixgl-vulkan` derives the RADV ICD from the Mesa
  nixGL itself uses (via the `LIBGL_DRIVERS_PATH` nixGL exports), no store path
  hard-coded. It must be nixGL's Mesa: a RADV from the flake's newer nixpkgs Mesa
  (26.x tested) fails to load next to nixGL's Mesa 25.0.x libs. (2)
  `--enable-features=ForceEnableWebGpuInterop`: Chromium's "WebGPU on Vulkan via GL
  interop" path, which a driver bug-list entry switches off for this GPU. It gives
  Dawn a Vulkan device while Skia stays on GL. **Do not "simplify" this to
  `--enable-features=Vulkan`**: that moves all of Skia onto Vulkan
  (`Skia Backend: GaneshVulkan`), which Chromium documents as incompatible with
  `--ozone-platform=wayland` and which has GPU-process crash reports. **Do not add
  `--enable-unsafe-webgpu`** either: it lets a SwiftShader CPU adapter pass as
  "WebGPU working" when the real driver fails to load. The GPU log line
  `'--ozone-platform=wayland' is not compatible with Vulkan` is expected and
  harmless with this setup. Verify at `chrome://gpu` (`WebGPU interop: Hardware
  accelerated`, `Skia Backend: GaneshGL`) and with
  `(await navigator.gpu.requestAdapter()).info` (`vendor: "amd"`, and
  `isFallbackAdapter` false). Changes only take effect after fully quitting the
  running Chromium: a second launch just opens a window in the old process.
- **Locale:** nix's glibc ships without locale data. `LOCALE_ARCHIVE` must
  point at the nix-installed `glibcLocales` archive or nix binaries crash
  with locale warnings/errors. This is set in `.zshrc` (shell-launched
  processes) and documented in `README.md` step 5 for `/etc/environment`
  (sway/greetd-launched processes, which don't go through zsh).
- **Ghostty terminfo must live in `~/.terminfo`, not `/etc/terminfo`.** When
  SSH'ing into a machine from Ghostty, `TERM=xterm-ghostty` must resolve under
  *nix* ncurses (which does NOT search `/etc/terminfo` or other distro paths).
  If it doesn't, `zsh/terminfo` returns empty capabilities and zsh-autocomplete
  duplicates every typed character and breaks autosuggestions (ghostty#3335).
  The source is vendored at `terminfo/xterm-ghostty.terminfo`; `setup.sh` step
  1c compiles it into `~/.terminfo`, and `.zshrc` self-heals on first start if
  the entry is missing (so the minimal symlink-only setup path is covered).
  Keep all three in sync when Ghostty is upgraded in `flake.nix` — regenerate
  the vendored source from the new profile:
  `TERMINFO=$HOME/.nix-profile/share/terminfo infocmp -x xterm-ghostty > terminfo/xterm-ghostty.terminfo`
- **Do not use `~/.config/environment.d/` for session env vars.** It was
  tried and abandoned: the `%h` specifier didn't expand correctly in sway's
  launch context, breaking `LOCALE_ARCHIVE`. `setup.sh` actively deletes a
  stale `environment.d/nix.conf` left over from that attempt. The working
  pattern is: **`.zshrc` export (shell-launched apps) + `/etc/environment`
  (everything else, requires sudo + reboot, documented per-var in README)**.
  Follow this same dual pattern for any new session-wide env var (we used it
  for `XCURSOR_THEME`/`XCURSOR_SIZE` when fixing the cursor theme).
  **Exception:** vars set in `/etc/sway/env` (owned by `sway-branding-openSUSE`,
  sourced by `sway-run.sh` *after* `/etc/environment`) win over
  `/etc/environment` — e.g. `SDL_VIDEODRIVER=wayland`, `QT_QPA_PLATFORM`,
  `MOZ_ENABLE_WAYLAND`. Override those per-app with a `bin/` wrapper + patched
  `.desktop` file (see `bin/steam`), not globally.
- **SELinux is enforcing by default on openSUSE Tumbleweed.** The nix store
  gets labeled `default_t`, which lacks entrypoint permissions — this blocks
  nix-installed zsh as a login shell and blocks systemd from reading
  `nix-daemon.service`. `setup.sh` step 6 relabels the store (`bin_t`) and
  installs `selinux/nix-store-exec.te`. Don't remove this without
  understanding it breaks login.
- **Mouse vs. touchpad scroll direction are intentionally different.**
  `sway/config.d/touchpad` has `natural_scroll enabled` (correct/expected for
  a touchpad). `sway/config.d/mouse` has `natural_scroll disabled` (correct
  for a physical scroll wheel — the MX Master 3S). If "scroll feels
  backwards" comes up again, check which device is misconfigured; don't
  make them match each other.
- **Cursor theme is Bibata-Modern-Classic, set in four places that must
  stay in sync:** `seat seat0 xcursor_theme ...` in
  `sway/config.d/mouse` (compositor-rendered cursor — the one sway itself
  draws, authoritative for cursor-shape-v1 clients), `gsettings ...
  cursor-theme/cursor-size` in the `exec_always` block of `sway/config`
  (GTK apps that read GSettings directly), `gtk-3.0/settings.ini` and
  `gtk-4.0/settings.ini` (GTK apps that **don't** — sway runs no XSettings
  daemon, so GTK3/XWayland/Electron apps commonly ignore gsettings entirely
  and need the ini file), and `XCURSOR_THEME`/`XCURSOR_SIZE` in `.zshrc`
  (terminal-launched apps' own shell env). Changing the theme/size means
  editing all four, plus adding the theme package to `flake.nix` if it's not
  `bibata-cursors`.
  Note: `XCURSOR_THEME`/`XCURSOR_SIZE` in `.zshrc` only reach processes
  launched *through zsh* — sway itself (launched by greetd) never sources
  `.zshrc`, so `/proc/<sway_pid>/environ` won't have them. Confirmed via
  direct inspection. If an XWayland/Electron app still shows the wrong
  cursor after all four are set, it was likely launched before the fix (GTK
  apps read `settings.ini`/gsettings once at startup) — restart it, don't
  assume the config is wrong.
- **AMD GPU hardware cursor plane can silently fail to repaint.** This is a
  known wlroots/amdgpu issue (see swaywm/wlroots#2216, #3189, sway#8410):
  after a cursor theme change (or sometimes cursor moves), the GPU's
  hardware cursor plane doesn't update, even though every relevant setting
  (seat config, gsettings, GTK ini) is correct — confirmed live via `swaymsg`
  IPC re-apply and app restart still showing the stale cursor. The fix is
  `WLR_NO_HARDWARE_CURSORS=1`, which forces wlroots to composite the cursor
  in software each frame instead of using the GPU's cursor plane. Like
  `LOCALE_ARCHIVE`, this only works via `/etc/environment` (read by PAM
  before sway starts) plus a full logout/login — `swaymsg reload` cannot fix
  it, since it's not a config problem. Documented in README.md step 5. If a
  cursor/theme change "does nothing" even after reload + IPC re-apply +
  restarting the affected app, suspect this before re-checking config.
- **Hardware assumptions are baked into configs, not detected.** `monitors`
  hardcodes `eDP-1` at a specific resolution/refresh rate; `mouse`/`touchpad`
  assume this specific laptop + this specific external mouse. When editing
  for a different machine, check `config.d/monitors` and run
  `swaymsg -t get_outputs` / `swaymsg -t get_inputs` first rather than
  guessing device names.
- **AirPods app pair: `magicpods` (frontend) + `magicpodscore` (backend).**
  `magicpods` finds the `magicpodscore` backend on `PATH` (both in the same
  profile via the `apps` group — keep them together). MagicPodsCore's upstream
  "dependencies/" are FetchContent download stubs; the nix build pre-fetches
  them (see `flake.nix`) — when bumping the MagicPodsLinux rev, re-check
  `dependencies/*/CMakeLists.txt` for version changes and update the pinned
  sources + hashes. (librepods was evaluated and dropped 2026-10-10: the
  nixpkgs package is the abandoned Qt branch, feature-poor vs. MagicPods.)
- **Discord is patched locally (`discordPatched` in `flake.nix`).** Discord
  >= 1.0.171 resolves its native node modules only through
  `localModulesRoot`/`standaloneModules` in `resources/build_info.json`; the
  old fallback that registered `<userData>/<version>/modules` on
  `Module.globalPaths` is gone, so nixpkgs' `stageModules` symlink is never
  consulted. On a nixpkgs pin without the upstream `postInstall` fix the app
  dies before any window appears with `Cannot find module
  'discord_desktop_core'` — silently, because the launcher redirects stdout to
  `/dev/null` when it is not a TTY (diagnose with `script -qec discord /dev/null`).
  The override writes `localModulesRoot` into the *unwrapped* package's
  `build_info.json`, mirroring what nixpkgs does now. After a nixpkgs bump,
  try plain `discord` again and drop the override once it starts.

## Conventions

- `$mod` = `Mod4` (Super/Windows key). Resize submode on `$mod+r`; direct
  resize binds also exist on `$mod+Ctrl+arrows`.
- Color scheme is Tokyo Night-ish: `$color0 #1a1b26` (bg), `$color7 #a9b1d6`
  (fg/inactive), `$color12 #7aa2f7` (accent/focused border), `$highlight
  #b21858` (rofi/menu accent). Reuse these variables rather than introducing
  new hex literals when touching `sway/config`.
- GTK theme is forced dark (`Adwaita-dark` + `prefer-dark`) via `gsettings`
  in the `exec_always` block — this runs on every `sway reload`, not just
  login, so gsettings-based tweaks (like the cursor settings) take effect
  immediately on reload too.
- Chat/terminal apps get slight transparency: ghostty `0.925`, Slack/Discord
  `0.975`, via `for_window [...] opacity ...` rules in `sway/config`.
- Nvim config is kickstart.nvim-based (see `nvim/README.md` /
  `nvim/lua/kickstart/`) — prefer extending `nvim/lua/custom/plugins/init.lua`
  over restructuring the kickstart base.

## Workflow: testing changes

Most sway/waybar/swaync/swayidle/hyprlock changes apply live without logout:

```bash
swaymsg reload                 # sway/config + config.d/* changes
killall -SIGUSR2 waybar        # waybar config/style reload (also bound to $mod+Alt+r)
pgrep -x waybar || waybar       # restart waybar if it died ($mod+Ctrl+b)
```

For input/device changes, verify against the live device list rather than
assuming names/capabilities:

```bash
swaymsg -t get_inputs     # confirm libinput settings actually took (accel, natural_scroll, etc.)
swaymsg -t get_outputs    # confirm monitor names/resolutions before editing config.d/monitors
```

For flake.nix package changes: edit the group list, then
`nix profile upgrade dotfiles` (not `install`, see tier 1 above). New
packages that provide GUI binaries likely need a `setup.sh` desktop-file
patch for nixGL — check whether the app does GPU compositing (almost all
Electron/Chromium-based apps do).

## Multi-machine notes

- `setup.sh` is Linux/openSUSE-specific and assumes root access for steps 3,
  5, and 6. For a machine with only a user account, use
  `nix profile install .#minimal` + the manual symlink list in
  `README.md`'s "Minimal setup" section — no sway/Wayland/desktop configs.
- **Coder workspaces (`bootstrap.sh`) can substitute but not build.** The
  workspace pod re-creates `/etc` from the image on every start while `/nix`
  and `/root` are persistent volumes, so the `nixbld` group and its 32 build
  users disappear on every restart. `nix profile install`/`upgrade` still
  *worked* for months because it only substituted from cache.nixos.org; the
  first upgrade that needs a local build dies with `error: the group 'nixbld'
  specified in 'build-users-group' does not exist`. `bootstrap.sh` therefore
  calls `ensure_build_users` on every start (not just at install). The build
  users also close a second trap: this container sets
  `user.max_user_namespaces=0`, so nix auto-disables its sandbox and runs the
  builder with `HOME=/homeless-shelter`; a builder running as *root* can
  create that path (go's telemetry writer did), after which every later build
  fails with `home directory "/homeless-shelter" exists; please remove it to
  assure purity of builds without sandboxing`. Unprivileged build users can't
  write to `/`, so the poison cannot reappear — but `bootstrap.sh` still
  `rm -rf`s it to repair pods started before the fix.
- `.aerospace.toml` (macOS tiling WM) and `.zshrc-macos` exist in the repo
  but have **no bootstrap automation** — no macOS equivalent of `setup.sh`
  exists yet. Treat them as reference configs to manually symlink/adapt, not
  as something `setup.sh` maintains.
- **Git identity is repo-managed** via `git/config` symlinked to
  `~/.config/git/config` (the XDG path git reads natively, after
  `~/.gitconfig`). `[user] email = me@haileyok.com`, `name = hailey`, plus
  `init.defaultBranch = main` and `push.autoSetupRemote = true`. Machine-local
  overrides (e.g. work-specific identity) still go in `~/.gitconfig`, which
  takes precedence over the XDG file. Don't put secrets or machine-specific
  settings in `git/config`.

## When making changes here

- Prefer editing the smallest relevant `config.d/*` file over the monolithic
  `sway/config` when the change is device- or feature-scoped (mouse,
  touchpad, keyboard, monitors, keybinds, assignments already exist as
  separate includes).
- If a change requires a new env var reaching sway/greetd-launched
  processes, remember `environment.d` doesn't work here (see constraints) —
  use the `.zshrc` + `/etc/environment` dual pattern and document the
  `/etc/environment` step in `README.md` like the existing steps.
- If a change requires a new nix package, add it to the right group in
  `flake.nix` (`cliTools`, `desktopTools`, `apps`, `fonts`, `zshPlugins`, or
  `localeData`) — not directly to `allPackages` — and remember
  `nix profile upgrade dotfiles` afterward.
- After any sway config edit, actually run `swaymsg reload` (or ask the user
  to) and spot-check with `swaymsg -t get_inputs`/`get_outputs` rather than
  declaring the change done from reading the config alone.

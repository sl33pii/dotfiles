# dotfiles

A niri desktop (waybar, foot, rofi, dunst, swaylock, swaybg) in Gruvbox, with
an installer for Arch, Fedora, Debian 13+, Ubuntu 26.04+ and Mint 27+.

## Layout

| in the repo | installed to |
|---|---|
| `config/niri`, `waybar`, `dunst`, `foot`, `rofi`, `swaylock`, `tinge`, `lem` | `~/.config/` (symlinked) |
| `config/fontconfig/fonts.conf` | `~/.config/fontconfig/conf.d/50-dotfiles.conf` |
| `bin/` | `~/.local/bin/` |
| `share/rofi/themes/` | `~/.local/share/rofi/themes/` |
| `fonts/`, `wallpapers/` | copied, not symlinked |
| `install.sh` | does all of the above, plus packages and the apps |

niri's config is split: `config/niri/config.kdl` includes the files in
`config/niri/src/` (keybindings, rules, layout, input, ...).

## Checking changes

There is no test suite. Useful checks:

```sh
bash -n install.sh bin/*                     # syntax
niri validate -c config/niri/config.kdl      # niri config
./install.sh --no-packages --no-build --no-apps   # links and copies only; safe to repeat
```

The installer backs up anything it replaces to
`~/.local/state/dotfiles-backup/<timestamp>/`. On Fedora Atomic variants
(Silverblue, Kinoite, Aurora, Bazzite) packages are layered with rpm-ostree,
so always pass `--no-packages` there.

## Things to keep in mind

- `install.sh` must stay idempotent and must back up before replacing.
- Per-machine settings live in files the installer creates once and never
  touches again, and that are not in the repo: `niri/src/outputs.kdl`,
  `niri/src/local.kdl` (loaded last), `waybar/local.jsonc`, the `tinge.*`
  colour files, `~/.config/lock-unless-home/trusted`. Machine-specific values
  go there, not in tracked files.
- Wallpaper colours: tinge writes `tinge.kdl`/`.ini`/`.css`/`.rasi` (and
  `lem/tinge.sexp`, read by `config/lem/init.lisp`) loaded
  after the Gruvbox defaults, so tracked files are never rewritten by it.
- The author's apps (no-tengo-enie, tinge, screenshot-popup) live in their own
  repos and are fetched at commits pinned near the bottom of `install.sh`
  (`*_REV`). Bump the pin to pick up a change; never copy their code in here.
- The Lem extensions (bonk-ranger, ai-mode, lem-attach) also live in their own
  repos, but the installer does not fetch them: `config/lem/init.lisp` clones
  them into `~/.local/share/lem/extensions/` on first start
  (`*bonk-github-extensions*`). To add or rename one, change that list.
- Supporting a new distro means an `install_<distro>` function and a row in
  the README table, tested at least in a container.
- `bin/bar-watchdog` restarts waybar when it hangs after a monitor hotplug.
  The bar is signalled with `pkill -<signal> waybar`, which matches
  substrings: a long-running script with "waybar" in its name would get the
  signal and die. Don't name new helpers that way.
- A gitleaks workflow scans every push. Never commit tokens, SSH keys, Wi-Fi
  UUIDs or other personal data.

## Style

Shell is bash with `set -euo pipefail` in `install.sh`. Keybindings, scripts
and the per-machine files are documented in README.md; update it in the same
commit as the change.

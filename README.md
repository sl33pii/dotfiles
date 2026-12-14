# dotfiles

My Linux desktop: [niri](https://github.com/YaLTeR/niri) with a gruvbox theme.

![niri desktop with fastfetch, btop and the config tree in foot terminals](screenshot.png)

| | |
|---|---|
| Compositor | [niri](https://github.com/YaLTeR/niri) |
| Bar | [waybar](https://github.com/Alexays/Waybar) |
| Terminal | [foot](https://codeberg.org/dnkl/foot) |
| Launcher | [rofi](https://github.com/davatorium/rofi) |
| Notifications | [dunst](https://github.com/dunst-project/dunst) |
| Lock screen | [swaylock](https://github.com/swaywm/swaylock) + swayidle |
| Wallpaper | swaybg |
| Fonts | JetBrainsMono Nerd Font, Mulish |
| Colors | gruvbox dark, or [taken from the wallpaper](#wallpaper-colours) |

## Installation

```sh
git clone https://github.com/sl33pii/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

Log out and pick **Niri** as the session on the login screen. Your current desktop is
left installed, so you can switch back at any time.

The script installs the packages, symlinks the configs into place and installs
[my own small apps](#apps) from their repos. Anything it would replace is moved to
`~/.local/state/dotfiles-backup/<timestamp>/` first, and it is safe to run again.

Because the files are symlinks, keep the clone where it is. `git pull` updates the live
config, and anything you change in `~/.config` shows up in `git status`.

| Option | |
|---|---|
| `--copy` | Copy the files instead of symlinking (the clone can then be deleted). |
| `--no-packages` | Don't touch the package manager. |
| `--no-build` | Don't build `no-tengo-enie` and `tinge`. |
| `--no-apps` | Don't fetch anything from my other repos. |
| `--no-gsettings` | Don't switch GTK apps to dark mode. |

### Supported distros

| Distro | Notes |
|---|---|
| Arch | Runs a full `pacman -Syu` first. |
| Fedora | Not the atomic variants (Silverblue, Kinoite, Aurora, Bazzite): layer the packages with `rpm-ostree`, then use `--no-packages`. |
| Debian 13+ | niri and xwayland-satellite are built from source. On Debian 13, rofi runs through Xwayland. |
| Ubuntu 26.04+ | niri and xwayland-satellite are built from source. |
| Linux Mint 27+ | Same as Ubuntu. LMDE and Mint 22 or older are not supported. |

Building niri takes 10–20 minutes and about 3 GB of disk; it is installed to
`/usr/local`.

Tested in containers on Fedora 44, Ubuntu 26.04, Debian 13 and Debian testing (install,
build and config validation; a container has no screen). Arch has only been run on real
hardware. Mint 27 is not out yet, so that path was only run on Ubuntu 26.04 reporting
itself as Mint.

<details>
<summary>Other distros: what to install by hand</summary>

Install these, then run `./install.sh --no-packages`. niri must be 25.11 or newer.

niri, xwayland-satellite, waybar (0.11+), dunst, foot, rofi (2.0+, or rofi-wayland),
swaybg, swayidle, swaylock, cliphist, wl-clipboard, playerctl, brightnessctl,
wireplumber, jq, xdg-desktop-portal-gnome, xdg-desktop-portal-gtk, gnome-keyring, Noto
fonts, Papirus icons, python + PyGObject + GTK 4.

Optional: pavucontrol, nm-connection-editor, htop, tesseract (English data).

To build `no-tengo-enie`: cargo (Rust 1.85+), pkgconf, wayland, libxkbcommon, cairo, pango.
`tinge` only needs cargo.

</details>

## Structure

| In this repo | Goes to |
|---|---|
| `config/niri`, `waybar`, `dunst`, `foot`, `rofi`, `swaylock`, `tinge`, `lem` | `~/.config/` |
| `config/fontconfig/fonts.conf` | `~/.config/fontconfig/conf.d/50-dotfiles.conf` |
| `bin/` | `~/.local/bin/` |
| `share/rofi/themes/` | `~/.local/share/rofi/themes/` |
| `fonts/` | `~/.local/share/fonts/dotfiles/` (copied) |
| `wallpapers/` | `~/Pictures/Wallpapers/` (copied, existing files kept) |

Settings that differ per machine live in files the installer creates once and never
touches again. They are not in the repo:

| File | For |
|---|---|
| `~/.config/niri/src/outputs.kdl` | Monitors and scaling (`niri msg outputs` lists them). |
| `~/.config/niri/src/local.kdl` | Any other niri override, such as a keyboard layout. Loaded last. |
| `~/.config/waybar/local.jsonc` | The CPU temperature sensor. |
| `tinge.kdl`, `tinge.ini`, `tinge.css`, `tinge.rasi`, `lem/tinge.sexp` | [Wallpaper colours](#wallpaper-colours) for niri, foot, waybar, rofi and Lem. |
| `~/.config/lock-unless-home/trusted` | Wi-Fi networks where the idle timer should not lock (optional). |

## Keybindings

`Mod` is the Super key. `Mod+Shift+/` shows the full list.

| Keys | Action |
|---|---|
| `Mod+Return` / `Mod+T` | Terminal |
| `Mod+D` | App launcher |
| `Mod+Shift+D` | Quick menu: reload, lock, suspend, log out, reboot, power off |
| `Mod+Q` | Close window |
| `Mod+H/J/K/L` or arrows | Move focus (`+Ctrl` moves the window) |
| `Mod+U` / `Mod+I`, `Mod+1…9` | Switch workspace |
| `Mod+O` | Overview |
| `Mod+F` / `Mod+Shift+F` | Maximize column / fullscreen |
| `Mod+R` | Cycle column width (⅓, ½, ⅔) |
| `Mod+V` | Toggle floating |
| `Mod+Shift+S` | Screenshot a selection (`Mod+Ctrl+S` screen, `Mod+Ctrl+Shift+S` window) |
| `Mod+Shift+O` | OCR a selection to the clipboard |
| `Mod+Alt+V` | Clipboard history |
| `Mod+Space` / `Mod+B` / `Mod+Shift+B` | Dismiss notification / history / do-not-disturb |
| `Super+Alt+L` | Lock |
| `Mod+Shift+E` | Quit niri |

Caps Lock is remapped to Escape (`config/niri/src/input.kdl`).

## Scripts

| Script | |
|---|---|
| `mediacontrol` | Volume, mic and brightness keys with an on-screen bar. |
| `quickmenu` | The power and reload menu. |
| `shortcuts` | Notification history, do-not-disturb, bar toggle. |
| `lock-unless-home` | Locks the screen unless you are on a trusted Wi-Fi network. |
| `bar-watchdog` | Restarts waybar if it hangs after a monitor is unplugged. |

## Apps

These live in their own repos. The installer fetches each at a pinned commit (the hashes
are near the bottom of `install.sh`) and installs it; nothing is copied into this repo.

| App | | Installed as |
|---|---|---|
| [no-tengo-enie](https://github.com/sl33pii/no-tengo-enie) | Hold a letter to pick an accented one: `n` → `ñ`, `a` → `á`, `?` → `¿`. | Built with cargo, `~/.local/bin/no-tengo-enie` |
| [tinge](https://github.com/sl33pii/tinge) | Recolours the desktop from a wallpaper. See [Wallpaper colours](#wallpaper-colours). | Built with cargo, `~/.local/bin/tinge` |
| [screenshot-popup](https://github.com/sl33pii/screenshot-popup) | Screenshot and OCR keys, plus a thumbnail of each new screenshot that you can drag into another app. | `~/.local/bin/screenshot`, `~/.local/bin/screenshot-popup` |

## Lem

`config/lem/` is my [Lem](https://github.com/lem-project/lem) config: `init.lisp` and the
files it loads from next to itself (`bonk-markdown.lisp`, `bonk-md-render.py`,
`bonk-latex.lisp`, `bonk-file-icons.sexp`). It is linked into `~/.config/lem/` like the rest; the installer
does not build Lem. The comments are in Spanish.

`init.lisp` loads three extensions that live in their own repos. They are not fetched by
the installer: the first time Lem starts, `init.lisp` clones each one into
`~/.local/share/lem/extensions/` and loads it from there. `M-x bonk-update-extensions`
runs `git pull` in each.

| Extension | | Key |
|---|---|---|
| [bonk-ranger](https://github.com/sl33pii/bonk-ranger) | File preview columns for the directory buffer. | `SPC r` |
| [ai-mode](https://github.com/sl33pii/ai-mode) | A panel listing Claude Code sessions and chats with local models (formerly claude-mode). | `SPC a`, `SPC m`, `SPC M` |
| [lem-attach](https://github.com/sl33pii/lem-attach) | Paste and drop images into Lem's terminal. | |

Lem's colours follow the wallpaper too: `tinge apply` writes a palette to
`~/.config/lem/tinge.sexp`, and `init.lisp` makes a theme called `tinge` from it. It is the
default theme and a running Lem recolours itself within a couple of seconds. Picking another
theme with `SPC t t` sticks; pick `tinge` there to go back.

The font is JetBrainsMono Nerd Font Mono, found through fontconfig (`fc-match`), so it works
wherever the font is installed.

Lem has no LaTeX mode, so `bonk-latex.lisp` adds one for `.tex`, `.sty` and `.cls` files
(and plain highlighting for `.bib`): highlighting, indentation, and
[texlab](https://github.com/latex-lsp/texlab) as the language server when it is on the `PATH`.
It builds with `latexmk` and shows the PDF in zathura (okular if zathura has no PDF plugin),
with SyncTeX both ways: Ctrl+click in zathura jumps back to the line in Lem. A
`% !TEX root = main.tex` line points a chapter at its main file and `% !TEX program = xelatex`
picks the engine; otherwise latexmk's own config decides. It looks for TeX Live under
`~/.local/texlive/<year>/` when Lem is started without it on the `PATH`. It is optional: it
only loads when LaTeX is installed (`latexmk` on the `PATH` or a TeX Live in
`~/.local/texlive/`); set `*bonk-latex*` in `init.lisp` to `t` or `nil` to force it either way.

| Key (in a `.tex`) | |
|---|---|
| `C-c C-c c` | Build; on errors, a list that jumps to each one |
| `C-c C-c v` | Show the cursor's line in the PDF (builds first if there is no PDF yet) |
| `C-c C-c w` | Start or stop `latexmk -pvc`, which rebuilds on every save |
| `C-c C-c k` | Delete the auxiliary files (`latexmk -c`) |

The local models registered for ai-mode in `init.lisp` are the ones on my machine; change
`*bonk-ai-local-models*` there for yours.

## Wallpaper colours

The desktop starts out gruvbox. To set a wallpaper and take the colours from it:

```sh
tinge preview ~/Pictures/some-wallpaper.jpg   # look at the scheme first
tinge apply ~/Pictures/some-wallpaper.jpg     # wallpaper, bar, terminal, launcher, borders
```

[tinge](https://github.com/sl33pii/tinge) writes one small file per application
(`tinge.css`, `tinge.ini`, …) that is loaded after the gruvbox defaults, so the files in
this repo are never changed. The wallpaper is remembered and shown again at login. New
terminals pick the colours up; ones that are already open keep theirs.

What it colours and how is in `~/.config/tinge/`: `config.toml` lists the files, and
`templates/` holds one template per application. Add `--mode light` for a light scheme.

To go back to gruvbox, delete the `tinge.*` files and `~/.config/dunst/dunstrc.d/50-tinge.conf`,
run `./install.sh --no-packages --no-apps` to put the empty ones back, and log in again.

## Uninstall

Pick your old session on the login screen. To put back the files that were there before,
copy them from `~/.local/state/dotfiles-backup/<timestamp>/`.

## License

MIT, see [LICENSE](LICENSE). Mulish is under the SIL Open Font License; third-party
themes keep their authors' headers.

# rice

Gruvbox [niri](https://github.com/YaLTeR/niri) desktop: waybar, dunst, foot, rofi,
swaylock, snappy spring animations, and `accent-hold` (hold `n` to get `ñ`, like on a
phone or macOS).

Adapted from [dybdeskarphet/dotfiles](https://github.com/dybdeskarphet/dotfiles).

![niri desktop with fastfetch, btop and the config tree in foot terminals](screenshot.png)

## Install (Arch Linux)

```sh
git clone https://github.com/sl33pii/rice.git ~/rice
cd ~/rice
./install.sh
```

Then log out and choose **Niri** from the gear menu on the login screen. Your GNOME
session stays installed and untouched, so you can always switch back.

The installer:

- updates the system and installs the packages with `pacman -Syu` (asks for your sudo
  password),
- copies the configs to `~/.config`, the helper scripts to `~/.local/bin`, the Mulish
  font to `~/.local/share/fonts/rice` and the wallpapers to `~/Pictures/Wallpapers`,
- builds `accent-hold` with cargo,
- detects the CPU temperature sensor for the bar,
- switches GTK apps to dark mode (this also applies inside GNOME; skip with
  `--no-gsettings`).

Files it would overwrite are moved to `~/.local/state/rice-backup/<timestamp>/` first.
It is safe to run again after a `git pull`.

Other distros: install the programs below yourself, then run
`./install.sh --no-packages`. niri must be 25.11 or newer.

> niri, xwayland-satellite, waybar, dunst, foot, rofi (2.0+, or rofi-wayland), swaybg,
> swayidle, swaylock, cliphist, wl-clipboard, playerctl, brightnessctl, wireplumber, jq,
> xdg-desktop-portal-gnome, xdg-desktop-portal-gtk, gnome-keyring, JetBrainsMono Nerd
> Font, Noto fonts, Papirus icons, python + PyGObject + GTK 4; optionally pavucontrol,
> nm-connection-editor, htop, tesseract (English data); and cargo, pkgconf, wayland,
> libxkbcommon, cairo and pango to build accent-hold.

## Keys

`Mod` is the Super key. `Mod+Shift+/` shows the full list.

| Keys | Action |
|---|---|
| `Mod+Return` / `Mod+T` | Terminal (foot) |
| `Mod+D` | App launcher (rofi) |
| `Mod+Shift+D` | Quick menu: reload, lock, suspend, log out, reboot, power off |
| `Mod+Q` | Close window |
| `Mod+H/J/K/L` or arrows | Move focus (`+Ctrl` moves the window) |
| `Mod+U` / `Mod+I`, `Mod+1…9` | Switch workspace |
| `Mod+O` | Overview |
| `Mod+F` / `Mod+Shift+F` | Maximize column / fullscreen |
| `Mod+R` | Cycle column width (⅓, ½, ⅔) |
| `Mod+V` | Toggle floating |
| `Mod+Shift+S` | Screenshot a selection (also `Mod+Ctrl+S` screen, `Mod+Ctrl+Shift+S` window) |
| `Mod+Shift+O` | OCR a selection to the clipboard |
| `Mod+Alt+V` | Clipboard history |
| `Mod+Space` / `Mod+B` / `Mod+Shift+B` | Dismiss notification / history / do-not-disturb |
| `Super+Alt+L` | Lock |
| `Mod+Shift+E` | Quit niri |

Caps Lock is remapped to Escape (`~/.config/niri/src/input.kdl`).

## Things to adjust

- **Monitors and scaling**: `~/.config/niri/src/outputs.kdl` (the installer creates a
  commented stub and never overwrites it). `niri msg outputs` lists your outputs.
- **Keyboard layout**: niri uses the system layout. To set one explicitly, add
  `layout "es"` inside the `xkb { }` block in `~/.config/niri/src/input.kdl`.
- **Wallpaper**: replace `~/Pictures/Wallpapers/wallpaper.png` (desktop) and
  `wallpaper_full_blur.png` (lock screen).
- **Don't lock at home**: the idle timer locks after 5 minutes. To skip locking on a
  trusted Wi-Fi, put its NetworkManager UUID in `~/.config/lock-unless-home/trusted`
  (`nmcli -g connection.uuid con show "<name>"`).
- **Colors**: `~/.config/waybar/colors.css`, `~/.config/foot/colors.ini`,
  `~/.config/niri/src/layout.kdl`, `~/.config/dunst/dunstrc`.

## accent-hold

Hold a letter in any text field and a popup offers its accented variants: `n` → `ñ`,
`a e i o u` → `á é í ó ú …`, `?` → `¿`, `!` → `¡`. Pick with `1`–`9`, arrows + `Enter`, or
`Esc` for the plain letter. Details (in Spanish) in
[accent-hold/GUIA.md](accent-hold/GUIA.md).

## Uninstall

Pick GNOME at the login screen again. To restore the files that were there before, copy
them back from `~/.local/state/rice-backup/<timestamp>/`.

## License

MIT, see [LICENSE](LICENSE). Mulish is under the SIL Open Font License. The rofi themes
are based on [lr-tech/rofi-themes-collection](https://github.com/lr-tech/rofi-themes-collection)
and [adi1090x/rofi](https://github.com/adi1090x/rofi).

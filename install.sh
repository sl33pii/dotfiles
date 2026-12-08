#!/usr/bin/env bash
# Installs the niri + waybar gruvbox rice for the current user.
#
#   ./install.sh                install packages, build accent-hold, copy configs
#   ./install.sh --no-packages  skip the package manager (any distro; see README)
#   ./install.sh --no-build     skip building accent-hold (hold-a-key accents)
#   ./install.sh --no-gsettings don't switch GTK apps to dark / set the cursor
#
# Safe to re-run. Anything it would overwrite is first moved to
# ~/.local/state/rice-backup/<timestamp>/ (same relative paths as in $HOME).
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
DATA=${XDG_DATA_HOME:-$HOME/.local/share}
BIN=$HOME/.local/bin
BACKUP=${XDG_STATE_HOME:-$HOME/.local/state}/rice-backup/$(date +%Y%m%d-%H%M%S)

packages=1 build=1 gsettings=1
for arg in "$@"; do
  case $arg in
  --no-packages) packages=0 ;;
  --no-build) build=0 ;;
  --no-gsettings) gsettings=0 ;;
  -h | --help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

say() { printf '\033[1;33m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;31mwarning:\033[0m %s\n' "$*" >&2; }

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not root (it asks for sudo when needed)." >&2
  exit 1
fi

# --- packages ---------------------------------------------------------------

# Needed for the rice to work at all.
ARCH_REQUIRED=(
  niri xwayland-satellite waybar dunst foot rofi
  swaybg swayidle swaylock
  cliphist wl-clipboard playerctl brightnessctl wireplumber jq
  xdg-desktop-portal-gnome xdg-desktop-portal-gtk gnome-keyring
  ttf-jetbrains-mono-nerd noto-fonts papirus-icon-theme
  python python-gobject gtk4
)
# Nice to have; a failure here is only a warning.
ARCH_OPTIONAL=(
  pavucontrol network-manager-applet htop
  tesseract tesseract-data-eng
  breeze-cursors
)
# Only needed to build accent-hold.
ARCH_BUILD=(base-devel pkgconf wayland libxkbcommon cairo pango)

install_arch() {
  say "Installing packages with pacman (sudo)"
  local required=("${ARCH_REQUIRED[@]}")
  if ((build)); then
    required+=("${ARCH_BUILD[@]}")
    # Don't fight an existing rustup install.
    command -v cargo >/dev/null || required+=(rust)
  fi
  # Full upgrade first (-Syu): installing new packages onto an out-of-date
  # system is a partial upgrade, which Arch doesn't support and which fails
  # with errors like "libssl.so.3 exists in filesystem (owned by openssl)".
  sudo pacman -Syu --needed --noconfirm "${required[@]}"
  local pkg
  for pkg in "${ARCH_OPTIONAL[@]}"; do
    sudo pacman -S --needed --noconfirm "$pkg" || warn "optional package $pkg not installed"
  done
}

if ((packages)); then
  if command -v pacman >/dev/null; then
    install_arch
  else
    warn "no pacman found: only Arch-based distros get packages installed automatically."
    warn "Install the programs listed in README.md yourself, then re-run with --no-packages."
    exit 1
  fi
fi

# --- files ------------------------------------------------------------------

# put <source> <destination>: copy a file or directory, backing up what's there.
put() {
  local src=$1 dst=$2
  if [[ -e $dst || -L $dst ]]; then
    if diff -rq "$src" "$dst" >/dev/null 2>&1; then return 0; fi
    local saved=$BACKUP/${dst#"$HOME"/}
    mkdir -p "$(dirname "$saved")"
    mv "$dst" "$saved"
  fi
  mkdir -p "$(dirname "$dst")"
  cp -r "$src" "$dst"
}

say "Installing configs to $CONFIG"
# niri: file by file, so the per-machine outputs.kdl is left alone.
put "$REPO/config/niri/config.kdl" "$CONFIG/niri/config.kdl"
for f in "$REPO"/config/niri/src/*; do
  put "$f" "$CONFIG/niri/src/$(basename "$f")"
done
if [[ ! -e $CONFIG/niri/src/outputs.kdl ]]; then
  cat >"$CONFIG/niri/src/outputs.kdl" <<'EOF'
// Per-machine monitor setup (never overwritten by the rice installer).
// niri picks sensible defaults when this is empty. List outputs with
// `niri msg outputs`, then e.g.:
//
// output "eDP-1" {
//     scale 1.25
//     position x=0 y=0
// }
EOF
fi

for d in waybar dunst foot rofi swaylock; do
  for f in "$REPO/config/$d"/*; do
    put "$f" "$CONFIG/$d/$(basename "$f")"
  done
done
# As a conf.d snippet so an existing fonts.conf is left alone.
put "$REPO/config/fontconfig/fonts.conf" "$CONFIG/fontconfig/conf.d/50-rice.conf"

say "Installing scripts to $BIN"
for f in "$REPO"/bin/*; do
  put "$f" "$BIN/$(basename "$f")"
  chmod +x "$BIN/$(basename "$f")"
done
chmod +x "$CONFIG/niri/src/autostart.sh"

say "Installing rofi themes, fonts and wallpapers"
for d in "$REPO"/share/rofi/themes/*; do
  put "$d" "$DATA/rofi/themes/$(basename "$d")"
done
for f in "$REPO"/fonts/*.ttf; do
  put "$f" "$DATA/fonts/rice/$(basename "$f")"
done
for f in "$REPO"/wallpapers/*; do
  put "$f" "$HOME/Pictures/Wallpapers/$(basename "$f")"
done
mkdir -p "$HOME/Pictures/Screenshots"
command -v fc-cache >/dev/null && fc-cache -f >/dev/null

# --- per-machine tweaks -----------------------------------------------------

# CPU temperature sensor for waybar (AMD: k10temp/zenpower, Intel: coretemp).
# Uses the stable device path because hwmonN numbers change between boots.
waybar_cfg=$CONFIG/waybar/config.jsonc
for hw in /sys/class/hwmon/hwmon*; do
  [[ -r $hw/name && -r $hw/temp1_input ]] || continue
  case $(<"$hw/name") in
  k10temp | zenpower | coretemp)
    hwdir=$(dirname "$(readlink -f "$hw")")
    sed -i "/\"temperature#cpu\": {/a\\    \"hwmon-path-abs\": \"$hwdir\",\n    \"input-filename\": \"temp1_input\"," "$waybar_cfg"
    say "CPU temperature sensor: $(<"$hw/name")"
    break
    ;;
  esac
done

# Cursor theme: fall back to Adwaita when Breeze isn't installed.
cursor=breeze_cursors
if [[ ! -d /usr/share/icons/breeze_cursors && ! -d $DATA/icons/breeze_cursors ]]; then
  cursor=Adwaita
  sed -i 's/xcursor-theme "breeze_cursors"/xcursor-theme "Adwaita"/' "$CONFIG/niri/src/visual.kdl"
fi

if ((gsettings)) && command -v gsettings >/dev/null; then
  say "Setting GTK apps to dark mode, cursor theme $cursor"
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark || true
  gsettings set org.gnome.desktop.interface cursor-theme "$cursor" || true
fi

# --- accent-hold ------------------------------------------------------------

if ((build)); then
  if command -v cargo >/dev/null; then
    say "Building accent-hold (takes a minute the first time)"
    if cargo build --release --locked --manifest-path "$REPO/accent-hold/Cargo.toml"; then
      put "$REPO/accent-hold/target/release/accent-hold" "$BIN/accent-hold"
    else
      warn "accent-hold failed to build; everything else still works."
    fi
  else
    warn "cargo not found, skipping accent-hold (hold a letter for ñ, á, ¿ …)."
  fi
fi

# --- check ------------------------------------------------------------------

if command -v niri >/dev/null; then
  say "Validating the niri config"
  niri validate -c "$CONFIG/niri/config.kdl" ||
    warn "niri rejected the config. It needs niri 25.11 or newer: update your system and try again."
fi

[[ -d $BACKUP ]] && say "Previous files were moved to $BACKUP"
say "Done. Log out and pick \"Niri\" (gear icon on the GDM login screen)."
echo "    Mod+Return terminal · Mod+D launcher · Mod+Shift+D power menu · Mod+Shift+/ all keys"

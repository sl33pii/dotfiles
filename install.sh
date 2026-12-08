#!/usr/bin/env bash
# Installs the niri + waybar gruvbox rice for the current user.
# Supports Arch, Fedora, Ubuntu 26.04+, Linux Mint 27+ and Debian 13+.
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

# Fedora (not the atomic variants: Silverblue, Kinoite, Aurora, Bazzite …).
FEDORA_REQUIRED=(
  niri xwayland-satellite waybar dunst foot
  swaybg swayidle swaylock
  cliphist wl-clipboard playerctl brightnessctl wireplumber jq
  xdg-desktop-portal-gnome xdg-desktop-portal-gtk gnome-keyring
  google-noto-sans-fonts papirus-icon-theme fontconfig curl tar xz
  python3 python3-gobject gtk4
)
FEDORA_OPTIONAL=(
  pavucontrol nm-connection-editor htop
  tesseract tesseract-langpack-eng
  breeze-cursor-theme
)
FEDORA_BUILD=(gcc pkgconf-pkg-config wayland-devel libxkbcommon-devel cairo-devel cairo-gobject-devel pango-devel glib2-devel)

install_fedora() {
  if [[ -e /run/ostree-booted ]]; then
    warn "this is an atomic Fedora (rpm-ostree): dnf can't install packages here."
    warn "Layer the packages from README.md with rpm-ostree, reboot, then re-run with --no-packages."
    exit 1
  fi
  say "Installing packages with dnf (sudo)"
  local required=("${FEDORA_REQUIRED[@]}")
  # rofi 2.0 has Wayland support built in; older Fedoras ship it as rofi-wayland.
  if dnf -q repoquery rofi-wayland 2>/dev/null | grep -q .; then
    required+=(rofi-wayland)
  else
    required+=(rofi)
  fi
  if ((build)); then
    required+=("${FEDORA_BUILD[@]}")
    command -v cargo >/dev/null || required+=(cargo)
  fi
  sudo dnf install -y "${required[@]}"
  local pkg
  for pkg in "${FEDORA_OPTIONAL[@]}"; do
    sudo dnf install -y "$pkg" || warn "optional package $pkg not installed"
  done
}

# Ubuntu 26.04+, Linux Mint on that base (Mint 27+) and Debian 13+. niri and
# xwayland-satellite aren't packaged there, so they are built from source
# (about 10 minutes) and installed to /usr/local.
UBUNTU_REQUIRED=(
  waybar dunst foot rofi
  swaybg swayidle swaylock
  cliphist wl-clipboard playerctl brightnessctl wireplumber jq
  xdg-desktop-portal-gnome xdg-desktop-portal-gtk gnome-keyring
  fonts-noto-core papirus-icon-theme fontconfig curl xz-utils
  python3 python3-gi gir1.2-gtk-4.0 xwayland
)
UBUNTU_OPTIONAL=(
  pavucontrol htop
  tesseract-ocr tesseract-ocr-eng
  breeze-cursor-theme
)
# Build dependencies for niri, xwayland-satellite and accent-hold.
UBUNTU_BUILD=(
  git build-essential pkg-config clang
  libudev-dev libgbm-dev libxkbcommon-dev libegl1-mesa-dev libwayland-dev
  libinput-dev libdbus-1-dev libsystemd-dev libseat-dev libpipewire-0.3-dev
  libpango1.0-dev libcairo2-dev libglib2.0-dev libdisplay-info-dev
  libxcb1-dev libxcb-cursor-dev
)
NIRI_TAG=v26.04
XWAYLAND_SATELLITE_TAG=v0.8.3

# fetch_source <url> <tag> <dir>: shallow clone of one tag (reused on re-runs).
fetch_source() {
  local url=$1 tag=$2 dir=$3
  if [[ ! -d $dir/.git ]]; then
    rm -rf "$dir"
    git clone --depth 1 --branch "$tag" "$url" "$dir"
  fi
}

build_niri() {
  local src=$BUILD_CACHE/niri-$NIRI_TAG
  say "Building niri $NIRI_TAG from source (this is the slow part)"
  fetch_source https://github.com/YaLTeR/niri.git "$NIRI_TAG" "$src"
  cargo build --release --locked --manifest-path "$src/Cargo.toml"
  say "Installing niri to /usr/local (sudo)"
  sudo install -Dm755 "$src/target/release/niri" /usr/local/bin/niri
  sudo install -Dm755 "$src/resources/niri-session" /usr/local/bin/niri-session
  # /usr/share, not /usr/local/share: LightDM (Linux Mint) only looks there.
  sudo install -Dm644 "$src/resources/niri.desktop" /usr/share/wayland-sessions/niri.desktop
  sudo install -Dm644 "$src/resources/niri-portals.conf" /usr/local/share/xdg-desktop-portal/niri-portals.conf
  sudo install -Dm644 "$src/resources/niri-shutdown.target" /etc/systemd/user/niri-shutdown.target
  # The unit hardcodes /usr/bin/niri.
  sed 's|/usr/bin/niri|/usr/local/bin/niri|' "$src/resources/niri.service" |
    sudo install -Dm644 /dev/stdin /etc/systemd/user/niri.service
}

build_xwayland_satellite() {
  local src=$BUILD_CACHE/xwayland-satellite-$XWAYLAND_SATELLITE_TAG
  say "Building xwayland-satellite $XWAYLAND_SATELLITE_TAG from source"
  fetch_source https://github.com/Supreeeme/xwayland-satellite.git "$XWAYLAND_SATELLITE_TAG" "$src"
  cargo build --release --locked --manifest-path "$src/Cargo.toml"
  sudo install -Dm755 "$src/target/release/xwayland-satellite" /usr/local/bin/xwayland-satellite
}

install_ubuntu() {
  if [[ ${ID:-} == linuxmint ]]; then
    # Mint's own version numbers don't track Ubuntu's, so go by the Ubuntu base.
    case ${UBUNTU_CODENAME:-} in
    "")
      warn "LMDE (Debian-based Mint) is not supported by this installer."
      warn "Install the programs listed in README.md yourself, then re-run with --no-packages."
      exit 1
      ;;
    focal | jammy | noble)
      warn "Linux Mint ${VERSION_ID:-?} is based on Ubuntu $UBUNTU_CODENAME, whose waybar and rofi predate niri/Wayland support."
      warn "Linux Mint 27 or newer (Ubuntu 26.04 base) is needed."
      exit 1
      ;;
    esac
  elif [[ ${ID:-} == debian ]]; then
    # Debian 13 (trixie) and newer; testing/sid have no VERSION_ID.
    if [[ -n ${VERSION_ID:-} ]] && ((VERSION_ID < 13)); then
      warn "Debian $VERSION_ID is too old: its Rust cannot build niri. Debian 13 or newer is needed."
      exit 1
    fi
  elif ! dpkg --compare-versions "${VERSION_ID:-0}" ge 26.04; then
    warn "Ubuntu ${VERSION_ID:-?} is too old: waybar and rofi there predate niri/Wayland support."
    warn "Ubuntu 26.04 or newer is needed."
    exit 1
  fi
  say "Installing packages with apt (sudo)"
  local required=("${UBUNTU_REQUIRED[@]}" "${UBUNTU_BUILD[@]}")
  command -v cargo >/dev/null || required+=(cargo)
  sudo apt-get update
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${required[@]}"
  local pkg
  for pkg in "${UBUNTU_OPTIONAL[@]}"; do
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg" ||
      warn "optional package $pkg not installed"
  done
  # nm-connection-editor: the package was renamed in newer releases.
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y network-manager-applet 2>/dev/null ||
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y network-manager-gnome ||
    warn "optional package network-manager-applet not installed"
  BUILD_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/rice-build
  mkdir -p "$BUILD_CACHE"
  command -v niri >/dev/null || build_niri
  command -v xwayland-satellite >/dev/null || build_xwayland_satellite
}

if ((packages)); then
  distro=unknown
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    case " ${ID:-} ${ID_LIKE:-} " in
    *" arch "*) distro=arch ;;
    *" fedora "*) distro=fedora ;;
    *" ubuntu "*) [[ ${ID:-} == ubuntu || ${ID:-} == linuxmint ]] && distro=ubuntu ;;
    *" debian "*) [[ ${ID:-} == debian ]] && distro=ubuntu ;;
    *" linuxmint "*) distro=ubuntu ;; # LMDE: rejected with a message in install_ubuntu
    esac
  fi
  case $distro in
  arch) install_arch ;;
  fedora) install_fedora ;;
  ubuntu) install_ubuntu ;;
  *)
    warn "packages are installed automatically only on Arch, Fedora, Debian 13+, Ubuntu 26.04+ and Linux Mint 27+."
    warn "Install the programs listed in README.md yourself, then re-run with --no-packages."
    exit 1
    ;;
  esac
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

# JetBrainsMono Nerd Font (bar icons, terminal). Arch has a package; elsewhere
# it is downloaded from the Nerd Fonts release.
NERD_FONT_URL=https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/JetBrainsMono.tar.xz
if command -v fc-list >/dev/null && ! fc-list | grep -q "JetBrainsMono Nerd Font"; then
  say "Downloading JetBrainsMono Nerd Font"
  tmp=$(mktemp -d)
  if curl -fL --retry 3 -o "$tmp/font.tar.xz" "$NERD_FONT_URL"; then
    mkdir -p "$DATA/fonts/rice/JetBrainsMonoNerd"
    tar -xJf "$tmp/font.tar.xz" -C "$DATA/fonts/rice/JetBrainsMonoNerd" --wildcards '*.ttf'
    fc-cache -f >/dev/null
  else
    warn "could not download the Nerd Font; icons in the bar will show as boxes."
  fi
  rm -rf "$tmp"
fi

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

# Older foot (Ubuntu 26.04, Debian 13) calls the color section [colors] and
# lacks a few newer options: rename the section, then drop each line it rejects.
if command -v foot >/dev/null && ! foot --check-config >/dev/null 2>&1; then
  sed -i 's/^\[colors-dark\]$/[colors]/' "$CONFIG/foot/colors.ini"
  for _ in 1 2 3 4 5 6 7 8; do
    foot_err=$(foot --check-config 2>&1) && break
    # " err: config.c:1486: /path/colors.ini:25: [colors].alpha-mode: …"
    bad=$(sed -n 's/.*err: [^ ]* \([^:]*\):\([0-9]*\): .*/\1 \2/p' <<<"$foot_err" | tail -1)
    bad_file=${bad% *} bad_line=${bad##* }
    [[ $bad_file == "$CONFIG"/foot/* && $bad_line =~ ^[0-9]+$ ]] || break
    sed -i "${bad_line}d" "$bad_file"
  done
  foot --check-config >/dev/null 2>&1 ||
    warn "foot rejects ~/.config/foot/foot.ini; run 'foot --check-config' to see why."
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
    warn "niri rejected the config. It needs niri 25.11 or newer."
fi

[[ -d $BACKUP ]] && say "Previous files were moved to $BACKUP"
say "Done. Log out and pick \"Niri\" as the session on the login screen (gear icon on GDM)."
echo "    Mod+Return terminal · Mod+D launcher · Mod+Shift+D power menu · Mod+Shift+/ all keys"

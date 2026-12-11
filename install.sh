#!/usr/bin/env bash
# Installs these dotfiles (niri, waybar, dunst, foot, rofi, swaylock) for the
# current user. Supports Arch, Fedora, Debian 13+, Ubuntu 26.04+, Linux Mint 27+.
#
#   ./install.sh                install packages, link configs, install my apps
#   ./install.sh --copy         copy the files instead of symlinking them
#   ./install.sh --no-packages  skip the package manager (any distro; see README)
#   ./install.sh --no-build     skip building no-tengo-enie and tinge (see README)
#   ./install.sh --no-apps      skip everything fetched from my other repos
#   ./install.sh --no-gsettings don't switch GTK apps to dark / set the cursor
#
# By default configs and scripts are symlinked into this checkout, so keep it
# where it is: `git pull` updates the live config, and edits to the live config
# show up in `git status`. Per-machine settings go in files that are not tracked.
#
# Safe to re-run. Anything it would replace is first moved to
# ~/.local/state/dotfiles-backup/<timestamp>/ (same relative paths as in $HOME).
set -euo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
DATA=${XDG_DATA_HOME:-$HOME/.local/share}
BIN=$HOME/.local/bin
FONTS=$DATA/fonts/dotfiles
# Directory name used before the repo was renamed: keep using it if it exists.
[[ -d $DATA/fonts/rice ]] && FONTS=$DATA/fonts/rice
# Downloaded and built sources (niri on Debian/Ubuntu, my apps everywhere).
BUILD_CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-build
BACKUP=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-backup/$(date +%Y%m%d-%H%M%S)

packages=1 build=1 gsettings=1 link=1 apps=1
for arg in "$@"; do
  case $arg in
  --copy) link=0 ;;
  --no-packages) packages=0 ;;
  --no-build) build=0 ;;
  --no-apps) apps=0 ;;
  --no-gsettings) gsettings=0 ;;
  -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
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

# Needed for the desktop to work at all.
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
# Only needed to build no-tengo-enie.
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
# Build dependencies for niri, xwayland-satellite and no-tengo-enie.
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

# backup <path>: move an existing file out of the way, keeping its relative path.
backup() {
  local dst=$1 saved=$BACKUP/${1#"$HOME"/}
  mkdir -p "$(dirname "$saved")"
  mv "$dst" "$saved"
}

# copy <source> <destination>: copy a file or directory, backing up what's there.
copy() {
  local src=$1 dst=$2
  if [[ -e $dst || -L $dst ]]; then
    if [[ ! -L $dst ]] && diff -rq "$src" "$dst" >/dev/null 2>&1; then return 0; fi
    backup "$dst"
  fi
  mkdir -p "$(dirname "$dst")"
  cp -r "$src" "$dst"
}

# put <source> <destination>: symlink (or copy with --copy) a tracked file.
put() {
  local src=$1 dst=$2
  if ((!link)); then
    copy "$src" "$dst"
    return
  fi
  [[ -L $dst && $(readlink "$dst") == "$src" ]] && return 0
  if [[ -e $dst || -L $dst ]]; then backup "$dst"; fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
}

if ((link)); then
  say "Linking configs into $CONFIG (from $REPO)"
else
  say "Copying configs to $CONFIG"
fi
# File by file, so untracked per-machine files next to them are left alone.
put "$REPO/config/niri/config.kdl" "$CONFIG/niri/config.kdl"
for f in "$REPO"/config/niri/src/*; do
  put "$f" "$CONFIG/niri/src/$(basename "$f")"
done
for d in waybar dunst foot rofi swaylock; do
  for f in "$REPO/config/$d"/*; do
    put "$f" "$CONFIG/$d/$(basename "$f")"
  done
done
put "$REPO/config/tinge/config.toml" "$CONFIG/tinge/config.toml"
for f in "$REPO"/config/tinge/templates/*; do
  put "$f" "$CONFIG/tinge/templates/$(basename "$f")"
done
# As a conf.d snippet so an existing fonts.conf is left alone.
put "$REPO/config/fontconfig/fonts.conf" "$CONFIG/fontconfig/conf.d/50-dotfiles.conf"
# Name used before the repo was renamed; two copies would be harmless but untidy.
rm -f "$CONFIG/fontconfig/conf.d/50-rice.conf"

say "Installing scripts to $BIN"
for f in "$REPO"/bin/*; do
  put "$f" "$BIN/$(basename "$f")"
done

say "Installing rofi themes, fonts and wallpapers"
for d in "$REPO"/share/rofi/themes/*; do
  put "$d" "$DATA/rofi/themes/$(basename "$d")"
done
# Fonts and wallpapers are always copied: they are meant to be replaced, and
# writing through a symlink would overwrite the file in the checkout.
for f in "$REPO"/fonts/*.ttf; do
  copy "$f" "$FONTS/$(basename "$f")"
done
for f in "$REPO"/wallpapers/*; do
  [[ -e $HOME/Pictures/Wallpapers/$(basename "$f") ]] ||
    copy "$f" "$HOME/Pictures/Wallpapers/$(basename "$f")"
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
    mkdir -p "$FONTS/JetBrainsMonoNerd"
    tar -xJf "$tmp/font.tar.xz" -C "$FONTS/JetBrainsMonoNerd" --wildcards '*.ttf'
    fc-cache -f >/dev/null
  else
    warn "could not download the Nerd Font; icons in the bar will show as boxes."
  fi
  rm -rf "$tmp"
fi

# --- per-machine files ------------------------------------------------------
# Written once, never overwritten, never tracked: edit them freely.

# Monitors.
if [[ ! -e $CONFIG/niri/src/outputs.kdl ]]; then
  cat >"$CONFIG/niri/src/outputs.kdl" <<'EOF'
// Per-machine monitor setup (not tracked, never overwritten by install.sh).
// niri picks sensible defaults when this is empty. List outputs with
// `niri msg outputs`, then e.g.:
//
// output "eDP-1" {
//     scale 1.25
//     position x=0 y=0
// }
EOF
fi

# Anything else that should differ on this machine. Included last, so it wins.
cursor=breeze_cursors
if [[ ! -d /usr/share/icons/breeze_cursors && ! -d $DATA/icons/breeze_cursors ]]; then
  cursor=Adwaita
fi
if [[ ! -e $CONFIG/niri/src/local.kdl ]]; then
  cat >"$CONFIG/niri/src/local.kdl" <<'EOF'
// Per-machine niri overrides (not tracked, never overwritten by install.sh).
// This file is included last, so what you set here wins. For example:
//
// input {
//     keyboard {
//         xkb { layout "es"; }
//     }
// }
EOF
  if [[ $cursor != breeze_cursors ]]; then
    # Breeze cursors aren't installed here.
    printf '\ncursor {\n    xcursor-theme "%s"\n}\n' "$cursor" >>"$CONFIG/niri/src/local.kdl"
  fi
fi

# Wallpaper colours: `tinge apply <image>` writes these files, and the configs
# load them after the gruvbox defaults. They have to exist even before tinge is
# ever run, so each starts out holding just a comment.
tinge_stub() { # tinge_stub <file> <comment>
  [[ -e $1 ]] && return 0
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" >"$1"
}
tinge_note='Written by `tinge apply <image>` (not tracked). Empty: gruvbox colours.'
tinge_stub "$CONFIG/niri/src/tinge.kdl" "// $tinge_note"
tinge_stub "$CONFIG/foot/tinge.ini" "# $tinge_note"
tinge_stub "$CONFIG/waybar/tinge.css" "/* $tinge_note */"
tinge_stub "$CONFIG/rofi/tinge.rasi" "/* $tinge_note */"

# CPU temperature module for waybar. The sensor path differs per machine
# (AMD: k10temp/zenpower, Intel: coretemp); the stable device path is used
# because hwmonN numbers change between boots.
if [[ ! -e $CONFIG/waybar/local.jsonc ]]; then
  sensor=
  for hw in /sys/class/hwmon/hwmon*; do
    [[ -r $hw/name && -r $hw/temp1_input ]] || continue
    case $(<"$hw/name") in
    k10temp | zenpower | coretemp)
      hwdir=$(dirname "$(readlink -f "$hw")")
      sensor="    \"hwmon-path-abs\": \"$hwdir\",
    \"input-filename\": \"temp1_input\",
"
      say "CPU temperature sensor: $(<"$hw/name")"
      break
      ;;
    esac
  done
  cat >"$CONFIG/waybar/local.jsonc" <<EOF
// Per-machine waybar settings (not tracked, never overwritten by install.sh).
// Without a sensor path waybar reads thermal zone 0; to pick another sensor add
//   "hwmon-path": "/sys/class/hwmon/hwmonN/temp1_input",
{
  "temperature#cpu": {
$sensor    "critical-threshold": 90,
    "interval": 2,
    "format-critical": " {temperatureC}°C",
    "format": " <span foreground=\\"#e8e1dd\\">{temperatureC}°C</span>"
  }
}
EOF
fi

# Older foot (Ubuntu 26.04, Debian 13) calls the color section [colors] and
# lacks a few newer options. Those machines get patched copies of the two foot
# files instead of symlinks: rename the section, then drop each rejected line.
if command -v foot >/dev/null && ! foot --check-config >/dev/null 2>&1; then
  for f in foot.ini colors.ini; do
    if [[ -L $CONFIG/foot/$f ]]; then
      rm "$CONFIG/foot/$f"
      cp "$REPO/config/foot/$f" "$CONFIG/foot/$f"
    fi
  done
  sed -i 's/^\[colors-dark\]$/[colors]/' "$CONFIG/foot/colors.ini"
  # tinge writes the same section, so its template gets the old name too.
  tinge_foot=$CONFIG/tinge/templates/foot.ini
  if [[ -L $tinge_foot ]]; then
    rm "$tinge_foot"
    cp "$REPO/config/tinge/templates/foot.ini" "$tinge_foot"
  fi
  sed -i 's/^\[colors-dark\]$/[colors]/' "$tinge_foot"
  for _ in 1 2 3 4 5 6 7 8; do
    foot_err=$(foot --check-config 2>&1) && break
    # " err: config.c:1486: /path/colors.ini:25: [colors].alpha-mode: …"
    bad=$(sed -n 's/.*err: [^ ]* \([^:]*\):\([0-9]*\): .*/\1 \2/p' <<<"$foot_err" | tail -1)
    bad_file=${bad% *} bad_line=${bad##* }
    [[ $bad_file == "$CONFIG"/foot/* && $bad_line =~ ^[0-9]+$ ]] || break
    sed -i "${bad_line}d" "$bad_file"
  done
  if foot --check-config >/dev/null 2>&1; then
    say "foot here is an older version: installed adapted copies of its config"
  else
    warn "foot rejects ~/.config/foot/foot.ini; run 'foot --check-config' to see why."
  fi
fi

if ((gsettings)) && command -v gsettings >/dev/null; then
  say "Setting GTK apps to dark mode, cursor theme $cursor"
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark || true
  gsettings set org.gnome.desktop.interface cursor-theme "$cursor" || true
fi

# --- apps -------------------------------------------------------------------
# My own small programs live in their own repos. They are fetched at a pinned
# commit (bump the hashes to update) and installed from there.

NO_TENGO_ENIE_REV=7a91d932d2ee6ff43161ecc9944dd3a44336a65c
SCREENSHOT_POPUP_REV=cb3f3b9f8e5610d237ceb10f4d8e337d5e1b1bd3
BONK_RANGER_REV=40aedd24b2c4bd25b11d01345394c8bacf7231ae
AI_MODE_REV=57cd98847ea2ec5cacfe940401f6ae034e5b54d1
TINGE_REV=d0d7762802cc857dde0fa6ab3c7f27176e690059

# fetch_app <repo> <commit>: download and unpack one commit (reused on
# re-runs); sets $app_dir. Returns non-zero if the download fails.
fetch_app() {
  local repo=$1 rev=$2
  app_dir=$BUILD_CACHE/$repo-$rev
  [[ -d $app_dir ]] && return 0
  local tmp
  tmp=$(mktemp -d)
  if curl -fsSL --retry 3 "https://github.com/sl33pii/$repo/archive/$rev.tar.gz" |
    tar -xz -C "$tmp"; then
    mv "$tmp/$repo-$rev" "$app_dir"
    rm -rf "$tmp"
  else
    rm -rf "$tmp"
    warn "could not download $repo from GitHub"
    return 1
  fi
}

if ((apps)); then
  mkdir -p "$BUILD_CACHE"

  # screenshot + screenshot-popup: screenshot keys and a draggable thumbnail.
  if fetch_app screenshot-popup "$SCREENSHOT_POPUP_REV"; then
    say "Installing screenshot and screenshot-popup"
    for f in screenshot screenshot-popup; do
      copy "$app_dir/$f" "$BIN/$f"
      chmod 755 "$BIN/$f"
    done
  fi

  # no-tengo-enie: hold a letter for ñ, á, ¿ … (used to be called accent-hold).
  if ((!build)); then
    :
  elif ! command -v cargo >/dev/null; then
    warn "cargo not found, skipping no-tengo-enie (hold a letter for ñ, á, ¿ …) and tinge."
  elif fetch_app no-tengo-enie "$NO_TENGO_ENIE_REV"; then
    say "Building no-tengo-enie (takes a minute the first time)"
    if cargo build --release --locked --manifest-path "$app_dir/Cargo.toml"; then
      copy "$app_dir/target/release/no-tengo-enie" "$BIN/no-tengo-enie"
      rm -f "$BIN/accent-hold"
    else
      warn "no-tengo-enie failed to build; everything else still works."
    fi
  fi

  # tinge: recolour the desktop from a wallpaper (`tinge apply <image>`).
  if ((build)) && command -v cargo >/dev/null && fetch_app tinge "$TINGE_REV"; then
    say "Building tinge (takes a minute the first time)"
    if cargo build --release --locked --manifest-path "$app_dir/Cargo.toml"; then
      copy "$app_dir/target/release/tinge" "$BIN/tinge"
    else
      warn "tinge failed to build; the gruvbox colours still work."
    fi
  fi

  # bonk-ranger and ai-mode are extensions for the Lem editor, so they are
  # only installed where Lem is. Files that are already there are kept as they are.
  if command -v lem >/dev/null || [[ -d $CONFIG/lem ]]; then
    lem_loads=()
    if fetch_app bonk-ranger "$BONK_RANGER_REV"; then
      if [[ -e $CONFIG/lem/bonk-preview.lisp ]]; then
        cmp -s "$app_dir/bonk-preview.lisp" "$CONFIG/lem/bonk-preview.lisp" ||
          say "Lem: keeping your existing bonk-preview.lisp (it differs from the pinned bonk-ranger)"
      else
        say "Installing bonk-ranger for Lem"
        install -Dm644 "$app_dir/bonk-preview.lisp" "$CONFIG/lem/bonk-preview.lisp"
      fi
      lem_loads+=("bonk-preview.lisp:C-c r:bonk-ranger")
    fi
    # ai-mode (formerly claude-mode) is bonk-ai.lisp plus ai-mode.asd and src/,
    # so it gets a folder of its own.
    if fetch_app ai-mode "$AI_MODE_REV"; then
      ai_files=(bonk-ai.lisp ai-mode.asd src README.md LICENSE)
      if [[ -e $CONFIG/lem/ai-mode ]]; then
        for f in "${ai_files[@]}"; do
          if ! diff -rq "$app_dir/$f" "$CONFIG/lem/ai-mode/$f" >/dev/null 2>&1; then
            say "Lem: keeping your existing ai-mode folder (it differs from the pinned ai-mode)"
            break
          fi
        done
      else
        say "Installing ai-mode for Lem"
        mkdir -p "$CONFIG/lem/ai-mode"
        cp -R "${ai_files[@]/#/$app_dir/}" "$CONFIG/lem/ai-mode/"
      fi
      lem_loads+=("ai-mode/bonk-ai.lisp:C-c a:bonk-ai")
      grep -qF "bonk-claude.lisp" "$CONFIG/lem/init.lisp" 2>/dev/null &&
        say "Lem: claude-mode is now ai-mode; the bonk-claude.lisp lines in init.lisp can go"
    fi
    # Load them from init.lisp unless it already mentions the file (by name, so
    # one loaded from somewhere else counts).
    init=$CONFIG/lem/init.lisp
    for entry in "${lem_loads[@]}"; do
      IFS=: read -r file key command <<<"$entry"
      grep -qF "${file##*/}" "$init" 2>/dev/null && continue
      [[ -s $init ]] || printf '(in-package :lem-user)\n' >>"$init"
      printf '\n;; Added by the dotfiles installer.\n(load (merge-pathnames "%s" (lem-home)))\n(define-key *global-keymap* "%s" (quote %s))\n' \
        "$file" "$key" "$command" >>"$init"
      say "Lem: added $file to init.lisp ($key runs $command)"
    done
  else
    say "Lem is not installed: skipping bonk-ranger and ai-mode"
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

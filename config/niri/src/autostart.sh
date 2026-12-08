#!/bin/bash
# Started once by niri (spawn-sh-at-startup). Each daemon is skipped if missing.
export PATH="$HOME/.local/bin:$PATH"   # helper scripts live here; not on PATH by default on Arch
log="$HOME/.cache/logs/autostart"
mkdir -p "$log"

run() { # run <process-name> <command...>
  local name=$1; shift
  command -v "$1" >/dev/null || return 0
  pgrep -x "$name" >/dev/null || "$@" >"$log/$name.log" 2>&1 &
}

run swaybg      swaybg -m fill -i "$HOME/Pictures/Wallpapers/wallpaper.png"
run waybar      waybar
run bar-watchdog bar-watchdog   # restarts waybar if it hangs on monitor hotplug (~/.local/bin)
run dunst       dunst
run playerctld  playerctld daemon
run foot        foot --server
run accent-hold accent-hold   # hold a letter → ñ, á, ¿ … (built from accent-hold/)
run wl-paste    wl-paste --watch cliphist store
run screenshot-popu screenshot-popup
run swayidle    swayidle -w \
                  timeout 300 '$HOME/.local/bin/lock-unless-home' \
                  timeout 1800 'niri msg action power-off-monitors' \
                  before-sleep '$HOME/.local/bin/lock-unless-home'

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

# The wallpaper last set with `tinge apply` (its config keeps this symlink).
wallpaper="$HOME/.local/state/tinge/wallpaper"
[ -e "$wallpaper" ] || wallpaper="$HOME/Pictures/Wallpapers/wallpaper.png"
run swaybg      swaybg -m fill -i "$wallpaper"
run waybar      waybar
run bar-watchdog bar-watchdog   # restarts waybar if it hangs on monitor hotplug (~/.local/bin)
run dunst       dunst
run playerctld  playerctld daemon
run foot        foot --server
run no-tengo-enie no-tengo-enie   # hold a letter → ñ, á, ¿ … (github.com/sl33pii/no-tengo-enie)
run wl-paste    wl-paste --watch cliphist store
run screenshot-popu screenshot-popup   # github.com/sl33pii/screenshot-popup
run swayidle    swayidle -w \
                  timeout 300 '$HOME/.local/bin/lock-unless-home' \
                  timeout 1800 'niri msg action power-off-monitors' \
                  before-sleep '$HOME/.local/bin/lock-unless-home'

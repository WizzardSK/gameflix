#!/bin/bash
arg="$1"
[[ "$arg" == play://* ]] && arg="${arg#play://}"
# The page's size of the game after "#" (the download notification shows it when the server sends none)
gf_page_size=""; [[ "$arg" == *"#"* ]] && { gf_page_size="${arg#*#}"; gf_page_size=$(printf '%b' "${gf_page_size//%/\\x}"); arg="${arg%%#*}"; }
arg=$(printf '%b' "${arg//%/\\x}")
[[ -e "$arg" ]] || arg="$HOME/share/roms$arg"
set -- "$arg" "${@:2}"
# The browser fires play:// twice for one click at times: a second start of
# the same game within 10 s is dropped. Two RetroArch instances raced, one
# updated the core under the other, and both froze (EKA2L1, 3.12.2026).
{
  flock 9
  now=$(date +%s); last="${XDG_RUNTIME_DIR:-/tmp}/gameflix-play.last"
  if [[ -f "$last" ]] && read -r t u < "$last" && [[ "$u" == "$1" ]] && (( now - t < 10 )); then
    echo "Already starting $1"; exit 0
  fi
  printf '%s %s\n' "$now" "$1" > "$last"
} 9> "${XDG_RUNTIME_DIR:-/tmp}/gameflix-play.lock"
head "$1" > /dev/null 2>&1  # wakes a mounted archive; the bytes are not wanted
adresar=$(dirname "$1")
adresar2="${adresar##*/}"
case "$adresar/" in

#!/bin/zsh
# Measures how much of one processor core the app uses, with made-up agents.
# WindowServer is the part of macOS that puts all windows on the screen. Its
# number holds the work for every open window, so compare it between the rows.
# Do not click anywhere meanwhile: a click closes the panel.
set -euo pipefail
cd "${0:A:h}/.."
rounds=${1:-2}
swift build -c release --product RaceApp >&2
app="$(swift build -c release --show-bin-path)/RaceApp"
window_server=$(pgrep -x WindowServer)

cpu_seconds() { ps -o cputime= -p "$1" | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; printf "%.2f\n", s }' }

measure() {
  local name=$1; shift
  "$app" "$@" >/dev/null 2>&1 &
  local pid=$!
  # Starting up costs more than running.
  sleep 3
  local app_before=$(cpu_seconds $pid) server_before=$(cpu_seconds $window_server)
  sleep 6
  local app_after=$(cpu_seconds $pid) server_after=$(cpu_seconds $window_server)
  kill $pid; wait $pid 2>/dev/null || true
  printf '%-28s app %5.1f %%   WindowServer %5.1f %%\n' "$name" \
    $(( (app_after - app_before) * 100.0 / 6 )) $(( (server_after - server_before) * 100.0 / 6 ))
}

for round in {1..$rounds}; do
  measure "Panel closed, six driving" --demo six-driving
  measure "Panel open, six standing" --demo six-standing --open-panel
  measure "Panel open, six driving" --demo six-driving --open-panel
  measure "Colourful, six standing" --demo six-standing --open-panel --colourful
  measure "Colourful, six driving" --demo six-driving --open-panel --colourful
done

#!/usr/bin/env bash
# Lab runner: list / start / random / solution / reset.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LABS="$ROOT/labs"

usage() {
  cat <<'EOF'
Usage: ./scripts/lab.sh <command> [args]

  list              show every scenario with its level
  start <id>        inject one fault and print the ticket (id: 07 or 07-name)
  random [level]    start a scenario without naming it; optional level 1-5
  solution <id>     print the write-up
  reset             rebuild a green baseline
  verify            shorthand for ./scripts/verify.sh
EOF
}

lab_dir() {
  local id="$1" match
  match="$(find "$LABS" -maxdepth 1 -type d -name "${id}*" | sort | head -1)"
  [[ -n "$match" ]] || { echo "No lab matching '$id'. Try: ./scripts/lab.sh list" >&2; exit 1; }
  echo "$match"
}

level_of() {
  case "${1%%-*}" in
    0[1-5]) echo "1 scheduling" ;;
    0[6-9]|10) echo "2 services/config" ;;
    1[1-5]) echo "3 probes/network" ;;
    1[6-9]|20) echo "4 storage/images/resources" ;;
    *) echo "5 rollouts/nodes/incidents" ;;
  esac
}

cmd_list() {
  local last_level="" level name title
  for dir in "$LABS"/[0-9]*; do
    [[ -d "$dir" ]] || continue
    name="$(basename "$dir")"
    level="$(level_of "$name")"
    if [[ "$level" != "$last_level" ]]; then
      printf '\n\033[1;34mLevel %s\033[0m\n' "$level"
      last_level="$level"
    fi
    title="$(sed -n 's/^# Lab [0-9]*: //p' "$dir/solution.md" 2>/dev/null | head -1)"
    printf '  %-28s %s\n' "$name" "$title"
  done
  echo
}

cmd_start() {
  local dir; dir="$(lab_dir "$1")"
  local name; name="$(basename "$dir")"
  printf '\033[1;34m==>\033[0m Injecting %s\n' "$name"
  LAB_ID="${name%%-*}" bash "$dir/break.sh"
}

cmd_random() {
  local level="${1:-}" pool=()
  for dir in "$LABS"/[0-9]*; do
    [[ -d "$dir" ]] || continue
    if [[ -n "$level" ]]; then
      [[ "$(level_of "$(basename "$dir")")" == "$level "* ]] || continue
    fi
    pool+=("$dir")
  done
  [[ ${#pool[@]} -gt 0 ]] || { echo "No labs for level '$level'" >&2; exit 1; }
  local pick="${pool[$((RANDOM % ${#pool[@]}))]}"
  local name; name="$(basename "$pick")"
  printf '\033[1;34m==>\033[0m Injecting a random fault. Do not look at labs/ yet.\n'
  LAB_ID="??" bash "$pick/break.sh"
  echo "$name" > "$LABS/.current"
  printf '\033[2mWhen you are done: ./scripts/lab.sh solution $(cat labs/.current)\033[0m\n'
}

cmd_solution() {
  local dir; dir="$(lab_dir "$1")"
  cat "$dir/solution.md"
}

case "${1:-}" in
  list)     cmd_list ;;
  start)    [[ $# -ge 2 ]] || { usage; exit 1; }; cmd_start "$2" ;;
  random)   cmd_random "${2:-}" ;;
  solution) [[ $# -ge 2 ]] || { usage; exit 1; }; cmd_solution "$2" ;;
  reset)    "$ROOT/scripts/reset.sh" ;;
  verify)   "$ROOT/scripts/verify.sh" ;;
  *)        usage; exit 1 ;;
esac

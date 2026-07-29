#!/usr/bin/env bash
# Sourced by every break.sh.  Keeps the fault-injection scripts to the point.
NS=shop

# Print the incident the way on-call would receive it: symptom only, never a
# cause and never the object that was touched.
ticket() {
  printf '\n\033[1;33m--- TICKET %s ---\033[0m\n' "${LAB_ID:-??}"
  cat
  printf '\033[1;33m---\033[0m\n\n'
  printf 'Investigate with kubectl. Run ./scripts/verify.sh to check your fix.\n'
}

# Wait for the injected fault to actually become observable, so the user does
# not start investigating a cluster that still looks healthy.
settle() {
  sleep "${1:-8}"
}

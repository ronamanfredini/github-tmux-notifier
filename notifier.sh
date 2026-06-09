#!/usr/bin/env bash
# github-tui-notifier — PRs involving you, in your tmux status bar.
#
# Modes:
#   notifier.sh status   -> prints one line for tmux (e.g. "  3")  [empty if 0]
#   notifier.sh pick      -> fzf picker; Enter opens PR in browser
#   notifier.sh list      -> plain list to stdout
#   notifier.sh json      -> raw gh json (for debugging)
#
# Requires: gh (authenticated), jq, fzf (for `pick`).

set -euo pipefail

# ---- config -----------------------------------------------------------------
# Scope of PRs to watch. Swap --involves for --review-requested for a strict
# "I was added as a reviewer" alarm (drops your own authored PRs).
ME="$(gh api user --jq .login 2>/dev/null || echo "@me")"
SEARCH=(gh search prs --involves="$ME" --state=open --limit=50 --sort=updated)

# Cache so tmux polling every 30s doesn't hammer the API.
CACHE="${TMPDIR:-/tmp}/gh-notifier-${ME}.json"
CACHE_TTL=60   # seconds

ICON=""
JSON_FIELDS=number,title,url,repository,author,updatedAt
# -----------------------------------------------------------------------------

fetch() {
  # Refresh cache if missing or stale.
  if [[ -f "$CACHE" ]]; then
    local age
    age=$(( $(date +%s) - $(stat -f %m "$CACHE" 2>/dev/null || stat -c %Y "$CACHE") ))
    [[ $age -lt $CACHE_TTL ]] && { cat "$CACHE"; return; }
  fi
  if out=$("${SEARCH[@]}" --json "$JSON_FIELDS" 2>/dev/null); then
    printf '%s' "$out" > "$CACHE"
    printf '%s' "$out"
  else
    # On failure, serve stale cache if we have it; else empty array.
    [[ -f "$CACHE" ]] && cat "$CACHE" || echo '[]'
  fi
}

cmd_status() {
  local n
  n=$(fetch | jq 'length')
  [[ "$n" -gt 0 ]] && printf '%s %s' "$ICON" "$n" || true
}

cmd_list() {
  fetch | jq -r '.[] | "#\(.number)  \(.repository.nameWithOwner)  \(.title)  (@\(.author.login))"'
}

cmd_pick() {
  local sel
  sel=$(fetch | jq -r '.[] | "\(.url)\t#\(.number) [\(.repository.nameWithOwner)] \(.title) — @\(.author.login)"' \
    | fzf --with-nth=2.. --delimiter='\t' \
          --prompt="PR > " --header="Enter: open in browser  |  Esc: quit" \
          --preview-window=hidden) || return 0
  local url="${sel%%$'\t'*}"
  [[ -n "$url" ]] && gh pr view --web "$url" 2>/dev/null || open "$url"
}

case "${1:-status}" in
  status) cmd_status ;;
  list)   cmd_list ;;
  pick)   cmd_pick ;;
  json)   fetch ;;
  *) echo "usage: $0 {status|pick|list|json}" >&2; exit 1 ;;
esac

#!/usr/bin/env bash
# github-tui-notifier — PRs involving you, in your tmux status bar.
#
# Modes:
#   notifier.sh status   -> tmux line: "<involved> ●<new>"  (●N = unread updates)
#   notifier.sh pick      -> fzf picker; Enter opens PR in browser
#   notifier.sh list      -> plain list to stdout
#   notifier.sh new       -> count of unread relevant notifications
#   notifier.sh inbox     -> list unread notifications (reason + title)
#   notifier.sh read      -> mark all relevant notifications read (clears ●)
#   notifier.sh json      -> raw gh json (for debugging)
#
# Requires: gh (authenticated), jq, fzf (for `pick`).

set -euo pipefail

# ---- config -----------------------------------------------------------------
# Scope of PRs to watch. Swap --involves for --review-requested for a strict
# "I was added as a reviewer" alarm (drops your own authored PRs).
ME="$(gh api user --jq .login 2>/dev/null || echo "@me")"
SEARCH=(gh search prs --involves="$ME" --state=open --limit=50 --sort=updated)

# Notification reasons that mean "a PR I care about got updated".
# Drops "subscribed" (dependency-bot noise) and CI chatter.
REASONS='["review_requested","mention","team_mention","author","comment","assign"]'

# Cache so tmux polling doesn't hammer the API.
CACHE="${TMPDIR:-/tmp}/gh-notifier-${ME}.json"
NCACHE="${TMPDIR:-/tmp}/gh-notifier-notif-${ME}.json"
CACHE_TTL=60   # seconds

ICON=""
NEW_COLOR="colour203"   # tmux colour for the ●N "new updates" marker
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

# Unread notifications whose reason is in REASONS (cached like fetch()).
fetch_notifs() {
  if [[ -f "$NCACHE" ]]; then
    local age
    age=$(( $(date +%s) - $(stat -f %m "$NCACHE" 2>/dev/null || stat -c %Y "$NCACHE") ))
    [[ $age -lt $CACHE_TTL ]] && { cat "$NCACHE"; return; }
  fi
  if out=$(gh api "/notifications?per_page=100" 2>/dev/null \
            | jq -c --argjson r "$REASONS" '[.[] | select(.reason as $x | $r | index($x))]'); then
    printf '%s' "$out" > "$NCACHE"
    printf '%s' "$out"
  else
    [[ -f "$NCACHE" ]] && cat "$NCACHE" || echo '[]'
  fi
}

cmd_new() { fetch_notifs | jq 'length'; }

cmd_inbox() {
  fetch_notifs | jq -r '.[] | "[\(.reason)] \(.repository.full_name) — \(.subject.title)"'
}

# Build "html_url<TAB>label" rows, tagging PRs with their state (merged/closed).
# One gh api call per PR to read state — only run on demand from npick.
notif_rows() {
  local g=$'\033[32m' r=$'\033[31m' z=$'\033[0m'   # green / red / reset (fzf --ansi)
  fetch_notifs | jq -c '.[]' | while read -r row; do
    local api type html reason repo title tag=""
    api=$(jq -r '.subject.url // empty' <<<"$row")
    type=$(jq -r '.subject.type' <<<"$row")
    reason=$(jq -r '.reason' <<<"$row")
    repo=$(jq -r '.repository.full_name' <<<"$row")
    title=$(jq -r '.subject.title' <<<"$row")
    html=$(sed -e 's#api.github.com/repos#github.com#' -e 's#/pulls/#/pull/#' <<<"$api")
    if [[ "$type" == "PullRequest" && -n "$api" ]]; then
      local st
      st=$(gh api "$api" --jq 'if .merged then "merged" elif .state=="closed" then "closed" else "open" end' 2>/dev/null || echo "")
      case "$st" in
        merged) tag=" ${g}-- merged${z}" ;;
        closed) tag=" ${r}-- closed${z}" ;;
      esac
    fi
    printf '%s\t[%s] %s — %s%s\n' "$html" "$reason" "$repo" "$title" "$tag"
  done
}

# fzf picker over unread notifications; Enter opens the PR/issue in the browser.
cmd_npick() {
  local sel
  sel=$(notif_rows \
    | fzf --ansi --with-nth=2.. --delimiter='\t' \
          --prompt="notif > " --header="Enter: open in browser  |  Esc: quit") || return 0
  local url="${sel%%$'\t'*}"
  [[ -n "$url" ]] && open "$url"
}

cmd_read() {
  # Mark every relevant unread thread as read on GitHub, then bust the cache.
  fetch_notifs | jq -r '.[].id' | while read -r id; do
    [[ -n "$id" ]] && gh api -X PATCH "/notifications/threads/$id" >/dev/null 2>&1 || true
  done
  rm -f "$NCACHE"
  echo "marked read"
}

cmd_status() {
  local n new out=""
  n=$(fetch | jq 'length')
  new=$(fetch_notifs | jq 'length')
  [[ "$n" -gt 0 ]] && out="$ICON $n"
  if [[ "$new" -gt 0 ]]; then
    [[ -n "$out" ]] && out="$out "
    out="$out#[fg=$NEW_COLOR]●$new#[default]"
  fi
  printf '%s' "$out"
}

cmd_list() {
  fetch | jq -r '.[] | "#\(.number)  \(.repository.nameWithOwner)  \(.title)  (@\(.author.login))"'
}

cmd_pick() {
  local sel d=$'\033[2m' z=$'\033[0m'   # dim / reset for the "Nm ago" suffix
  sel=$(fetch | jq -r --arg d "$d" --arg z "$z" '
      def rel: (now - (.updatedAt|fromdateiso8601)) as $s
        | if   $s < 60    then "just now"
          elif $s < 3600  then "\(($s/60)|floor)m ago"
          elif $s < 86400 then "\(($s/3600)|floor)h ago"
          else                 "\(($s/86400)|floor)d ago" end;
      .[] | "\(.url)\t#\(.number) [\(.repository.nameWithOwner)] \(.title) — @\(.author.login)  \($d)(updated \(rel))\($z)"' \
    | fzf --ansi --with-nth=2.. --delimiter='\t' \
          --prompt="PR > " --header="Enter: open in browser  |  Esc: quit" \
          --preview-window=hidden) || return 0
  local url="${sel%%$'\t'*}"
  [[ -n "$url" ]] && gh pr view --web "$url" 2>/dev/null || open "$url"
}

case "${1:-status}" in
  status) cmd_status ;;
  list)   cmd_list ;;
  pick)   cmd_pick ;;
  new)    cmd_new ;;
  inbox)  cmd_inbox ;;
  npick)  cmd_npick ;;
  rows)   notif_rows ;;
  read)   cmd_read ;;
  json)   fetch ;;
  *) echo "usage: $0 {status|pick|list|new|inbox|npick|read|json}" >&2; exit 1 ;;
esac

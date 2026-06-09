# github-tui-notifier

PRs involving you, shown in your **tmux status bar**. A single bash script over the
`gh` CLI — no compiled binary, no background daemon. tmux polls it on its normal
status interval; a short cache keeps API calls down.

## What it looks like

```
                                          14 "pane-title" 14:32 09-Jun-26
```

The ` 14` segment sits at the left of `status-right`. It's empty when there are
zero matching PRs, so the bar stays clean.

## Requirements

- [`gh`](https://cli.github.com) — authenticated (`gh auth status`)
- `jq`
- `fzf` (only for the `pick` popup)
- `tmux`

## Modes

```bash
notifier.sh status   # tmux line: "<involved> ●<new>", e.g. " 14 ●5"  (empty if 0)
notifier.sh pick     # fzf picker; Enter opens the PR in your browser
                     #   each row shows a dim "(updated Nm ago)" on the right
notifier.sh list     # plain list to stdout
notifier.sh new      # count of unread relevant notifications
notifier.sh inbox    # list unread notifications (reason + title)
notifier.sh npick    # fzf picker of unread notifications; Enter opens in browser
                     #   PR rows are tagged: green "-- merged", red "-- closed"
notifier.sh read     # mark all relevant notifications read (clears ●)
notifier.sh json     # raw gh JSON (debugging)
```

## Update alerts (the red ●N)

The count (` 14`) is a snapshot of open PRs involving you. The **`●N`** marker is
the live "something changed" signal: it counts *unread* GitHub notifications whose
`reason` means a PR you care about got activity —

| reason            | meaning                          |
|-------------------|----------------------------------|
| `review_requested`| you were added as a reviewer     |
| `mention`         | you were @-mentioned             |
| `team_mention`    | a team you're in was mentioned   |
| `author`          | your own PR got activity         |
| `comment`         | new comment on a thread you follow |
| `assign`          | you were assigned                |

`subscribed` (dependency-bot noise) and CI chatter are filtered out — edit
`REASONS` in `notifier.sh` to adjust. When a watched PR is updated, GitHub marks
its thread unread, `●N` rises, and the status-bar text changes. Clear it with
`prefix + G` (marks those threads read on GitHub).

## tmux integration

Added to `~/.tmux.conf`:

```tmux
set -g status-right "#(~/github-tmux-notifier/notifier.sh status) #{?window_bigger,[#{window_offset_x}#,#{window_offset_y}] ,}\"#{=21:pane_title}\" %H:%M %d-%b-%y"
bind-key g popup -E -w 90% -h 70% "~/github-tmux-notifier/notifier.sh pick"
bind-key i popup -E -w 90% -h 70% "~/github-tmux-notifier/notifier.sh npick"
bind-key G run-shell "~/github-tmux-notifier/notifier.sh read"
```

The `-w 90% -h 70%` keeps the popup large enough that PR rows (including the
`(updated Nm ago)` tail) aren't truncated — bump them if you want more room.

- The status segment refreshes on tmux's `status-interval` (currently 15s).
- `prefix + g` opens the PR fzf popup. Enter opens the highlighted PR in the browser.
- `prefix + i` opens the **notifications** fzf popup (the actual update alerts).
- `prefix + G` marks relevant notifications read, clearing the red `●N`.

Reload after editing: `tmux source-file ~/.tmux.conf`.

## Configuration

Edit the `# config` block at the top of `notifier.sh`:

| Variable     | Purpose                                                        |
|--------------|---------------------------------------------------------------|
| `SEARCH`     | The `gh search prs` query. See scope note below.              |
| `CACHE_TTL`  | Min seconds between real API calls (default 60).              |
| `ICON`       | The status-bar glyph (default ``).                          |
| `ME`         | Your GitHub login (auto-detected via `gh api user`).          |

### Scope: who counts?

Default is **`--involves`** — every open PR you touch in any way, *including your
own authored PRs*. For a strict "I was added as a reviewer" alarm, swap it:

```bash
# in notifier.sh
SEARCH=(gh search prs --review-requested="$ME" --state=open --limit=50 --sort=updated)
```

Other useful filters: `--review-requested`, `--assignee`, `--author`, `--mentions`.

## How the cache works

Results are cached at `$TMPDIR/gh-notifier-<login>.json`. tmux may call `status`
every 15s, but a real `gh` request only fires when the cache is older than
`CACHE_TTL`. If a request fails (offline, rate limit), the last good cache is
served so the bar never shows errors.

## Troubleshooting

- **Segment blank** — either 0 PRs, or run `notifier.sh json` to check `gh` works.
- **`Invalid search query`** — `@me` isn't valid in `gh search prs`; the script
  resolves your real login via `gh api user`.
- **Popup empty** — confirm `fzf` is installed and on `PATH`.
- **Force refresh** — `rm "$TMPDIR"/gh-notifier-*.json`.
- **`●N` won't clear** — `notifier.sh read` marks threads read on GitHub; the
  marker drops on the next refresh (≤`CACHE_TTL`).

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
notifier.sh status   # one line for tmux, e.g. " 14"  (empty if 0)
notifier.sh pick     # fzf picker; Enter opens the PR in your browser
notifier.sh list     # plain list to stdout
notifier.sh json     # raw gh JSON (debugging)
```

## tmux integration

Added to `~/.tmux.conf`:

```tmux
set -g status-right "#(~/github-tmux-notifier/notifier.sh status) #{?window_bigger,[#{window_offset_x}#,#{window_offset_y}] ,}\"#{=21:pane_title}\" %H:%M %d-%b-%y"
bind-key g run-shell "tmux popup -E '~/github-tmux-notifier/notifier.sh pick'"
```

- The status segment refreshes on tmux's `status-interval` (currently 15s).
- `prefix + g` opens the fzf popup. Enter opens the highlighted PR in the browser.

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

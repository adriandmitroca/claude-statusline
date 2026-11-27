# claude-statusline

A two-line status line for [Claude Code](https://claude.com/claude-code). It shows where you
are, what you are running, and — the reason this exists — **whether you are using your usage
limits faster than they reset**.

![Screenshot of the status line](assets/statusline.png)

## Segments

```
agent/fix-worktree-prune worktree  ⎇ fix/worktree-prune  Opus 5.5 ⚡  ctx ━━━━━━━─ 82%
5h ━━━───── 36% →18:00 · on pace  │  7d ━━━━━━── 77% →16h · on pace  │  ~$0.00  │  +12/-3  │  you@example.com
```

**Line 1: context**

| | Meaning |
|---|---|
| location | Inside a repo, the repo name and the path below its root. A linked worktree is named after its main checkout and tagged `worktree`. Outside a repo, the path with `$HOME` as `~` |
| `⎇` | Git branch (short SHA when detached). Hidden outside a repo |
| model | Model, with ⚡ when fast mode is on |
| `ctx` | Context window remaining: green above 40%, amber to 20%, red below |

**Line 2: usage and account**

| | Meaning |
|---|---|
| `5h` | 5-hour quota used, then `→` the clock time it resets |
| `7d` | 7-day quota used, then `→` **how long until it resets** |
| `on pace` | The quota used is no more than 10 points ahead of the share of the window passed |
| `+18 ahead` | You have used 18 points more of the quota than of the window: slow down, or the quota runs out before the reset |
| `~$` | Session cost, API-equivalent estimate (dim: on a subscription it is not money spent) |
| `+/-` | Lines added / removed this session |
| account | The email of the signed-in Claude account |

Each meter has 8 cells; the lit cells take the colour of its percentage.

Everything comes straight from the JSON that Claude Code pipes to the script. Nothing is
scraped, guessed, fetched, or stored between renders.

## How pace is worked out

Claude Code reports `used_percentage` and `resets_at` per window. The window length is fixed
(5 hours, 7 days), so how much of it has passed is exact arithmetic:

```
elapsed% = (window − (resets_at − now)) / window × 100
ahead    = used% − elapsed%
```

Using quota at the same rate as the clock ends the window at 100% exactly at the reset. The
segment turns red only when `ahead` is more than 10 points, so a short burst early in a window
stays quiet.

A projected burn rate (`%/h`, runway) was tried first and dropped. It extrapolates the hours you
work across the hours you do not: five hours of normal work at the start of a week read as
26%/day and a red "lasts 3.6d". Comparing with elapsed time has no such failure, needs no history,
and is correct from the first render.

## Install

```sh
git clone git@github.com:adriandmitroca/claude-statusline.git
chmod +x claude-statusline/statusline.sh
```

Point `~/.claude/settings.json` at it:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/path/to/claude-statusline/statusline.sh",
    "padding": 0
  }
}
```

Requires `bash`, `jq`, and `awk`. Honours `NO_COLOR`.

## Tuning

The on-pace margin is the `10` in `pace()`. Colours are the `CLR_*` variables at the top, as
xterm-256 codes.

## Testing

Feed it a payload on stdin — no Claude Code session required:

```sh
echo '{
  "cwd": "/tmp",
  "model": {"display_name": "Opus 5"},
  "rate_limits": {
    "five_hour": {"used_percentage": 61, "resets_at": '"$(($(date +%s) + 10800))"'},
    "seven_day": {"used_percentage": 54, "resets_at": '"$(($(date +%s) + 345600))"'}
  }
}' | ./statusline.sh
```

Vary `resets_at` to move the pace, since how far into the window you are is what it compares
against.

## License

MIT — see [LICENSE](LICENSE).

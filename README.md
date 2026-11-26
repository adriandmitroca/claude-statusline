# claude-statusline

A two-line status line for [Claude Code](https://claude.com/claude-code). It shows where you
are, what you are running, and — the reason this exists — **how fast you are burning through
your usage limits and when you will run out**.

![Screenshot of the status line](assets/statusline.png)

## Segments

```
agent/fix-worktree-prune worktree  ⎇ fix/worktree-prune  Opus 5.5 ⚡  ctx ▰▰▰▰▰▰▰▱ 82%
5h ▰▰▰▱▱▱▱▱ 36% →18:00 · 9%/h ✓  │  7d ▰▰▰▰▰▰▱▱ 77% →16h · 12%/d · lasts 1.9d ✓  │  ~$0.00  │  +12/-3  │  personal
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
| `%/h`, `%/d` | Burn rate for each window |
| `empty 16:40` | The 5-hour quota runs out before the reset, at this time |
| `lasts 1.9d` | **How long the 7-day quota lasts** at that rate |
| ✓ | The quota outlasts the reset: you finish the window with quota to spare |
| `~$` | Session cost, API-equivalent estimate (dim: on a subscription it is not money spent) |
| `+/-` | Lines added / removed this session |
| account | `personal` for a consumer mailbox, else the first part of the account's domain |

Each meter has 8 cells and takes the colour of its percentage.

Read the 7-day segment as a pair: `→4.6d` is how long the window has left, `lasts 9.0d` is how
long your quota has left. Whichever is smaller is what actually limits you. The 5-hour window shows
its `empty` time only when you are on track to run out, since a projection past the reset tells you
nothing there; the 7-day runway always shows, because on a week-long horizon knowing you have
nine days of headroom is itself the useful answer.

Everything except the burn rate comes straight from the JSON that Claude Code pipes to the
script. Nothing is scraped, guessed, or fetched.

## How the rates are worked out

Claude Code reports `used_percentage` and `resets_at` per window, but no rate. The two windows
need different treatment, because a method that suits one is badly wrong for the other.

### 7-day: window average, no sampling

The weekly quota accumulates from a known start — `resets_at` minus 7 days — and
`used_percentage` is cumulative since then. So the average pace is exact arithmetic:

```
rate    = used% / days elapsed in the window
runway  = (100 − used%) / rate
```

No history, no state file, correct from the first render.

The tempting alternative — sample the counter and measure its slope, as the 5-hour window does
— produces garbage here. Half an hour of hard work moves the weekly counter 2–3%, which
extrapolates to **over 100%/day**: a projection that assumes you work around the clock without
sleeping. No sample-size threshold rescues it, because the flaw is the extrapolation, not the
sample. A week-long horizon needs a week-shaped measurement, and the window average is one.

It does mean the number is an average, not your current pace: three idle days followed by heavy
use will read low. That is the right bias for a quota you have to make last days.

### 5-hour: sampled slope

Here recent pace *is* the signal — the window is short enough that you spend most of it in one
sitting. Each render appends a `(timestamp, used%)` sample to `~/.claude/cache/`:

```
1786538400          <- the window's resets_at, used as a header
1786525739 9
1786526944 14
```

The slope from the oldest sample inside the lookback to the live reading gives the rate. The
header is what keeps it honest — when `resets_at` changes the quota has rolled over, so the old
samples are dropped rather than averaged into a new window.

| Lookback | History needed | Sample interval |
|---|---|---|
| 45 min | 5 min | 60 s |

The rate stays hidden until there is enough history and while usage is flat, so it appears a
few minutes into a session. Samples only accumulate while a session is open; concurrent
sessions share the file and all report the same account-wide numbers, so they simply feed each
other more samples.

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

The 5-hour knobs are the `burn_rate` call arguments, all in seconds:

```sh
burn_rate 5h "$rl5" "${rl5_reset:-0}" 2700 300 60
#                                     \    \   \
#                              lookback  min_span  sample_interval
```

A shorter lookback reacts faster and jitters more. The 7-day figure has nothing to tune — it is
arithmetic on values the harness already reports. Colours are the `CLR_*` variables at the top,
as xterm-256 codes.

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

Seed `~/.claude/cache/statusline-burn-5h` with an older sample to make the 5-hour rate appear
on the first run. The 7-day figure needs no seeding — vary `resets_at` to move it, since how far
into the window you are is what drives the average.

## License

MIT — see [LICENSE](LICENSE).

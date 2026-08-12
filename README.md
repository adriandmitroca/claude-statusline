# claude-statusline

A two-line status line for [Claude Code](https://claude.com/claude-code). It shows where you
are, what you are running, and — the reason this exists — **how fast you are burning through
your usage limits and when you will run out**.

![Screenshot of the status line](assets/statusline.png)

## Segments

**Line 1 — context**

| | Meaning |
|---|---|
| 📁 | Working directory, `$HOME` collapsed to `~` |
| 🌿 | Git branch (short SHA when detached); hidden outside a repo |
| 🤖 | Model, with ⚡ when fast mode is on |
| 🧠 | Context window remaining — green above 40%, amber to 20%, red below |

**Line 2 — account and usage**

| | Meaning |
|---|---|
| 👤 | Signed-in account |
| ⏳ `5h` | 5-hour quota used, `→` the clock time it resets |
| 📅 `7d` | 7-day quota used, `→` **how long until it resets** |
| 🔥 | Burn rate: `%/h` for the 5-hour window, `%/d` for the 7-day one |
| ⌛ | **How long the quota lasts** at that rate — a clock time on the 5-hour window, a countdown on the 7-day one |
| ✓ | The runway outlasts the reset: you finish the window with quota to spare |
| 💰 | Session cost, API-equivalent estimate |
| 📝 | Lines added / removed this session |

Read the 7-day segment as a pair: `→4.6d` is how long the window has left, `⌛9.0d` is how long
your quota has left. Whichever is smaller is what actually limits you. The 5-hour window shows
its `⌛` only when you are on track to run out, since a projection past the reset tells you
nothing there; the 7-day runway always shows, because on a week-long horizon knowing you have
nine days of headroom is itself the useful answer.

Everything except the burn rate comes straight from the JSON that Claude Code pipes to the
script. Nothing is scraped, guessed, or fetched.

## How the burn rate works

Claude Code reports `used_percentage` and `resets_at` per limit window, but not a rate. So each
render appends a `(timestamp, used%)` sample to a small file under `~/.claude/cache/`:

```
1786538400          <- the window's resets_at, used as a header
1786525739 9
1786526944 14
```

The slope from the oldest sample still inside the lookback window to the live reading gives the
rate; `(100 − used) / rate` gives the exhaustion time. The header is the trick that keeps this
honest — when `resets_at` changes the quota has rolled over, so the old samples are dropped
rather than averaged into a new window.

| Window | Lookback | History needed | Movement needed | Sample interval |
|---|---|---|---|---|
| 5-hour | 45 min | 5 min | 1% | 60 s |
| 7-day | 24 h | 30 min | 3% | 5 min |

The **movement** column is the one that matters. `used_percentage` arrives as whole integers,
so a 1% delta is mostly quantisation error: measured across half an hour it projects to roughly
±60%/day of noise. Elapsed time alone is a bad gate — the fix is to wait until usage has
actually moved far enough to measure. The 5-hour window clears several integer steps inside its
lookback and needs no help, so it keeps a threshold of 1%.

The practical effect is that the 5-hour rate appears within minutes, while the 7-day rate holds
back until it has real signal — a few hours of moderate use, sooner if you are burning hard.
A blank 7-day rate means "not measurable yet", not "zero".

Samples only accumulate while a Claude Code session is open. Concurrent sessions share the
files and all report the same account-wide numbers, so they simply feed each other more
samples.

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

The knobs are the `burn_rate` call arguments — the first four are seconds, the last is percent:

```sh
burn_rate 5h "$rl5" "${rl5_reset:-0}" 2700 300 60 1
#                                      \    \   \  \
#                               lookback  min_span  |  min_delta
#                                            sample_interval
```

A shorter lookback reacts faster and jitters more. Lowering `min_delta` on the 7-day window
makes a number appear sooner, at the cost of it being largely noise. Colours are the `CLR_*` variables at the top,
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

Seed `~/.claude/cache/statusline-burn-5h` with an older sample to make a rate appear on the
first run.

## License

MIT — see [LICENSE](LICENSE).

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
| ⏳ `5h` | 5-hour quota used, `→` its reset time |
| 📅 `7d` | 7-day quota used |
| 🔥 | Burn rate: `%/h` for the 5-hour window, `%/d` for the 7-day one |
| ⌛ | Projected time you hit 100% — **only** when that lands before the reset |
| ✓ | At this pace the quota outlives its window |
| 💰 | Session cost, API-equivalent estimate |
| 📝 | Lines added / removed this session |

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

| Window | Lookback | History needed | Sample interval |
|---|---|---|---|
| 5-hour | 45 min | 5 min | 60 s |
| 7-day | 24 h | 30 min | 5 min |

The rate stays hidden until there is enough history, and while usage is flat. Samples only
accumulate while a Claude Code session is open, and `used_percentage` arrives as whole
integers, so the first readings are coarse — the lookback smooths that out. Concurrent sessions
share the files and all write the same account-wide numbers, so they simply feed each other
more samples.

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

The knobs are the `burn_rate` call arguments — `lookback`, `min_span`, `sample_interval`, all in
seconds:

```sh
burn_rate 5h "$rl5" "${rl5_reset:-0}" 2700 300 60
```

A shorter lookback reacts faster and jitters more. Colours are the `CLR_*` variables at the top,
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

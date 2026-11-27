#!/bin/bash
# Claude Code statusline — only values reported directly by the harness

input=$(cat)

# ---- color helpers ----
use_color=1
[ -n "$NO_COLOR" ] && use_color=0
clr() { [ "$use_color" -eq 1 ] && printf '\033[%sm' "$1"; }
rst() { [ "$use_color" -eq 1 ] && printf '\033[0m'; }

CLR_DIR='38;5;117'    # sky blue
CLR_GIT='38;5;150'    # soft green
CLR_MODEL='38;5;147'  # light purple
CLR_FAST='38;5;220'   # bright gold
CLR_DIFF='38;5;245'   # gray
CLR_SEP='38;5;240'    # dim gray separator
CLR_USER='38;5;110'   # muted blue
CLR_BURN='38;5;209'   # amber
CLR_EMPTY='38;5;203'  # red — projected to hit the cap before it resets
CLR_SAFE='38;5;114'   # green — projected to survive the window

CLR_DIM='38;5;244'    # labels and secondary values
CLR_TAG='38;5;242'    # the worktree tag
CLR_TRACK='38;5;238'  # unlit meter cells

sep() { printf '  %s│%s  ' "$(clr $CLR_SEP)" "$(rst)"; }

# An 8-cell meter for a percentage: lit cells in the current colour, the rest dim.
# Box-drawing ━ stays inside its cell; ▰▱ render wide in many fonts and swallow
# the space after the meter. Without colour the unlit cells turn thin (─).
meter() {
  local off='━'; [ "$use_color" -eq 0 ] && off='─'
  awk -v p="$1" -v dim="$(clr $CLR_TRACK)" -v on="$(clr "$2")" -v off="$off" 'BEGIN {
    n = int(p * 8 / 100 + 0.5); if (n < 0) n = 0; if (n > 8) n = 8
    printf "%s", on; for (i = 0; i < n; i++) printf "━"
    printf "%s", dim; for (i = n; i < 8; i++) printf "%s", off
    printf "%s", on
  }'
}

# The harness reports percentages as floats (e.g. 29.999999999) — round before
# printing and before any integer comparison, which would otherwise error out.
round() { [ -n "$1" ] && printf '%.0f' "$1" 2>/dev/null; }

usage_color() {
  if   [ "$1" -ge 85 ]; then printf '38;5;203'
  elif [ "$1" -ge 60 ]; then printf '38;5;215'
  else printf '38;5;158'; fi
}
fmt_hm() {
  if date -r 0 +%s >/dev/null 2>&1; then date -r "$1" +"%H:%M"; else date -d "@$1" +"%H:%M"; fi
}
# A duration in seconds as the coarsest unit that stays readable: 45m, 18h, 3.2d.
# The 7-day window spans days, where a countdown beats a weekday-and-clock stamp.
fmt_span() {
  awk -v s="$1" 'BEGIN {
    if (s < 0) s = 0
    if (s < 3600)       printf "%dm", (s + 30) / 60
    else if (s < 86400) printf "%dh", (s + 1800) / 3600
    else if (s < 8640000) printf "%.1fd", s / 86400
    else printf ">99d"
  }'
}

# ---- burn rate ----
# Samples of (time, used%) are kept per limit window so the statusline can
# derive a slope. The window's resets_at doubles as the file header: when it
# changes the quota rolled over, so the old samples are dropped.
# Only the 5-hour window is sampled: its horizon is short enough that a recent
# slope predicts it well. The 7-day window uses its window average instead.
# Args: name pct reset_epoch lookback_s min_span_s sample_interval_s
# Prints "<percent_per_hour> <exhaustion_epoch>", or nothing when the history
# is too short or usage has not moved.
burn_rate() {
  local file="$HOME/.claude/cache/statusline-burn-$1" tmp
  mkdir -p "$HOME/.claude/cache"
  [ -f "$file" ] || : > "$file"
  tmp="$file.$$"
  awk -v now="$(date +%s)" -v pct="$2" -v marker="$3" -v look="$4" \
      -v minspan="$5" -v interval="$6" -v out="$tmp" '
    BEGIN { n = 0 }
    NR == 1 { if ($0 != marker) stale = 1; next }
    !stale && $1 + 0 >= now - look && $1 + 0 <= now { t[n] = $1 + 0; p[n] = $2 + 0; n++ }
    END {
      span = n ? now - t[0] : 0
      delta = n ? pct - p[0] : 0
      if (!n || now - t[n-1] >= interval) { t[n] = now; p[n] = pct; n++ }
      printf("%s\n", marker) > out
      for (i = 0; i < n; i++) printf("%d %s\n", t[i], p[i]) > out
      close(out)
      if (span < minspan || delta <= 0 || pct >= 100) exit
      rate = delta / span * 3600
      printf "%.2f %d\n", rate, now + (100 - pct) / rate * 3600
    }
  ' "$file" 2>/dev/null
  mv -f "$tmp" "$file" 2>/dev/null || rm -f "$tmp"
}

fmt_rate() { # trims to one decimal below 10, whole numbers above
  awk -v r="$1" 'BEGIN { printf (r < 10 ? "%.1f" : "%.0f"), r }'
}

# ---- extract data ----
current_dir=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // "?"' 2>/dev/null | sed "s|^$HOME|~|")
model_name=$(echo "$input" | jq -r '.model.display_name // "Claude"' 2>/dev/null)
fast_mode=$(echo "$input" | jq -r '.fast_mode // false' 2>/dev/null)

# ---- account (not in the statusline payload — read from ~/.claude.json) ----
# That file is ~300 KB and rarely changes, so cache the field we need.
acct_src="$HOME/.claude.json"
acct_cache="$HOME/.claude/cache/statusline-account"
if [ -r "$acct_src" ]; then
  if [ ! -f "$acct_cache" ] || [ "$acct_src" -nt "$acct_cache" ]; then
    mkdir -p "$(dirname "$acct_cache")"
    jq -r '.oauthAccount.emailAddress // ""' "$acct_src" > "$acct_cache" 2>/dev/null
  fi
  read -r acct_email < "$acct_cache" 2>/dev/null
fi
# ---- git ----
# Inside a repo the location is the repo name plus the path below its root, not
# the full path: a worktree under ~/code/worktrees/<repo>/<dir>
# otherwise spends half the line on its prefix. A linked worktree is named after
# the main checkout and tagged, since its own folder name is usually the branch.
git_branch="" location="$current_dir" location_tag=""
if top=$(git rev-parse --show-toplevel 2>/dev/null); then
  git_branch=$(git branch --show-current 2>/dev/null)
  [ -z "$git_branch" ] && git_branch=$(git rev-parse --short HEAD 2>/dev/null)
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
  cwd_abs=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty' 2>/dev/null)
  sub="${cwd_abs#"$top"}"
  if [ -n "$common" ] && [ "${common%/.git}" != "$top" ]; then
    location="$(basename "${common%/.git}")/$(basename "$top")${sub}"
    location_tag="worktree"
  else
    location="$(basename "$top")${sub}"
  fi
fi

# ---- context window ----
ctx_rem=$(round "$(echo "$input" | jq -r '.context_window.remaining_percentage // empty' 2>/dev/null)")
ctx_txt="" CLR_CTX='1;37'
if [ -n "$ctx_rem" ] 2>/dev/null; then
  if   [ "$ctx_rem" -le 20 ]; then CLR_CTX='38;5;203'
  elif [ "$ctx_rem" -le 40 ]; then CLR_CTX='38;5;215'
  else CLR_CTX='38;5;158'; fi
  ctx_txt="ctx $(meter "$ctx_rem" "$CLR_CTX") ${ctx_rem}%"
fi

# ---- rate limits (reported by Claude Code itself) ----
now=$(date +%s)
rl5=$(round "$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null)")
rl5_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty' 2>/dev/null)
rl7=$(round "$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null)")
rl7_reset=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty' 2>/dev/null)

five_txt=""
if [ -n "$rl5" ]; then
  five_txt="$(clr "$(usage_color "$rl5")")5h $(meter "$rl5" "$(usage_color "$rl5")") ${rl5}%$(rst)"
  [ -n "$rl5_reset" ] && five_txt="${five_txt} $(clr $CLR_DIM)→$(fmt_hm "$rl5_reset")$(rst)"
  read -r rate5 eta5 < <(burn_rate 5h "$rl5" "${rl5_reset:-0}" 2700 300 60)
  if [ -n "$rate5" ]; then
    five_txt="${five_txt} $(clr $CLR_DIM)· $(clr $CLR_BURN)$(fmt_rate "$rate5")%/h$(rst)"
    if [ -n "$rl5_reset" ] && [ "$eta5" -ge "$rl5_reset" ] 2>/dev/null; then
      five_txt="${five_txt} $(clr $CLR_SAFE)✓$(rst)"
    else
      five_txt="${five_txt} $(clr $CLR_DIM)·$(rst) $(clr $CLR_EMPTY)empty $(fmt_hm "$eta5")$(rst)"
    fi
  fi
fi
week_txt=""
if [ -n "$rl7" ]; then
  week_txt="$(clr "$(usage_color "$rl7")")7d $(meter "$rl7" "$(usage_color "$rl7")") ${rl7}%$(rst)"
  [ -n "$rl7_reset" ] && week_txt="${week_txt} $(clr $CLR_DIM)→$(fmt_span "$((rl7_reset - now))")$(rst)"
  # No sampling here. The weekly quota accumulates from a known start
  # (resets_at - 7d) and used_percentage is cumulative since then, so the
  # average pace is exact arithmetic and available immediately. Sampling a
  # slope instead would extrapolate a burst of work across a whole week —
  # 30 minutes of hard use reads as >100%/day, which nobody sustains.
  read -r rate7 eta7 < <(awk -v now="$now" -v pct="$rl7" -v reset="${rl7_reset:-0}" 'BEGIN {
    elapsed = now - (reset - 604800)
    if (!reset || elapsed < 3600 || pct <= 0 || pct >= 100) exit
    rate = pct / elapsed * 86400
    printf "%.2f %d\n", rate, now + (100 - pct) / rate * 86400
  }')
  if [ -n "$rate7" ]; then
    week_txt="${week_txt} $(clr $CLR_DIM)· $(clr $CLR_BURN)$(fmt_rate "$rate7")%/d $(clr $CLR_DIM)·$(rst)"
    # Runway always shows: green when it outlasts the reset, red when it does not.
    if [ -n "$rl7_reset" ] && [ "$eta7" -ge "$rl7_reset" ] 2>/dev/null; then
      week_txt="${week_txt} $(clr $CLR_SAFE)lasts $(fmt_span "$((eta7 - now))") ✓$(rst)"
    else
      week_txt="${week_txt} $(clr $CLR_EMPTY)lasts $(fmt_span "$((eta7 - now))")$(rst)"
    fi
  fi
fi

# ---- cost (API-equivalent estimate) / diff ----
cost_usd=$(echo "$input" | jq -r '.cost.total_cost_usd // empty' 2>/dev/null)
added=$(echo "$input" | jq -r '.cost.total_lines_added // 0' 2>/dev/null)
removed=$(echo "$input" | jq -r '.cost.total_lines_removed // 0' 2>/dev/null)

cost_txt=""
# Dim: on a subscription it is an API-price estimate, not money spent.
[[ "$cost_usd" =~ ^[0-9.]+$ ]] && cost_txt="$(clr $CLR_DIM)~\$$(printf '%.2f' "$cost_usd")$(rst)"
diff_txt=""
if [ "$added" -gt 0 ] 2>/dev/null || [ "$removed" -gt 0 ] 2>/dev/null; then
  diff_txt="$(clr $CLR_DIFF)+${added}/-${removed}$(rst)"
fi

# ---- render ----
printf '%s%s%s' "$(clr "1;$CLR_DIR")" "$location" "$(rst)"
[ -n "$location_tag" ] && printf ' %s%s%s' "$(clr $CLR_TAG)" "$location_tag" "$(rst)"
[ -n "$git_branch" ] && printf '  %s⎇ %s%s' "$(clr $CLR_GIT)" "$git_branch" "$(rst)"
printf '  %s%s%s' "$(clr $CLR_MODEL)" "$model_name" "$(rst)"
[ "$fast_mode" = "true" ] && printf ' %s⚡%s' "$(clr $CLR_FAST)" "$(rst)"
[ -n "$ctx_txt" ] && printf '  %s%s%s' "$(clr $CLR_CTX)" "$ctx_txt" "$(rst)"

parts=()
[ -n "$five_txt" ] && parts+=("$five_txt")
[ -n "$week_txt" ] && parts+=("$week_txt")
[ -n "$cost_txt" ] && parts+=("$cost_txt")
[ -n "$diff_txt" ] && parts+=("$diff_txt")
[ -n "$acct_email" ] && parts+=("$(clr $CLR_USER)${acct_email}$(rst)")

if [ "${#parts[@]}" -gt 0 ]; then
  printf '\n'
  for i in "${!parts[@]}"; do
    [ "$i" -gt 0 ] && sep
    printf '%s' "${parts[$i]}"
  done
fi
printf '\n'

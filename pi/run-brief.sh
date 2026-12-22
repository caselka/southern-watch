#!/bin/bash
# Daily Southern Watch run: research and write data/YYYY-MM-DD.json, validate it,
# rebuild docs/ and publish.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$HOME/southern-watch"

# Automated publishing is paused while pi/PAUSED exists. Delete that file to resume.
if [ -f pi/PAUSED ]; then
  echo "Southern Watch is paused; nothing was researched or published."
  exit 0
fi

# Optional extra edition: run-brief.sh <id-suffix> "<label>", e.g. run-brief.sh updated "Updated sources"
SUFFIX="${1:-}"
LABEL="${2:-}"
DATE=$(TZ=Australia/Sydney date +%F)
DATE_LONG=$(TZ=Australia/Sydney date '+%A %-d %B %Y')
OUT="data/$DATE${SUFFIX:+-$SUFFIX}.json"
LOG_DIR="$HOME/brief-logs"
mkdir -p "$LOG_DIR"
exec >>"$LOG_DIR/$DATE.log" 2>&1
echo "=== start $(date)"

# Send an alert if any step fails (skipped if no alert command is installed)
trap 'command -v notify >/dev/null && notify "Southern Watch failed" "Brief for $DATE did not publish. Check the log." 4 warning' ERR

exec 9>"$LOG_DIR/publish.lock"
flock -n 9 || { echo "another run is active"; exit 0; }
[[ "$SUFFIX" =~ ^[a-zA-Z0-9_-]*$ ]] || { echo "invalid suffix"; exit 2; }
if git diff --quiet && git diff --cached --quiet; then
  git pull -q --rebase
fi
if git cat-file -e "HEAD:$OUT" 2>/dev/null; then
  # A prior commit may still be waiting for its push.
  if git log -1 --format=%s "@{u}..HEAD" | grep -q "^Brief for $DATE"; then
    git push -q
  fi
  echo "already committed and synced"
  exit 0
fi

if [ -f "$OUT" ]; then
  echo "resuming unpublished draft $OUT"
else

PROMPT=$(sed -e "s#data/{{DATE}}.json#$OUT#g" -e "s/{{DATE}}/$DATE/g" -e "s/{{DATE_LONG}}/$DATE_LONG/g" pi/prompt.md)

# Optional background notes from the last 24h (kept locally, never committed)
DIGESTS=""
HIST=$(find "$HOME" -maxdepth 4 -type d -path "*/work/history" 2>/dev/null | head -1 || true)
if [ -n "$HIST" ] && [ -d "$HIST" ]; then
  for f in $(find "$HIST" -name '*.md' -mmin -1500 | sort | tail -3); do
    DIGESTS+=$'\n\n'"### Notes $(basename "$f" .md)"$'\n'"$(cat "$f")"
  done
fi
[ -n "$DIGESTS" ] || DIGESTS="(No background notes today. Rely on web research.)"
echo "notes: ${#DIGESTS} characters"
shopt -u patsub_replacement 2>/dev/null || true
PROMPT="${PROMPT//\{\{DIGESTS\}\}/$DIGESTS}"

# Optional local list of topics to leave out, one per line (never committed)
SKIP_FILE="$HOME/.southern-watch-skip"
if [ -s "$SKIP_FILE" ]; then
  PROMPT+=$'\n\n## Topics to leave out\n\nDo not cover or mention any of these:\n'"$(cat "$SKIP_FILE")"
fi

timeout 40m claude -p "$PROMPT" --permission-mode default \
  --allowedTools "WebSearch" "WebFetch" "Edit(data/**)" \
  --max-turns 80 \
  --output-format text </dev/null | tail -20
fi

python3 pi/validate.py "$OUT" "$DATE"
if [ -n "$LABEL" ]; then
  python3 -c "import json,sys;p=sys.argv[1];b=json.load(open(p));b['edition']=sys.argv[2];json.dump(b,open(p,'w'),indent=2,ensure_ascii=False)" "$OUT" "$LABEL"
fi
python3 build.py

git add -- "$OUT" docs
git -c user.name="Southern Watch" commit -q --only -m "Brief for $DATE${LABEL:+ ($LABEL)}" -- "$OUT" docs
git push -q
echo "=== published $(date)"
if command -v notify >/dev/null; then
  BLUF=$(python3 -c "import json,re;b=json.load(open('$OUT'));print(re.sub(r'\*\*','',b['bluf'][0]))")
  notify "Southern Watch $DATE${LABEL:+ - $LABEL}" "$BLUF" 3 newspaper || true
fi

# Keep 60 days of logs
find "$LOG_DIR" -name '*.log' -mtime +60 -delete

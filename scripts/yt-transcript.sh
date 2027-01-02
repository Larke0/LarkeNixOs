# Prints a YouTube video's transcript as plain text, without downloading the
# video. Packaged in home/yt-transcript.nix.

usage() {
  cat <<'USAGE'
yt-transcript <url or video id> [language]

Without a language: English subtitles if someone wrote them, otherwise the
automatic ones in the video's own language. Languages are codes like en or pt.
If YouTube blocks the request, it tries again with Zen's YouTube cookies.
USAGE
}

case "${1:-}" in
  -h | --help) usage; exit 0 ;;
  '') usage >&2; exit 2 ;;
esac
lang=${2:-}

# Only single videos, so a playlist or channel link can't start a bulk download
if [[ $1 =~ ^(https?://)?((www|m|music)\.)?youtube\.com/(watch\?(.*\&)?v=|shorts/|live/|embed/)([A-Za-z0-9_-]{11})([^A-Za-z0-9_-]|$) ]]; then
  id=${BASH_REMATCH[6]}
elif [[ $1 =~ ^(https?://)?youtu\.be/([A-Za-z0-9_-]{11})([^A-Za-z0-9_-]|$) ]]; then
  id=${BASH_REMATCH[2]}
elif [[ $1 =~ ^[A-Za-z0-9_-]{11}$ ]]; then
  id=$1
else
  echo "Not a YouTube video: $1" >&2
  exit 2
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# -4: YouTube over IPv6 can hang
ytdlp() {
  timeout 120 yt-dlp -4 --ignore-config --no-playlist --socket-timeout 15 "$@" 2>> "$tmp/log"
}

blocked() { grep -qE "not a bot|HTTP Error 429" "$tmp/log"; }

# Written subtitles come before automatic ones. "-orig" marks the automatic ones
# in the language spoken, the others are machine translations of those.
pick_language() {
  jq -r --arg lang "$lang" '
    ((.subtitles // {}) | keys_unsorted - ["live_chat"]) as $written
    | ((.automatic_captions // {}) | keys_unsorted) as $auto
    | def of($l): select(. == $l or startswith($l + "-"));
    if $lang != "" then
      [($written[] | select(. == $lang)), ($written[] | of($lang)),
       ($auto[] | select(. == $lang + "-orig")), ($auto[] | select(. == $lang))]
    else
      [($written[] | of("en")), ($auto[] | select(endswith("-orig"))),
       $written[], ($auto[] | select(. == "en"))]
    end | first // empty' "$tmp/info.json"
}

# Returns 1 if something failed, 3 if the video has no subtitles to use
get() {
  local pick
  : > "$tmp/log"
  rm -f "$tmp"/sub.*
  ytdlp "$@" --skip-download -J -- "https://www.youtube.com/watch?v=$id" > "$tmp/info.json" || return 1
  pick=$(pick_language) || return 1
  if [ -z "$pick" ]; then
    if blocked; then return 1; fi
    return 3
  fi
  ytdlp "$@" --load-info-json "$tmp/info.json" --skip-download --write-subs --write-auto-subs \
    --sub-langs "$pick" --sub-format json3 -o "$tmp/sub" > /dev/null || return 1
  [ -s "$tmp/sub.$pick.json3" ] || return 1
  mv "$tmp/sub.$pick.json3" "$tmp/transcript.json"
  echo "$pick" > "$tmp/language"
}

status=0
get || status=$?

if [ "$status" = 1 ] && blocked; then
  # The most recently used Zen profile
  cookies=$(find "$HOME/.config/zen" "$HOME/.zen" -maxdepth 2 -name cookies.sqlite -printf '%T@ %p\n' 2> /dev/null \
    | sort -rn | head -n 1 | cut -d' ' -f2-) || true
  if [ -n "$cookies" ]; then
    echo "YouTube blocked the request, trying with Zen's cookies" >&2
    status=0
    get --cookies-from-browser "firefox:$(dirname "$cookies")" || status=$?
  fi
fi

case "$status" in
  0) ;;
  3)
    echo "This video has no ${lang:+$lang }subtitles" >&2
    exit 1
    ;;
  *)
    echo "Couldn't get the transcript:" >&2
    grep -E '^(ERROR|WARNING)' "$tmp/log" >&2 || tail -n 5 "$tmp/log" >&2
    exit 1
    ;;
esac

jq -r --arg language "$(cat "$tmp/language")" \
  '"\(.title // .id) (\(.channel // "unknown channel"), subtitles: \($language))\n"' "$tmp/info.json"
jq -r '.events[]? | [.segs[]?.utf8] | join("") | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "")
  | select(. != "")' "$tmp/transcript.json"

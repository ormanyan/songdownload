#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  songdownload — download songs from YouTube as high-quality audio
#
#  Usage:   songdownload links.txt
#  The .txt file holds YouTube links, one per line. Messy input is fine:
#  spaces, blank lines, Windows line endings, numbering, titles next to the
#  link, duplicates, tracking junk (?si=, &t=, &list=) are all handled.
# ─────────────────────────────────────────────────────────────────────────────

VERSION="1.0.0"
DEFAULT_OUTDIR="${SONGDOWNLOAD_DIR:-$HOME/Music/songdownload}"

# ── colours (off when not a terminal or NO_COLOR is set) ─────────────────────
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
  RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m' MAG=$'\e[35m' CYN=$'\e[36m'
  CLR=$'\r\e[K' TTY=1
else
  R='' B='' D='' RED='' GRN='' YEL='' BLU='' MAG='' CYN='' CLR='' TTY=0
fi

cols() { local c; c=$(tput cols 2>/dev/null) || c=80; [[ $c =~ ^[0-9]+$ ]] || c=80; ((c < 40)) && c=40; echo "$c"; }
COLS=$(cols)

info()  { printf '  %s➜%s %s\n' "$CYN" "$R" "$*"; }
ok()    { printf '  %s✔%s %s\n' "$GRN" "$R" "$*"; }
warn()  { printf '  %s!%s %s\n' "$YEL" "$R" "$*"; }
err()   { printf '  %s✘%s %s\n' "$RED" "$R" "$*" >&2; }
die()   { err "$@"; echo; exit 1; }

# Shorten a string to N display chars (adds …)
trunc() {
  local s=$1 n=$2
  if ((${#s} > n)); then printf '%s…' "${s:0:n-1}"; else printf '%s' "$s"; fi
}

banner() {
  printf '\n'
  printf '  %s%s╭──────────────────────────────────────────╮%s\n' "$B" "$MAG" "$R"
  printf '  %s%s│%s   %s♫  songdownload%s  %sv%-8s%s             %s%s│%s\n' "$B" "$MAG" "$R" "$B" "$R" "$D" "$VERSION" "$R" "$B" "$MAG" "$R"
  printf '  %s%s│%s   %sYouTube → audio, best quality%s          %s%s│%s\n' "$B" "$MAG" "$R" "$D" "$R" "$B" "$MAG" "$R"
  printf '  %s%s╰──────────────────────────────────────────╯%s\n\n' "$B" "$MAG" "$R"
}

usage() {
  banner
  cat <<EOF
  ${B}HOW TO USE${R}
    1. Make a text file (e.g. ${CYN}links.txt${R}) and paste YouTube links into it,
       one per line.
    2. Run:  ${GRN}songdownload links.txt${R}
    3. Your songs appear in ${CYN}${DEFAULT_OUTDIR/#$HOME/\~}${R}

  ${B}USAGE${R}
    songdownload [options] <file.txt | link> [more files or links...]

  ${B}OPTIONS${R}
    -o, --out DIR     Save songs into DIR instead of the default folder
    -c, --check       Only show which links were found, don't download
    -b, --best        Keep the original YouTube audio (opus/m4a, no re-encode)
                      instead of converting to MP3 320 kbps
    -u, --update      Update yt-dlp (fixes most "it stopped working" problems)
    -h, --help        Show this help
    -v, --version     Show version

  ${B}EXAMPLES${R}
    songdownload links.txt
    songdownload "my songs.txt" -o ~/Desktop/party
    songdownload https://youtu.be/dQw4w9WgXcQ
    songdownload                 ${D}(uses links.txt / songs.txt in this folder)${R}

  ${B}THE TEXT FILE CAN LOOK LIKE THIS${R} ${D}(all of it works)${R}
    ${D}https://www.youtube.com/watch?v=dQw4w9WgXcQ
       youtu.be/dQw4w9WgXcQ?si=xyz        <- spaces & tracking junk are fine
    1. My favourite song - https://youtu.be/dQw4w9WgXcQ
    # lines starting with # are ignored${R}

EOF
}

# ── yt-dlp helpers ───────────────────────────────────────────────────────────
JS_ARGS=()
setup_js_runtime() {
  # YouTube needs a JavaScript runtime. yt-dlp uses deno by default;
  # fall back to node/bun if that is what's installed.
  if command -v deno >/dev/null 2>&1; then return; fi
  if command -v node >/dev/null 2>&1; then JS_ARGS=(--js-runtimes node); return; fi
  if command -v bun  >/dev/null 2>&1; then JS_ARGS=(--js-runtimes bun);  return; fi
  warn "No JavaScript runtime (deno) found — some YouTube videos may fail."
  warn "Run ${B}install.sh${R} again to fix this."
}

update_ytdlp() {
  local p; p=$(command -v yt-dlp) || die "yt-dlp is not installed. Run install.sh first."
  info "Updating yt-dlp (${D}$p${R})"
  if command -v pacman >/dev/null 2>&1 && pacman -Qoq "$p" >/dev/null 2>&1; then
    info "yt-dlp comes from your system packages → running a system update"
    sudo pacman -Syu --needed yt-dlp
  elif command -v dpkg >/dev/null 2>&1 && dpkg -S "$p" >/dev/null 2>&1; then
    warn "This yt-dlp comes from apt and is usually outdated."
    warn "Run ${B}install.sh${R} — it installs a fresh copy that updates itself."
    return 1
  elif command -v brew >/dev/null 2>&1 && [[ $p == "$(brew --prefix 2>/dev/null)"* ]]; then
    brew upgrade yt-dlp
  elif [[ -w $p ]]; then
    yt-dlp -U || python3 -m pip install -U --user "yt-dlp[default]"
  else
    sudo yt-dlp -U
  fi
  ok "yt-dlp is now version $(yt-dlp --version)"
}

# ── input cleaning ───────────────────────────────────────────────────────────
# Strip spaces, quotes and other junk around a string.
clean_token() {
  local s=$1
  s=${s//$'\r'/}; s=${s//$'\t'/ }
  s=${s//$'\xEF\xBB\xBF'/}                 # UTF-8 BOM
  s=${s//$'\xE2\x80\x8B'/}                 # zero-width space
  s=${s//$'\xC2\xA0'/ }                    # non-breaking space
  s="${s#"${s%%[![:space:]]*}"}"           # trim left
  s="${s%"${s##*[![:space:]]}"}"           # trim right
  # surrounding quotes / brackets, possibly several layers
  while [[ $s == [\"\'\`\<\(\[\{]* ]]; do s=${s:1}; done
  while [[ $s == *[\"\'\`\>\)\]\}\,\;.\!] ]]; do s=${s%?}; done
  s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# Turn a file argument the user typed into a real path, forgivingly.
resolve_file() {
  local a; a=$(clean_token "$1")
  [[ $a == "~"* ]] && a="$HOME${a:1}"
  if [[ -f $a ]]; then printf '%s' "$a"; return 0; fi
  if [[ -d $a ]]; then
    local f=() x
    for x in "$a"/*.txt "$a"/*.TXT; do [[ -f $x ]] && f+=("$x"); done
    ((${#f[@]})) && { printf '%s\n' "${f[@]}"; return 0; }
    return 1
  fi
  local try
  for try in "$a.txt" "$a.TXT" "${a% }" "$(echo "$a" | tr -s ' ')"; do
    [[ -f $try ]] && { printf '%s' "$try"; return 0; }
  done
  # case-insensitive match in that folder
  local dir base
  dir=$(dirname -- "$a"); base=$(basename -- "$a")
  if [[ -d $dir ]]; then
    local m
    m=$(find "$dir" -maxdepth 1 -type f \( -iname "$base" -o -iname "$base.txt" \) -print -quit 2>/dev/null)
    [[ -n $m ]] && { printf '%s' "$m"; return 0; }
  fi
  return 1
}

# Read a text file as UTF-8 with \n endings no matter where it came from.
read_text() {
  local src=$1 bom
  bom=$(head -c2 -- "$src" | od -An -tx1 | tr -d ' \n')
  if [[ $bom == fffe || $bom == feff ]] && command -v iconv >/dev/null; then
    iconv -f UTF-16 -t UTF-8 -- "$src" 2>/dev/null | tr '\r' '\n'
  else
    tr '\r' '\n' < "$src"
  fi
  echo
}

# Results of parsing
declare -a ITEMS=()        # "kind|key|url|original"
declare -A SEEN=()
DUPES=0
declare -a IGNORED=()

add_item() { # kind key url original
  if [[ -n ${SEEN[$2]:-} ]]; then ((DUPES++)); return; fi
  SEEN[$2]=1
  ITEMS+=("$1|$2|$3|$4")
}

ID_RE='[A-Za-z0-9_-]{11}'

# Pull every link out of one token. Returns 0 if something was found.
parse_token() {
  local t orig=$2 found=1
  t=$(clean_token "$1")
  [[ -z $t ]] && return 1
  shopt -s nocasematch
  if [[ $t =~ (youtube\.com|youtube-nocookie\.com|youtu\.be) ]]; then
    if [[ $t =~ youtu\.be/($ID_RE) ]] \
    || [[ $t =~ /(shorts|embed|live|v|e)/($ID_RE) ]] \
    || [[ $t =~ [?\&#]v=($ID_RE) ]]; then
      local id=${BASH_REMATCH[-1]}
      add_item video "$id" "https://www.youtube.com/watch?v=$id" "$orig"; found=0
    elif [[ $t =~ [?\&]list=([A-Za-z0-9_-]+) ]]; then
      local pl=${BASH_REMATCH[1]}
      add_item playlist "pl:$pl" "https://www.youtube.com/playlist?list=$pl" "$orig"; found=0
    elif [[ $t =~ youtube\.com/(@[^/?#]+|channel/[^/?#]+|c/[^/?#]+) ]]; then
      IGNORED+=("$orig   ${D}(that's a channel, not a song)${R}"); found=0
    fi
  elif [[ $t =~ ^(https?://)[^[:space:]]+\.[a-z]{2,} ]]; then
    # Not YouTube, but yt-dlp supports lots of sites (SoundCloud, Bandcamp…)
    add_item other "$t" "$t" "$orig"; found=0
  fi
  shopt -u nocasematch
  return $found
}

parse_line() {
  local raw=$1 line
  line=$(clean_token "$raw")
  [[ -z $line || $line == \#* || $line == //* ]] && return
  local orig; orig=$(trunc "$line" 70)

  # split concatenated links ("...xyzhttps://...") and normal whitespace
  local spaced=${line//http/ http}
  local tok any=1
  for tok in $spaced; do
    parse_token "$tok" "$orig" && any=0
  done
  ((any == 0)) && return

  # nothing found: maybe the link has spaces inside it ("youtu.be/ abc…")
  local squashed=${line//[[:space:]]/}
  parse_token "$squashed" "$orig" && return

  # a bare video id on its own line
  if [[ $squashed =~ ^$ID_RE$ && $line != *" "* ]]; then
    add_item video "$squashed" "https://www.youtube.com/watch?v=$squashed" "$orig"
    return
  fi
  # "www.youtube.com/..." without https and with a weird char — last attempt
  IGNORED+=("$orig")
}

# ── download one item ────────────────────────────────────────────────────────
draw_bar() { # percent
  local p=$1 w=24 f
  ((p > 100)) && p=100; ((p < 0)) && p=0
  f=$((p * w / 100))
  local bar="" i
  for ((i = 0; i < f; i++)); do bar+="█"; done
  for ((i = f; i < w; i++)); do bar+="░"; done
  printf '%s%s%s' "$CYN" "$bar" "$R"
}

human_bytes() {
  local b=${1%.*}
  [[ $b =~ ^[0-9]+$ ]] || { printf '?'; return; }
  if ((b >= 1048576)); then printf '%d.%d MB' $((b / 1048576)) $((b % 1048576 * 10 / 1048576))
  elif ((b >= 1024)); then printf '%d KB' $((b / 1024))
  else printf '%d B' "$b"; fi
}

LAST_ERROR=""
download_item() { # url kind  -> returns 0 ok, 1 fail ; prints progress
  local url=$1 kind=$2
  local errf; errf=$(mktemp)
  local fmt_args
  if ((BEST)); then
    fmt_args=(-f "bestaudio/best" -x --audio-format best)
  else
    fmt_args=(-f "bestaudio/best" -x --audio-format mp3 --audio-quality 320K)
  fi
  local thumb_args=(--embed-thumbnail --convert-thumbnails jpg)
  ((NO_THUMB)) && thumb_args=(--no-embed-thumbnail)
  local pl_args=(--no-playlist)
  [[ $kind == playlist ]] && pl_args=(--yes-playlist)

  local nfiles=0 title=""
  local tw=$((COLS - 46)); ((tw < 20)) && tw=20

  yt-dlp "${fmt_args[@]}" "${pl_args[@]}" "${JS_ARGS[@]}" \
      "${thumb_args[@]}" \
      --embed-metadata \
      --windows-filenames --trim-filenames 180 \
      -o "$OUTDIR/%(title)s.%(ext)s" \
      --download-archive "$ARCHIVE" \
      --retries 10 --fragment-retries 10 --concurrent-fragments 4 \
      --no-warnings --newline --progress --no-simulate --quiet \
      --print "before_dl:@@TITLE %(title)s" \
      --print "after_move:@@DONE %(filepath)s" \
      --progress-template "download:@@PROG %(progress.status)s %(progress.downloaded_bytes)s %(progress.total_bytes,progress.total_bytes_estimate)s %(progress.speed)s %(progress.eta)s" \
      -- "$url" 2>"$errf" |
  while IFS= read -r l; do
    case $l in
      "@@TITLE "*)
        title=${l#@@TITLE }
        ((TTY)) || printf '      %s♪%s %s\n' "$MAG" "$R" "$title"
        [[ $kind == playlist ]] && ((TTY)) && printf '%s      %s♪%s %s\n' "$CLR" "$MAG" "$R" "$(trunc "$title" "$((COLS - 10))")"
        ;;
      "@@PROG "*)
        ((TTY)) || continue
        read -r _ st dl total speed eta <<<"${l#@@PROG }"
        local pct=0 d=${dl%.*} t=${total%.*}
        [[ $d =~ ^[0-9]+$ && $t =~ ^[0-9]+$ ]] && ((t > 0)) && pct=$((d * 100 / t))
        local sp="" et=""
        [[ ${speed%.*} =~ ^[0-9]+$ ]] && ((${speed%.*} > 0)) && sp="$(human_bytes "$speed")/s"
        [[ ${eta%.*} =~ ^[0-9]+$ ]] && et="${eta%.*}s left"
        if [[ $st == finished ]]; then
          printf '%s      %s⟳ converting…%s %s' "$CLR" "$YEL" "$R" "$(trunc "$title" "$tw")"
        else
          printf '%s      %s %3d%% %s%-11s %-9s%s %s' "$CLR" "$(draw_bar "$pct")" "$pct" "$D" "$sp" "$et" "$R" "$(trunc "$title" "$((tw - 12))")"
        fi
        ;;
      "@@DONE "*)
        local fp=${l#@@DONE }
        ((TTY)) && printf '%s' "$CLR"
        printf '      %s✔%s %s %s(%s)%s\n' "$GRN" "$R" "$(basename -- "$fp")" "$D" "$(human_bytes "$(stat -c%s -- "$fp" 2>/dev/null || echo 0)")" "$R"
        echo "$fp" >>"$DONE_LOG"
        ;;
    esac
  done
  local rc=${PIPESTATUS[0]}
  ((TTY)) && printf '%s' "$CLR"

  LAST_ERROR=$(grep -m1 -E '^ERROR' "$errf" | sed -E 's/^ERROR: *(\[[^]]*\] *)?([A-Za-z0-9_-]{11}: *)?//')
  [[ -z $LAST_ERROR ]] && LAST_ERROR=$(grep -v '^\s*$' "$errf" | tail -n1)
  rm -f "$errf"
  return "$rc"
}

friendly_error() {
  local e=$1
  shopt -s nocasematch
  case $e in
    *"Video unavailable"*|*"video is not available"*|*"has been removed"*|*"private video"*)
      echo "This video is unavailable, private or deleted." ;;
    *"Sign in to confirm your age"*|*"age"*restrict*)
      echo "Age-restricted video — YouTube requires sign-in." ;;
    *"Sign in to confirm you"*bot*)
      echo "YouTube thinks we're a bot. Wait a bit, or run: songdownload --update" ;;
    *"Unable to download"*|*"timed out"*|*"Network is unreachable"*|*"getaddrinfo"*|*"Connection"*)
      echo "Network problem — check your internet and try again." ;;
    *"Requested format is not available"*|*"nsig"*|*"signature"*|*"Unable to extract"*)
      echo "YouTube changed something. Run: songdownload --update" ;;
    *"No space left"*)
      echo "Your disk is full." ;;
    "") echo "Unknown error." ;;
    *) echo "$e" ;;
  esac
  shopt -u nocasematch
}

# ── main ─────────────────────────────────────────────────────────────────────
OUTDIR="$DEFAULT_OUTDIR"
BEST=0
CHECK=0
NO_THUMB=0
INPUTS=()

while (($#)); do
  arg=$(clean_token "$1")
  case $arg in
    -h|--help|help|-help) usage; exit 0 ;;
    -v|--version|version)    echo "songdownload $VERSION"; exit 0 ;;
    -u|--update|update)      update_ytdlp; exit $? ;;
    -b|--best|--original)    BEST=1 ;;
    -o|--out|--output|-d|--dir)
      shift; [[ $# -gt 0 ]] || die "${B}$arg${R} needs a folder, e.g.  -o ~/Music"
      OUTDIR=$(clean_token "$1") ;;
    --out=*|--output=*)      OUTDIR=$(clean_token "${arg#*=}") ;;
    --mp3)                   BEST=0 ;;
    -c|--check|-n|--dry-run) CHECK=1 ;;
    "")                      ;;
    -*)                      warn "Unknown option ${B}$arg${R} — ignoring it (see songdownload --help)" ;;
    *)                       INPUTS+=("$1") ;;
  esac
  shift
done
[[ $OUTDIR == "~"* ]] && OUTDIR="$HOME${OUTDIR:1}"

banner

# dependencies
missing=()
command -v yt-dlp >/dev/null 2>&1 || missing+=(yt-dlp)
command -v ffmpeg >/dev/null 2>&1 || missing+=(ffmpeg)
if ((${#missing[@]})); then
  err "Missing: ${B}${missing[*]}${R}"
  die "Run ${B}./install.sh${R} from the songdownload folder to set everything up."
fi
setup_js_runtime

# no input given → look for a sensible default file
if ((${#INPUTS[@]} == 0)); then
  for f in links.txt songs.txt Links.txt Songs.txt link.txt song.txt urls.txt; do
    [[ -f $f ]] && { INPUTS=("$f"); info "No file given — using ${B}$f${R} from this folder"; break; }
  done
  if ((${#INPUTS[@]} == 0)); then
    err "Tell me which file has your links, like this:"
    printf '\n      %ssongdownload links.txt%s\n\n' "$GRN" "$R"
    printf '    (run %ssongdownload --help%s for more)\n\n' "$B" "$R"
    exit 1
  fi
fi

# read every input (file, folder, or a link typed directly)
nfiles=0
notfound=0
for inp in "${INPUTS[@]}"; do
  c=$(clean_token "$inp")
  shopt -s nocasematch
  if [[ $c =~ ^(https?://|www\.|m\.|music\.)?[a-z0-9.-]*(youtube\.com|youtu\.be)/ ]]; then
    shopt -u nocasematch; parse_line "$c"; continue
  fi
  shopt -u nocasematch
  if ! paths=$(resolve_file "$inp"); then
    err "Can't find the file ${B}$c${R}"
    printf '    Current folder: %s%s%s\n' "$D" "$PWD" "$R"
    txts=$(find . -maxdepth 1 -iname '*.txt' -printf '%f\n' 2>/dev/null | head -5)
    [[ -n $txts ]] && printf '    Text files here: %s%s%s\n' "$CYN" "$(echo "$txts" | paste -sd, | sed 's/,/, /g')" "$R"
    echo; ((notfound++)); continue
  fi
  while IFS= read -r p; do
    [[ -z $p ]] && continue
    ((nfiles++))
    if file -b --mime-type -- "$p" 2>/dev/null | grep -qvE '^(text/|inode/x-empty|application/(json|octet-stream|csv))'; then
      warn "${B}$(basename -- "$p")${R} doesn't look like a text file — trying anyway"
    fi
    info "Reading ${B}$p${R}"
    while IFS= read -r line; do parse_line "$line"; done < <(read_text "$p")
  done <<<"$paths"
done

if ((${#IGNORED[@]})); then
  warn "Ignored ${#IGNORED[@]} line(s) that don't contain a YouTube link:"
  for l in "${IGNORED[@]:0:8}"; do printf '      %s· %s%s\n' "$D" "$l" "$R"; done
  ((${#IGNORED[@]} > 8)) && printf '      %s… and %d more%s\n' "$D" $((${#IGNORED[@]} - 8)) "$R"
fi
((DUPES)) && info "Skipped ${B}$DUPES${R} duplicate link(s)"

TOTAL=${#ITEMS[@]}
if ((TOTAL == 0)); then
  ((notfound)) && exit 1
  echo
  die "No YouTube links found. Put one link per line in your .txt file."
fi

if ((CHECK)); then
  echo
  printf '  %sFound %d song(s):%s\n' "$B" "$TOTAL" "$R"
  for item in "${ITEMS[@]}"; do
    IFS='|' read -r kind key url orig <<<"$item"
    printf '    %s✔%s %-45s %s%s%s\n' "$GRN" "$R" "$url" "$D" "$( [[ $kind == playlist ]] && echo "(whole playlist)")" "$R"
  done
  printf '\n  Looks good? Run it again without %s--check%s to download.\n\n' "$B" "$R"
  exit 0
fi

mkdir -p -- "$OUTDIR" 2>/dev/null || die "Can't create folder ${B}$OUTDIR${R}"
[[ -w $OUTDIR ]] || die "Can't write into ${B}$OUTDIR${R}"
ARCHIVE="$OUTDIR/.downloaded.txt"; ((BEST)) && ARCHIVE="$OUTDIR/.downloaded-original.txt"
DONE_LOG=$(mktemp)
FAILED_FILE="$OUTDIR/failed_links.txt"

echo
printf '  %s%d song(s)%s to download  →  %s%s%s\n' "$B" "$TOTAL" "$R" "$CYN" "${OUTDIR/#$HOME/\~}" "$R"
if ((BEST)); then
  printf '  Format: %soriginal YouTube audio (no re-encode)%s\n' "$B" "$R"
else
  printf '  Format: %sMP3 320 kbps%s + cover art + tags\n' "$B" "$R"
fi
printf '  %s%s%s\n' "$D" "$(printf '─%.0s' $(seq 1 $((COLS > 72 ? 70 : COLS - 4))))" "$R"

INTERRUPTED=0
trap 'INTERRUPTED=1' INT

n_ok=0 n_skip=0 n_fail=0
declare -a FAILED=()
i=0
for item in "${ITEMS[@]}"; do
  ((INTERRUPTED)) && break
  ((i++))
  IFS='|' read -r kind key url orig <<<"$item"
  label=$orig
  [[ $kind == playlist ]] && label="Playlist: $orig"
  printf '\n  %s[%d/%d]%s %s%s%s\n' "$BLU$B" "$i" "$TOTAL" "$R" "$D" "$(trunc "$label" $((COLS - 14)))" "$R"

  if [[ $kind == video ]] && grep -qx "youtube $key" "$ARCHIVE" 2>/dev/null; then
    printf '      %s↷ already downloaded — skipping%s\n' "$YEL" "$R"
    ((n_skip++)); continue
  fi

  before=$(wc -l <"$DONE_LOG")
  NO_THUMB=0
  download_item "$url" "$kind"; rc=$?
  if ((rc != 0 && !INTERRUPTED)) && [[ $LAST_ERROR =~ mutagen|AtomicParsley|[Tt]humbnail ]]; then
    # cover art couldn't be embedded in this format — keep the song anyway
    printf '      %s! cover art not supported here, saving without it%s\n' "$YEL" "$R"
    NO_THUMB=1
    download_item "$url" "$kind"; rc=$?
    if ((rc == 0)); then
      last=$(tail -n1 "$DONE_LOG")
      [[ -n $last ]] && rm -f -- "${last%.*}.jpg" "${last%.*}.webp"
    fi
  fi
  if ((rc == 0)); then
    after=$(wc -l <"$DONE_LOG")
    if ((after == before)); then
      printf '      %s↷ already downloaded — skipping%s\n' "$YEL" "$R"
      ((n_skip++))
    else
      ((n_ok++))
    fi
  else
    ((INTERRUPTED)) && { printf '      %s■ stopped%s\n' "$YEL" "$R"; break; }
    printf '      %s✘ failed:%s %s\n' "$RED" "$R" "$(friendly_error "$LAST_ERROR")"
    FAILED+=("$url")
    ((n_fail++))
  fi
done
trap - INT

files_made=$(wc -l <"$DONE_LOG"); rm -f "$DONE_LOG"
n_left=$((TOTAL - n_ok - n_skip - n_fail))

# ── summary ──────────────────────────────────────────────────────────────────
echo
printf '  %s╭─ Summary ──────────────────────────────────╮%s\n' "$B" "$R"
printf '  %s│%s  %s✔ Downloaded%s        %-23s%s│%s\n' "$B" "$R" "$GRN" "$R" "$n_ok" "$B" "$R"
((files_made != n_ok)) && printf '  %s│%s    %sfiles created%s     %-23s%s│%s\n' "$B" "$R" "$D" "$R" "$files_made" "$B" "$R"
printf '  %s│%s  %s↷ Already had%s       %-23s%s│%s\n' "$B" "$R" "$YEL" "$R" "$n_skip" "$B" "$R"
printf '  %s│%s  %s✘ Failed%s            %-23s%s│%s\n' "$B" "$R" "$RED" "$R" "$n_fail" "$B" "$R"
((n_left > 0)) && printf '  %s│%s  %s■ Not finished%s      %-23s%s│%s\n' "$B" "$R" "$D" "$R" "$n_left" "$B" "$R"
printf '  %s╰────────────────────────────────────────────╯%s\n' "$B" "$R"
printf '  Saved in: %s%s%s\n' "$CYN" "$OUTDIR" "$R"

if ((n_fail)); then
  printf '%s\n' "${FAILED[@]}" >"$FAILED_FILE"
  echo
  warn "Failed links saved to ${B}$FAILED_FILE${R}"
  printf '    Retry them with:  %ssongdownload "%s"%s\n' "$GRN" "${FAILED_FILE/#$HOME/\~}" "$R"
  if ((n_fail * 2 >= TOTAL - n_skip && n_fail >= 2)); then
    printf '    Lots of failures? Try updating first:  %ssongdownload --update%s\n' "$GRN" "$R"
  fi
else
  rm -f "$FAILED_FILE"
fi
((INTERRUPTED)) && { echo; warn "Stopped by you (Ctrl+C). Run the same command again to continue."; echo; exit 130; }
echo
((n_fail == 0))

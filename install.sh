#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  songdownload installer
#    ./install.sh              install / update everything
#    ./install.sh --uninstall  remove the songdownload command
# ─────────────────────────────────────────────────────────────────────────────

# Started with "sh install.sh"? Switch to bash.
if [ -z "${BASH_VERSION:-}" ]; then exec bash "$0" "$@"; fi

set -u
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SRC="$SCRIPT_DIR/songdownload.sh"
ORIGINAL_PATH=$PATH

# Started with sudo? Install for the real user instead (packages still use sudo).
if [[ $EUID -eq 0 && -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then
  echo "  (no need for sudo — installing for user $SUDO_USER, I'll ask for the password when needed)"
  exec sudo -u "$SUDO_USER" -H bash "$0" "$@"
fi

BIN="$HOME/.local/bin"
TARGET="$BIN/songdownload"

if [[ -t 1 ]]; then
  R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' CYN=$'\e[36m' MAG=$'\e[35m'
else
  R='' B='' D='' RED='' GRN='' YEL='' CYN='' MAG=''
fi
step() { printf '\n%s%s▶ %s%s\n' "$B" "$CYN" "$*" "$R"; }
ok()   { printf '  %s✔%s %s\n' "$GRN" "$R" "$*"; }
warn() { printf '  %s!%s %s\n' "$YEL" "$R" "$*"; }
die()  { printf '\n  %s✘ %s%s\n\n' "$RED" "$*" "$R" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

printf '\n  %s%s╭────────────────────────────────────╮%s\n' "$B" "$MAG" "$R"
printf '  %s%s│%s   ♫  %ssongdownload installer%s        %s%s│%s\n' "$B" "$MAG" "$R" "$B" "$R" "$B" "$MAG" "$R"
printf '  %s%s╰────────────────────────────────────╯%s\n' "$B" "$MAG" "$R"

# ── uninstall ────────────────────────────────────────────────────────────────
if [[ ${1:-} == --uninstall || ${1:-} == uninstall ]]; then
  rm -f -- "$TARGET" && ok "Removed $TARGET"
  printf '  %syt-dlp, ffmpeg and your downloaded music were left alone.%s\n\n' "$D" "$R"
  exit 0
fi

[[ -f $SRC ]] || die "songdownload.sh not found next to install.sh (looked in $SCRIPT_DIR)"

OS=$(uname -s); ARCH=$(uname -m)
SUDO=""
if [[ $EUID -ne 0 ]]; then
  if have sudo; then SUDO="sudo"; elif have doas; then SUDO="doas"; fi
fi

# ── 1. system packages ───────────────────────────────────────────────────────
step "Installing required programs (you may be asked for your password)"

PM=""
for p in pacman apt-get dnf zypper apk brew; do have "$p" && { PM=$p; break; }; done
[[ $OS == Darwin ]] && have brew && PM=brew

YTDLP_FROM_PM=0
case $PM in
  pacman)
    # Arch / Garuda / Manjaro / EndeavourOS — repo yt-dlp is always current
    $SUDO pacman -S --needed --noconfirm yt-dlp ffmpeg deno python-mutagen curl \
      || die "pacman failed. If it says the database is locked, close other updaters and retry."
    YTDLP_FROM_PM=1 ;;
  apt-get)
    # Debian / Ubuntu / Mint / Pop!_OS — apt's yt-dlp is too old, we fetch it ourselves
    export DEBIAN_FRONTEND=noninteractive
    $SUDO apt-get update -qq || warn "apt update had problems — continuing"
    $SUDO apt-get install -y ffmpeg curl ca-certificates unzip python3 \
      || die "apt-get install failed."
    ;;
  dnf)
    $SUDO dnf install -y ffmpeg curl unzip python3 \
      || $SUDO dnf install -y ffmpeg-free curl unzip python3 \
      || die "dnf install failed (on Fedora you may need RPM Fusion for ffmpeg)."
    ;;
  zypper)
    $SUDO zypper --non-interactive install ffmpeg curl unzip python3 \
      || $SUDO zypper --non-interactive install ffmpeg-7 curl unzip python3 \
      || die "zypper install failed."
    ;;
  apk)
    $SUDO apk add ffmpeg curl unzip python3 yt-dlp deno py3-mutagen \
      || $SUDO apk add ffmpeg curl unzip python3 yt-dlp \
      || die "apk add failed."
    YTDLP_FROM_PM=1 ;;
  brew)
    brew install yt-dlp ffmpeg deno || die "brew install failed."
    YTDLP_FROM_PM=1 ;;
  *)
    warn "Unknown package manager — please install ${B}ffmpeg${R} and ${B}curl${R} yourself."
    { have ffmpeg && have curl; } || die "ffmpeg and curl are required."
    ;;
esac
ok "ffmpeg $(ffmpeg -version 2>/dev/null | head -1 | awk '{print $3}')"

mkdir -p -- "$BIN" || die "Can't create $BIN"

# ── 2. yt-dlp (fresh standalone build when the distro one is stale) ─────────
step "Setting up yt-dlp"
if ((YTDLP_FROM_PM)) && have yt-dlp; then
  ok "yt-dlp $(yt-dlp --version) (from $PM)"
else
  case "$OS-$ARCH" in
    Linux-x86_64)              asset=yt-dlp_linux ;;
    Linux-aarch64|Linux-arm64) asset=yt-dlp_linux_aarch64 ;;
    Linux-armv7l)              asset=yt-dlp_linux_armv7l ;;
    Darwin-*)                  asset=yt-dlp_macos ;;
    *)                         asset=yt-dlp ;;   # plain version, needs python3
  esac
  url="https://github.com/yt-dlp/yt-dlp/releases/latest/download/$asset"
  tmp=$(mktemp)
  if curl -fL --retry 3 --progress-bar -o "$tmp" "$url"; then
    install -m 755 "$tmp" "$BIN/yt-dlp" && rm -f "$tmp"
    ok "yt-dlp $("$BIN/yt-dlp" --version) installed to $BIN/yt-dlp"
  else
    rm -f "$tmp"
    if have yt-dlp; then warn "Download failed — keeping existing yt-dlp $(yt-dlp --version)"
    else die "Couldn't download yt-dlp. Check your internet connection and run install.sh again."; fi
  fi
fi

# ── 3. JavaScript runtime (YouTube needs one) ────────────────────────────────
step "Checking JavaScript runtime (needed by YouTube)"
if have deno; then
  ok "deno $(deno --version 2>/dev/null | head -1 | awk '{print $2}')"
elif [[ -x $BIN/deno ]]; then
  ok "deno $("$BIN/deno" --version 2>/dev/null | head -1 | awk '{print $2}')"
elif [[ $OS == Linux ]]; then
  case $ARCH in
    x86_64)        dz=deno-x86_64-unknown-linux-gnu.zip ;;
    aarch64|arm64) dz=deno-aarch64-unknown-linux-gnu.zip ;;
    *)             dz="" ;;
  esac
  if [[ -n $dz ]] && have unzip; then
    tmpd=$(mktemp -d)
    if curl -fL --retry 3 --progress-bar -o "$tmpd/deno.zip" \
         "https://github.com/denoland/deno/releases/latest/download/$dz" \
       && unzip -oq "$tmpd/deno.zip" -d "$tmpd"; then
      install -m 755 "$tmpd/deno" "$BIN/deno" && ok "deno installed to $BIN/deno"
    else
      warn "Couldn't install deno — some videos may fail to download."
    fi
    rm -rf -- "$tmpd"
  elif have node; then
    ok "Using node $(node --version) instead"
  else
    warn "No JavaScript runtime available — some videos may fail to download."
  fi
fi

# ── 4. the songdownload command ──────────────────────────────────────────────
step "Installing the songdownload command"
install -m 755 "$SRC" "$TARGET" || die "Couldn't copy to $TARGET"
ok "Installed $TARGET"

# ── 5. make sure ~/.local/bin is on PATH (bash, zsh, fish) ───────────────────
step "Making sure the command can be found"
# shellcheck disable=SC2016  # $HOME/$PATH must stay literal in the rc file
line='export PATH="$HOME/.local/bin:$PATH"'
added=0
for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
  [[ $rc == *zshrc && ! -f $rc ]] && ! have zsh && continue
  if ! grep -qs '\.local/bin' "$rc"; then
    printf '\n# added by songdownload installer\n%s\n' "$line" >>"$rc"
    ok "Added ~/.local/bin to PATH in ${rc/#$HOME/\~}"; added=1
  fi
done
if have fish; then
  # shellcheck disable=SC2016  # these are fish variables
  if ! fish -c 'contains -- $HOME/.local/bin $PATH' 2>/dev/null; then
    # shellcheck disable=SC2016
    fish -c 'fish_add_path -U $HOME/.local/bin' 2>/dev/null && { ok "Added ~/.local/bin to PATH in fish"; added=1; }
  fi
fi
((added)) || ok "PATH already set up"

# ── 6. self-check ────────────────────────────────────────────────────────────
step "Checking everything works"
export PATH="$BIN:$PATH"
fail=0
for c in yt-dlp ffmpeg songdownload; do
  if have "$c"; then ok "$c"; else printf '  %s✘%s %s missing\n' "$RED" "$R" "$c"; fail=1; fi
done
((fail)) && die "Something is missing — see above."

printf '\n  %s%s🎉 All done!%s\n\n' "$B" "$GRN" "$R"
printf '  1. Put YouTube links in a text file, one per line (e.g. %slinks.txt%s)\n' "$CYN" "$R"
printf '  2. Run:   %s%ssongdownload links.txt%s\n' "$B" "$GRN" "$R"
printf '  3. Songs go to %s~/Music/songdownload%s\n\n' "$CYN" "$R"
case ":$ORIGINAL_PATH:" in
  *":$BIN:"*) ;;
  *) printf '  %sOpen a new terminal window first so the command is found.%s\n\n' "$YEL" "$R" ;;
esac
printf '  %sHelp: songdownload --help   ·   Update later: run ./install.sh again%s\n\n' "$D" "$R"

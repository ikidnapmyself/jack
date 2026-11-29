if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${JACK_FORMAT:-}" != json ]; then
  RED=$'\033[31m'
  GREEN=$'\033[32m'
  YELLOW=$'\033[33m'
  RESET=$'\033[0m'
else
  RED=''
  GREEN=''
  YELLOW=''
  RESET=''
fi

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

die_usage() {
  printf '%s\n' "$*" >&2
  exit 2
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

JACK_VERSION="0.1.0"
JACK_TUIN_VERSION="0.3.0"
JACK_TUIN_SHA256="aa377dc761811f1e99ee6115d22e1de407ec40379a6ee224aecee474e5608423"
JACK_TUIN_DEFAULT_FILE="$JACK_ROOT/lib/vendor/tuin.sh"
JACK_TUIN_FILE="${JACK_TUIN_FILE:-$JACK_TUIN_DEFAULT_FILE}"
JACK_TUIN_STATE="${JACK_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/jack}/tuin"
JACK_TUIN_ON=0

jack_tuin_state() {
  cat "$JACK_TUIN_STATE" 2>/dev/null
}

jack_tuin_set() {
  mkdir -p "$(dirname "$JACK_TUIN_STATE")" && printf '%s\n' "$1" > "$JACK_TUIN_STATE"
}

jack_sha256() {
  shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1 | grep . || sha256sum "$1" 2>/dev/null | cut -d' ' -f1
}

jack_tuin_load() {
  [ -z "${JACK_NO_TUIN:-}" ] || return 0
  [ "$(jack_tuin_state)" = on ] && [ -f "$JACK_TUIN_FILE" ] || return 0
  if [ "$JACK_TUIN_FILE" != "$JACK_TUIN_DEFAULT_FILE" ]; then
    if [ "$(id -u)" = 0 ]; then
      echo "warning: ignoring JACK_TUIN_FILE override while running as root" >&2
      return 0
    fi
  elif [ "$(jack_sha256 "$JACK_TUIN_FILE")" != "$JACK_TUIN_SHA256" ]; then
    echo "warning: tuin checksum mismatch, not loading $JACK_TUIN_FILE" >&2
    return 0
  fi
  # shellcheck source=/dev/null
  . "$JACK_TUIN_FILE" && JACK_TUIN_ON=1
  return 0
}

jack_tuin_install() {
  command -v curl >/dev/null 2>&1 || { echo "error: curl is needed to download tuin" >&2; return 1; }
  local tmp sum
  tmp="$(mktemp)" || return 1
  if ! curl -fsSL "https://raw.githubusercontent.com/ikidnapmyself/tuin/v$JACK_TUIN_VERSION/tuin.sh" -o "$tmp"; then
    rm -f "$tmp"
    echo "error: tuin download failed" >&2
    return 1
  fi
  sum="$(jack_sha256 "$tmp")"
  if [ "$sum" != "$JACK_TUIN_SHA256" ]; then
    rm -f "$tmp"
    echo "error: tuin checksum mismatch" >&2
    return 1
  fi
  mkdir -p "$(dirname "$JACK_TUIN_FILE")" && mv "$tmp" "$JACK_TUIN_FILE"
}

jack_tuin_offer() {
  [ -t 0 ] && [ -t 1 ] || return 0
  [ -z "$(jack_tuin_state)" ] || return 0
  if confirm "Enable the tuin UI (menus, spinners, prompts)? Downloads tuin v$JACK_TUIN_VERSION."; then
    if jack_tuin_install; then
      jack_tuin_set on
      jack_tuin_load
    fi
  else
    jack_tuin_set off
  fi
}

jack_spin() {
  local label="$1"
  shift
  if [ "$JACK_TUIN_ON" -eq 1 ]; then
    tuin_spin "$label" -- "$@"
  else
    "$@"
  fi
}

confirm() {
  local reply
  if [ "$JACK_TUIN_ON" -eq 1 ]; then
    tuin_confirm "$1" n
    return
  fi
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case "$reply" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

confirm_unless_yes() {
  [ "$2" -eq 1 ] && return 0
  confirm "$1" || { echo "aborted" >&2; return 1; }
}

parse_yes_only() {
  local usage="$1" arg
  shift
  ASSUME_YES=0
  for arg in "$@"; do
    case "$arg" in
      -y) ASSUME_YES=1 ;;
      *) die_usage "usage: $usage" ;;
    esac
  done
}

require_root() {
  [ "$(id -u)" -eq 0 ] || die "needs root, run: sudo jack $*"
}

validate_port() {
  case "$1" in
    ''|*[!0-9]*|0*|??????*) die_usage "invalid port: $1" ;;
  esac
  if [ "$1" -lt 1 ] || [ "$1" -gt 65535 ]; then
    die_usage "invalid port: $1"
  fi
}

ssh_keygen_for() {
  local theme="$1"
  shift
  { [ $# -ge 1 ] && [ $# -le 2 ] && [ -n "$1" ]; } || die_usage "usage: $(jack_usage "$theme" ssh-key)"
  require_cmd ssh-keygen
  local path="${2:-$HOME/.ssh/id_ed25519}"
  case "$path" in
    -*) die_usage "invalid path: $path" ;;
  esac
  [ ! -e "$path" ] || die "$path already exists"
  mkdir -p "$(dirname "$path")"
  [ -n "${2:-}" ] || chmod 700 "$HOME/.ssh"
  ssh-keygen -t ed25519 -C "$1" -f "$path"
  echo "public key: $path.pub"
}

jack_themes() {
  local file name
  for file in "$JACK_ROOT"/lib/*.sh; do
    name="$(basename "$file" .sh)"
    [ "$name" = core ] || echo "$name"
  done
}

jack_theme_visible() {
  local os
  os="$(sed -n 's/^JACK_OS="\(.*\)"$/\1/p' "$JACK_ROOT/lib/$1.sh" | head -n 1)"
  [ -z "$os" ] || [ "$os" = "${JACK_UNAME:-$(uname -s)}" ]
}

jack_visible_themes() {
  local name
  for name in $(jack_themes); do
    ! jack_theme_visible "$name" || echo "$name"
  done
}

jack_actions() {
  sed -n "s/^$1_\([a-z_]*\)()[[:space:]]*{.*/\1/p" "$JACK_ROOT/lib/$1.sh"
}

jack_meta() {
  sed -n "s/^JACK_$2_$3=\"\(.*\)\"\$/\1/p" "$JACK_ROOT/lib/$1.sh" | head -n 1
}

jack_usage() {
  local theme="$1" args
  args="$(jack_meta "$theme" USAGE "$(printf %s "$2" | tr - _)")"
  printf 'jack %s %s%s\n' "$theme" "$(printf %s "$2" | tr _ -)" "${args:+ $args}"
}

jack_desc() {
  sed -n 's/^JACK_DESC="\(.*\)"$/\1/p' "$JACK_ROOT/lib/$1.sh" | head -n 1
}

jack_print_actions() {
  local act
  for act in $(jack_actions "$1"); do
    printf '  %-18s %s\n' "$(printf %s "$act" | tr _ -)" "$(jack_meta "$1" DOC "$act")"
  done
}

_jack_json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

jack_json() {
  [ "${JACK_FORMAT:-}" = json ]
}

_jack_block() {
  local type="$1" key="$2" val="$3"
  printf '{"block":"%s","%s":%s}\n' "$type" "$key" "$(_jack_json_str "$val")"
}

jack_heading() {
  if jack_json; then _jack_block heading text "$1"; else printf '%s\n' "$1"; fi
}

jack_note() {
  if jack_json; then _jack_block note text "$1"; else printf '%s\n' "$1"; fi
}

jack_para() {
  if jack_json; then
    [ -z "$2" ] || _jack_block text text "$2"
  else
    printf '%s\n' "$2" | fold -s -w 76 | sed "s/^/$1/"
  fi
}

jack_gap() {
  jack_json || echo
}

jack_kv() {
  local label="${1%%:*}" width="${1#*:}" value="$2" tone="${3:-}" color=""
  if jack_json; then
    printf '{"block":"kv","label":%s,"value":%s,"tone":%s}\n' \
      "$(_jack_json_str "$label")" "$(_jack_json_str "$value")" "$(_jack_json_str "$tone")"
    return
  fi
  case "$tone" in
    ok) color="$GREEN" ;;
    warn) color="$YELLOW" ;;
    bad) color="$RED" ;;
  esac
  printf "%-${width}s %s\n" "$label" "${color:+$color}$value${color:+$RESET}"
}

JACK_TABLE_WIDTHS=""

jack_table() {
  local spec names="" sep="" header=()
  JACK_TABLE_WIDTHS=""
  for spec in "$@"; do
    case "$spec" in
      *:*) JACK_TABLE_WIDTHS="$JACK_TABLE_WIDTHS ${spec#*:}"; header+=("${spec%%:*}") ;;
      *) JACK_TABLE_WIDTHS="$JACK_TABLE_WIDTHS -"; header+=("$spec") ;;
    esac
    names="$names$sep$(_jack_json_str "${spec%%:*}")"
    sep=,
  done
  if jack_json; then
    printf '{"block":"table","columns":[%s]}\n' "$names"
  else
    _jack_text_row "${header[@]}"
  fi
}

_jack_text_row() {
  local w i=0 out=""
  local -a widths
  read -r -a widths <<< "$JACK_TABLE_WIDTHS"
  for w in "$@"; do
    if [ "${widths[$i]:--}" = - ]; then
      out="$out$w"
    else
      out="$out$(printf "%-${widths[$i]}s " "$w")"
    fi
    i=$((i + 1))
  done
  printf '%s\n' "$out"
}

jack_row() {
  local cell cells="" sep=""
  if jack_json; then
    for cell in "$@"; do
      cells="$cells$sep$(_jack_json_str "$cell")"
      sep=,
    done
    printf '{"block":"row","cells":[%s]}\n' "$cells"
  else
    _jack_text_row "$@"
  fi
}

_jack_json_args() {
  local usage="$1" tok sep="" confirm=false
  printf '"args":['
  set -f
  for tok in $usage; do
    case "$tok" in
      '[-y]') confirm=true ;;
      '[--'*']') tok="${tok#[}"; printf '%s{"name":%s,"kind":"flag","required":false}' "$sep" "$(_jack_json_str "${tok%]}")"; sep=, ;;
      '<'*'>') tok="${tok#<}"; printf '%s{"name":%s,"kind":"value","required":true}' "$sep" "$(_jack_json_str "${tok%>}")"; sep=, ;;
      '['*']') tok="${tok#[}"; printf '%s{"name":%s,"kind":"value","required":false}' "$sep" "$(_jack_json_str "${tok%]}")"; sep=, ;;
    esac
  done
  set +f
  printf '],"confirm":%s' "$confirm"
}

jack_json_meta() {
  local theme act tsep="" asep
  printf '{"version":%s,"themes":[' "$(_jack_json_str "$JACK_VERSION")"
  for theme in $(jack_visible_themes); do
    printf '%s{"name":%s,"desc":%s,"about":%s,"actions":[' "$tsep" \
      "$(_jack_json_str "$theme")" \
      "$(_jack_json_str "$(jack_desc "$theme")")" \
      "$(_jack_json_str "$(jack_about "$theme")")"
    asep=""
    for act in $(jack_actions "$theme"); do
      printf '%s{"name":%s,"doc":%s,"info":%s,"usage":%s,"picker":%s,' "$asep" \
        "$(_jack_json_str "$(printf %s "$act" | tr _ -)")" \
        "$(_jack_json_str "$(jack_meta "$theme" DOC "$act")")" \
        "$(_jack_json_str "$(jack_meta "$theme" INFO "$act")")" \
        "$(_jack_json_str "$(jack_meta "$theme" USAGE "$act")")" \
        "$(grep -q "^_${theme}_pick_${act}()" "$JACK_ROOT/lib/$theme.sh" && echo true || echo false)"
      _jack_json_args "$(jack_meta "$theme" USAGE "$act")"
      printf '}'
      asep=,
    done
    printf ']}'
    tsep=,
  done
  printf ']}\n'
}

_jack_candidate() {
  if [ "$JACK_COMPLETE_DESC" -eq 1 ]; then
    printf '%s:%s\n' "$1" "$2"
  else
    printf '%s\n' "$1"
  fi
}

jack_complete() {
  JACK_COMPLETE_DESC=0
  if [ "${1:-}" = --desc ]; then
    JACK_COMPLETE_DESC=1
    shift
  fi
  local name act
  case $# in
    0|1)
      for name in $(jack_visible_themes); do
        _jack_candidate "$name" "$(jack_desc "$name")"
      done
      _jack_candidate help "Show help"
      ;;
    2)
      case "$1" in
        ''|*[!a-z]*) return 0 ;;
      esac
      { [ "$1" != core ] && [ -f "$JACK_ROOT/lib/$1.sh" ]; } || return 0
      for act in $(jack_actions "$1"); do
        _jack_candidate "$(printf %s "$act" | tr _ -)" "$(jack_meta "$1" DOC "$act")"
      done
      _jack_candidate help "Show help"
      ;;
  esac
  return 0
}

jack_tuin_load

jack_about() {
  sed -n 's/^JACK_ABOUT="\(.*\)"$/\1/p' "$JACK_ROOT/lib/$1.sh" | head -n 1
}

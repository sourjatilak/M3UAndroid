#!/usr/bin/env bash
# Smoke-test an Xtream Codes provider the same way the app consumes it:
# player_api.php auth + catalogs, xmltv.php, get.php, and sample live/VOD/series playback URLs.
#
# Usage:
#   XTREAM_PASS=secret testing/bin/xtream-check.sh -s http://host:port -u user
#   testing/bin/xtream-check.sh -s http://host:port -u user -p secret
#   (if no password is given you are prompted; prefer env/prompt to keep it out of shell history)
#
# Options:
#   -s URL   server base URL (scheme://host[:port], no trailing path)
#   -u USER  username
#   -p PASS  password (or XTREAM_PASS env var)
#   -A UA    User-Agent (default: Chrome desktop UA, same as the app default)
#   -t SECS  per-request timeout (default 30; catalog downloads get 4x)
#   -k       keep downloaded responses (prints the temp dir)
#   -n       skip playback probes (no stream connections are opened)
#
# Exit code: 0 if no FAIL, 1 otherwise. Requires curl and jq.

set -u

UA='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36'
TIMEOUT=30
KEEP=0
PROBE=1
SERVER=""
USER_NAME=""
PASS="${XTREAM_PASS:-}"

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }

while getopts "s:u:p:A:t:knh" opt; do
    case "$opt" in
        s) SERVER="$OPTARG" ;;
        u) USER_NAME="$OPTARG" ;;
        p) PASS="$OPTARG" ;;
        A) UA="$OPTARG" ;;
        t) TIMEOUT="$OPTARG" ;;
        k) KEEP=1 ;;
        n) PROBE=0 ;;
        *) usage ;;
    esac
done

[ -n "$SERVER" ] && [ -n "$USER_NAME" ] || usage
for bin in curl jq; do
    command -v "$bin" >/dev/null 2>&1 || { echo "missing dependency: $bin" >&2; exit 2; }
done
if [ -z "$PASS" ]; then
    printf 'Password for %s: ' "$USER_NAME" >&2
    stty -echo 2>/dev/null; read -r PASS; stty echo 2>/dev/null; echo >&2
fi

SERVER="${SERVER%/}"
WORK="$(mktemp -d -t xtream-check)"
if [ "$KEEP" -eq 1 ]; then
    echo "responses kept in $WORK"
else
    trap 'rm -rf "$WORK"' EXIT
fi

if [ -t 1 ]; then
    RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; DIM=$'\033[2m'; RST=$'\033[0m'
else
    RED=""; GRN=""; YEL=""; DIM=""; RST=""
fi
FAILS=0
WARNS=0
pass() { printf '%s[PASS]%s %s\n' "$GRN" "$RST" "$*"; }
warn() { printf '%s[WARN]%s %s\n' "$YEL" "$RST" "$*"; WARNS=$((WARNS + 1)); }
fail() { printf '%s[FAIL]%s %s\n' "$RED" "$RST" "$*"; FAILS=$((FAILS + 1)); }
info() { printf '%s       %s%s\n' "$DIM" "$*" "$RST"; }

# Never print the password: mask it in anything derived from a URL.
mask() { sed "s#$(printf '%s' "$PASS" | sed 's/[][\.*^$#/]/\\&/g')#****#g"; }

# fetch NAME URL [TIMEOUT] -> $WORK/NAME.body, $WORK/NAME.meta ("http_code time_total size_download")
fetch() {
    curl -sS -L -A "$UA" --compressed --max-time "${3:-$TIMEOUT}" \
        -o "$WORK/$1.body" -w '%{http_code} %{time_total} %{size_download}' \
        "$2" >"$WORK/$1.meta" 2>"$WORK/$1.err" || true
}

meta_code() { awk '{print $1}' "$WORK/$1.meta" 2>/dev/null; }
meta_desc() { awk '{printf "HTTP %s, %.2fs, %.1f KB", $1, $2, $3/1024}' "$WORK/$1.meta" 2>/dev/null; }

API="$SERVER/player_api.php?username=$USER_NAME&password=$PASS"

echo "Server: $SERVER   User: $USER_NAME"
echo

# ---------- 1. Authentication (gates everything else) ----------
fetch auth "$API"
code="$(meta_code auth)"
if [ "$code" != "200" ]; then
    fail "auth: player_api.php -> $(meta_desc auth) $(mask <"$WORK/auth.err")"
    exit 1
fi
if ! jq -e . "$WORK/auth.body" >/dev/null 2>&1; then
    fail "auth: response is not JSON ($(head -c 120 "$WORK/auth.body" | tr '\n' ' '))"
    exit 1
fi
auth="$(jq -r '.user_info.auth // empty' "$WORK/auth.body")"
status="$(jq -r '.user_info.status // empty' "$WORK/auth.body")"
if [ "$auth" != "1" ]; then
    fail "auth: rejected (user_info.auth=${auth:-missing})"
    exit 1
fi
[ "$status" = "Active" ] && pass "auth: OK ($(meta_desc auth)), status=$status" \
    || warn "auth: accepted but status=${status:-missing}"

exp="$(jq -r '.user_info.exp_date // empty' "$WORK/auth.body")"
if [ -n "$exp" ] && [ "$exp" != "null" ]; then
    now="$(date +%s)"
    days=$(( (exp - now) / 86400 ))
    exp_h="$(date -r "$exp" '+%Y-%m-%d' 2>/dev/null || date -d "@$exp" '+%Y-%m-%d' 2>/dev/null)"
    if [ "$exp" -lt "$now" ]; then fail "account expired on $exp_h"
    elif [ "$days" -lt 7 ]; then warn "account expires in $days days ($exp_h)"
    else info "expires $exp_h ($days days)"; fi
else
    info "expires: never/unknown"
fi
active="$(jq -r '.user_info.active_cons // 0' "$WORK/auth.body")"
maxc="$(jq -r '.user_info.max_connections // 0' "$WORK/auth.body")"
info "connections: $active active / $maxc max"
if [ "$maxc" != "0" ] && [ "$active" -ge "$maxc" ] 2>/dev/null; then
    warn "all connections in use; playback probes may be refused"
fi
formats="$(jq -r '(.user_info.allowed_output_formats // []) | join(",")' "$WORK/auth.body")"
info "allowed_output_formats: ${formats:-none listed}"
info "server_info: $(jq -c '.server_info | {url, port, https_port, server_protocol, timezone}' "$WORK/auth.body" 2>/dev/null)"
echo

# ---------- 2. Catalogs, EPG and M3U in parallel ----------
BIG=$((TIMEOUT * 4))
fetch live_categories   "$API&action=get_live_categories"   &
fetch vod_categories    "$API&action=get_vod_categories"    &
fetch series_categories "$API&action=get_series_categories" &
fetch live_streams      "$API&action=get_live_streams" "$BIG" &
fetch vod_streams       "$API&action=get_vod_streams"  "$BIG" &
fetch series            "$API&action=get_series"       "$BIG" &
fetch xmltv   "$SERVER/xmltv.php?username=$USER_NAME&password=$PASS" "$BIG" &
fetch m3u     "$SERVER/get.php?username=$USER_NAME&password=$PASS&type=m3u_plus&output=ts" "$BIG" &
wait

check_list() { # name label
    local code n
    code="$(meta_code "$1")"
    if [ "$code" != "200" ]; then
        fail "$2: $(meta_desc "$1") $(mask <"$WORK/$1.err")"
        return
    fi
    n="$(jq 'if type == "array" then length elif type == "object" then (keys | length) else -1 end' "$WORK/$1.body" 2>/dev/null)"
    if [ -z "$n" ] || [ "$n" = "-1" ]; then
        fail "$2: not a JSON list ($(head -c 80 "$WORK/$1.body" | tr '\n' ' '))"
    elif [ "$n" = "0" ]; then
        warn "$2: empty ($(meta_desc "$1"))"
    else
        pass "$2: $n items ($(meta_desc "$1"))"
    fi
}
check_list live_categories   "live categories"
check_list vod_categories    "vod categories"
check_list series_categories "series categories"
check_list live_streams      "live streams"
check_list vod_streams       "vod streams"
check_list series            "series"

code="$(meta_code xmltv)"
if [ "$code" = "200" ] && grep -q '<tv' "$WORK/xmltv.body" 2>/dev/null; then
    ch="$(grep -c '<channel ' "$WORK/xmltv.body")"
    pg="$(grep -c '<programme ' "$WORK/xmltv.body")"
    if [ "$pg" -gt 0 ]; then pass "xmltv EPG: $ch channels, $pg programmes ($(meta_desc xmltv))"
    else warn "xmltv EPG: valid XML but 0 programmes ($(meta_desc xmltv))"; fi
else
    warn "xmltv EPG: $(meta_desc xmltv) $(mask <"$WORK/xmltv.err")"
fi

code="$(meta_code m3u)"
if [ "$code" = "200" ] && head -c 7 "$WORK/m3u.body" | grep -q '#EXTM3U'; then
    pass "get.php m3u_plus: $(grep -c '^#EXTINF' "$WORK/m3u.body") entries ($(meta_desc m3u))"
else
    warn "get.php m3u_plus: $(meta_desc m3u) (some panels disable it; app uses player_api.php)"
fi

# Cross-check: streams referencing unknown categories end up uncategorised in the app.
if [ "$(meta_code live_streams)" = "200" ] && [ "$(meta_code live_categories)" = "200" ]; then
    orphans="$(jq -n --slurpfile c "$WORK/live_categories.body" --slurpfile s "$WORK/live_streams.body" '
        ($c[0] | map(.category_id | tostring)) as $ids
        | [$s[0][] | select((.category_id | tostring) as $x | $ids | index($x) | not)] | length' 2>/dev/null)"
    [ -n "$orphans" ] && [ "$orphans" != "0" ] && warn "live streams with unknown category_id: $orphans"
fi
echo

# ---------- 3. Playback probes (sample one of each, in parallel) ----------
# probe NAME URL : reads the first 64 KB and records content signature.
probe() {
    curl -sS -L -A "$UA" --max-time "$TIMEOUT" -r 0-65535 \
        -o "$WORK/$1.body" -w '%{http_code} %{time_total} %{size_download} %{content_type}' \
        "$2" >"$WORK/$1.meta" 2>"$WORK/$1.err" || true
}
judge_probe() { # name label
    local code bytes ctype first
    code="$(awk '{print $1}' "$WORK/$1.meta" 2>/dev/null)"
    bytes="$(awk '{print $3}' "$WORK/$1.meta" 2>/dev/null)"
    ctype="$(awk '{print $4}' "$WORK/$1.meta" 2>/dev/null)"
    if [ "$code" != "200" ] && [ "$code" != "206" ]; then
        fail "$2: $(meta_desc "$1") $(mask <"$WORK/$1.err" | tail -1)"
        return
    fi
    if [ "${bytes:-0}" -eq 0 ]; then
        fail "$2: HTTP $code but no bytes received"
        return
    fi
    first="$(head -c 1 "$WORK/$1.body" | od -An -tx1 | tr -d ' \n')"
    if head -c 7 "$WORK/$1.body" | grep -q '#EXTM3U'; then
        pass "$2: HLS playlist ($(meta_desc "$1"))"
    elif [ "$first" = "47" ]; then
        pass "$2: MPEG-TS stream ($(meta_desc "$1"))"
    elif head -c 12 "$WORK/$1.body" | grep -qa 'ftyp'; then
        pass "$2: MP4 container ($(meta_desc "$1"))"
    elif [ "$(head -c 4 "$WORK/$1.body" | od -An -tx1 | tr -d ' \n')" = "1a45dfa3" ]; then
        pass "$2: Matroska/WebM container ($(meta_desc "$1"))"
    else
        warn "$2: unrecognised payload (type=${ctype:-?}, first byte 0x$first, $(meta_desc "$1"))"
    fi
}

if [ "$PROBE" -eq 0 ]; then
    info "playback probes skipped (-n)"
else
    live_ext="ts"
    case ",$formats," in *",ts,"*) live_ext="ts" ;; *",m3u8,"*) live_ext="m3u8" ;; esac
    live_id="$(jq -r 'first(.[]? | .stream_id) // empty' "$WORK/live_streams.body" 2>/dev/null)"
    live_name="$(jq -r 'first(.[]? | .name) // empty' "$WORK/live_streams.body" 2>/dev/null)"
    vod_id="$(jq -r 'first(.[]? | .stream_id) // empty' "$WORK/vod_streams.body" 2>/dev/null)"
    vod_ext="$(jq -r 'first(.[]? | .container_extension) // "mp4"' "$WORK/vod_streams.body" 2>/dev/null)"
    vod_name="$(jq -r 'first(.[]? | .name) // empty' "$WORK/vod_streams.body" 2>/dev/null)"
    series_id="$(jq -r 'first(.[]? | .series_id) // empty' "$WORK/series.body" 2>/dev/null)"

    # Probes run one at a time: providers often allow a single connection.
    if [ -n "$live_id" ]; then
        probe live_play "$SERVER/live/$USER_NAME/$PASS/$live_id.$live_ext"
        judge_probe live_play "live play [$live_name] .$live_ext"
        fetch short_epg "$API&action=get_short_epg&stream_id=$live_id&limit=4"
        n="$(jq '(.epg_listings // []) | length' "$WORK/short_epg.body" 2>/dev/null)"
        if [ "$(meta_code short_epg)" = "200" ] && [ -n "$n" ]; then
            [ "$n" -gt 0 ] && pass "short EPG [$live_name]: $n listings" || warn "short EPG [$live_name]: no listings"
        else
            warn "short EPG: $(meta_desc short_epg)"
        fi
    else
        warn "live play: no live stream to sample"
    fi

    if [ -n "$vod_id" ]; then
        probe vod_play "$SERVER/movie/$USER_NAME/$PASS/$vod_id.$vod_ext"
        judge_probe vod_play "vod play [$vod_name] .$vod_ext"
    else
        warn "vod play: no VOD stream to sample"
    fi

    if [ -n "$series_id" ]; then
        fetch series_info "$API&action=get_series_info&series_id=$series_id"
        ep_id="$(jq -r 'first(.episodes[]?[]? | .id) // empty' "$WORK/series_info.body" 2>/dev/null)"
        ep_ext="$(jq -r 'first(.episodes[]?[]? | .container_extension) // "mp4"' "$WORK/series_info.body" 2>/dev/null)"
        ep_n="$(jq '[.episodes[]?[]?] | length' "$WORK/series_info.body" 2>/dev/null)"
        if [ -n "$ep_id" ]; then
            pass "series info [$series_id]: $ep_n episodes ($(meta_desc series_info))"
            probe ep_play "$SERVER/series/$USER_NAME/$PASS/$ep_id.$ep_ext"
            judge_probe ep_play "episode play [$ep_id] .$ep_ext"
        else
            warn "series info [$series_id]: no episodes ($(meta_desc series_info))"
        fi
    else
        warn "series: nothing to sample"
    fi
fi

echo
if [ "$FAILS" -eq 0 ]; then
    printf '%sRESULT: OK%s (%d warnings)\n' "$GRN" "$RST" "$WARNS"
    exit 0
fi
printf '%sRESULT: %d failed%s, %d warnings\n' "$RED" "$FAILS" "$RST" "$WARNS"
exit 1

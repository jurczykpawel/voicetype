#!/bin/bash
# Testy START: znany błąd avfoundation/USB (strumień śmieci od pierwszego pakietu) wykrywany zaraz po starcie ffmpeg
# i naprawiany ponownym otwarciem urządzenia; do tego trwały dziennik zdarzeń (events.log).
# ffmpeg zastąpiony atrapą (VOICETYPE_FFMPEG), która sama decyduje, czy tym razem "ma błąd".
# shellcheck disable=SC2329,SC2034,SC2317  # fake'i i globale używane pośrednio przez sourcowany silnik
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

FAIL=0
assert_eq() { # $1=opis $2=oczekiwane $3=otrzymane
  if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "FAIL - $1: expected '$2', got '$3'"; FAIL=1; fi
}
assert_contains() { # $1=opis $2=fragment $3=tekst
  case "$3" in *"$2"*) echo "ok - $1";; *) echo "FAIL - $1: '$2' not in '${3:0:200}'"; FAIL=1;; esac
}

VOICETYPE_DIR="$(mktemp -d)"
FAKE="$VOICETYPE_DIR/fake-ffmpeg"
cat > "$FAKE" <<'FAKEEOF'
#!/bin/bash
# FAKE_GLITCH_UNTIL = liczba pierwszych uruchomień, które mają błąd strumienia
n=$(( $(cat "$FAKE_COUNT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$FAKE_COUNT"
if [ "$n" -le "${FAKE_GLITCH_UNTIL:-0}" ]; then
  echo "[pcm_s24le @ 0x1] Invalid PCM packet, data has size 2 but at least a size of 3 was expected" >&2
fi
exec sleep 30
FAKEEOF
chmod +x "$FAKE"
export VOICETYPE_DIR VOICETYPE_FFMPEG="$FAKE" VOICETYPE_MIC=":0" VOICETYPE_START_CHECK_SECONDS=0.4
export VOICETYPE_PASTE=0 VOICETYPE_DEBUG=0 VOICETYPE_FORMAT="" VOICETYPE_LIVE=0
export FAKE_COUNT="$VOICETYPE_DIR/count"
# shellcheck source=/dev/null
source ./voice-type.sh
notify() { :; }
STATE_FILE="$VOICETYPE_DIR/state"

start_with_glitches() { # $1 = ile pierwszych uruchomień ma błąd
  [ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$FAKE_COUNT" "$PIDFILE" "$VOICETYPE_DIR/ffmpeg-rec.log"
  FAKE_GLITCH_UNTIL="$1" bash -c 'source ./voice-type.sh; notify() { :; }; main' >/dev/null 2>&1
}
launches() { cat "$FAKE_COUNT" 2>/dev/null || echo 0; }
alive() { [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null && echo yes || echo no; }

# 1. zdrowy start: jedno uruchomienie, rejestrator żyje.
start_with_glitches 0
assert_eq "healthy start launches ffmpeg once" "1" "$(launches)"
assert_eq "healthy start leaves the recorder running" "yes" "$(alive)"
assert_eq "state is recording" "recording" "$(state_name)"

# 2. błąd przy pierwszym otwarciu: drugie otwarcie ratuje nagranie, w dzienniku ślad po ponowieniu.
start_with_glitches 1
assert_eq "glitch on first open triggers a second launch" "2" "$(launches)"
assert_eq "recorder runs after the retry" "yes" "$(alive)"
assert_contains "retry is written to events.log" "restart" "$(cat "$VOICETYPE_DIR/events.log")"
assert_eq "state is recording after the retry" "recording" "$(state_name)"

# 3. błąd przy każdym otwarciu: po 3 próbach błąd z przyczyną, rejestrator nie zostaje.
start_with_glitches 99
assert_eq "gives up after 3 launches" "3" "$(launches)"
assert_eq "no recorder left running" "no" "$(alive)"
assert_eq "state is error" "error" "$(state_name)"
assert_contains "error message names the cause" "USB" "$(cat "$STATE_FILE")"

# 4. dziennik: zapisuje przejścia stanów z datą i ma limit rozmiaru.
assert_contains "events.log has state transitions" "state=error" "$(cat "$VOICETYPE_DIR/events.log")"
{ head -c 300000 /dev/zero | tr '\0' 'x'; echo; } > "$VOICETYPE_DIR/events.log"
log_event "after cap"
SIZE=$(wc -c < "$VOICETYPE_DIR/events.log")
assert_eq "events.log is capped" "yes" "$([ "$SIZE" -lt 200000 ] && echo yes || echo no)"
assert_contains "newest entry survives the cap" "after cap" "$(tail -1 "$VOICETYPE_DIR/events.log")"

[ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE")" 2>/dev/null
rm -rf "$VOICETYPE_DIR"
exit $FAIL

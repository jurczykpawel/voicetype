#!/bin/bash
# Testy trybu live: fraza po pauzie jest transkrybowana i wklejana w trakcie mówienia, STOP tylko domyka resztę.
# Mikrofon zastąpiony plikiem (VOICETYPE_INPUT_FILE, odtwarzanym w czasie rzeczywistym), backend i schowek to fake'i.
# shellcheck disable=SC2329,SC2034,SC2317  # fake'i i globale używane pośrednio przez sourcowany silnik
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

FAIL=0
assert_eq() { # $1=opis $2=oczekiwane $3=otrzymane
  if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "FAIL - $1: expected '$2', got '$3'"; FAIL=1; fi
}

VOICETYPE_DIR="$(mktemp -d)"
export VOICETYPE_DIR VOICETYPE_PASTE=1 VOICETYPE_DEBUG=0 VOICETYPE_FORMAT="" VOICETYPE_LIVE=1
ffmpeg -loglevel error -y -filter_complex "sine=frequency=300:duration=2,volume=0.5[a];anullsrc=r=16000:cl=mono:d=1.5[b];[a][b]concat=n=2:v=0:a=1" \
  -ar 16000 -ac 1 "$VOICETYPE_DIR/speech.wav"
export VOICETYPE_INPUT_FILE="$VOICETYPE_DIR/speech.wav"
# shellcheck source=/dev/null
source ./voice-type.sh
[ -n "$INPUT_FILE" ] || { echo "FAIL - input file not applied; refusing to touch the microphone"; exit 1; }

notify() { :; }
PASTES="$VOICETYPE_DIR/pastes"; CLIP="$VOICETYPE_DIR/clip"
pbcopy() { printf '%s' "${LC_ALL:-unset}" > "$VOICETYPE_DIR/clip-locale"; cat > "$CLIP"; }   # bez UTF-8 pbcopy czyta bajty jako MacRoman
osascript() { cat "$CLIP" >> "$PASTES"; echo "|" >> "$PASTES"; }   # "Cmd+V": zapisuje, co aktualnie jest w schowku

# 0. engine uruchamiany przez dowiązanie (np. z innego katalogu) znajduje segmenter obok prawdziwego pliku.
LINK="$VOICETYPE_DIR/linked-engine.sh"
ln -s "$PWD/voice-type.sh" "$LINK"
FOUND=$(VOICETYPE_DIR="$VOICETYPE_DIR/x" bash -c 'source "$1"; echo "$LIVE_SEGMENTER"' _ "$LINK")
assert_eq "segmenter is found next to the real engine file" "$PWD/live_segment.py" "$FOUND"

# 1. worker: segmenty w kolejności, bez wklejania pustych/śmieciowych.
rm -rf "$LIVE_DIR"; mkdir -p "$LIVE_DIR"; : > "$PASTES"
touch "$LIVE_DIR/seg-0001.wav" "$LIVE_DIR/seg-0002.wav" "$LIVE_DIR/seg-0003.wav" "$LIVE_DIR/done"
transcribe_local() { case "$(basename "$WAV")" in seg-0001.wav) echo "pierwsza fraza";; seg-0002.wav) echo "[BLANK_AUDIO]";; *) echo "trzecia fraza";; esac; }
live_worker
assert_eq "worker pastes phrases in order, skipping empty ones" "pierwsza fraza |trzecia fraza |" "$(tr -d '\n' < "$PASTES" | sed 's/|/|/g')"
assert_eq "worker keeps joined text" "pierwsza fraza trzecia fraza " "$(cat "$LIVE_DIR/text")"

# 1b. schowek dostaje tekst z ustawionym UTF-8 (Raycast/KM startują bez LANG -> polskie znaki zamieniały się w "ƒô").
unset LC_ALL
paste_text "zażółć"
assert_eq "clipboard written with a UTF-8 locale" "en_US.UTF-8" "$(cat "$VOICETYPE_DIR/clip-locale")"

# 2. worker czeka na segmenty, które dochodzą później.
rm -rf "$LIVE_DIR"; mkdir -p "$LIVE_DIR"; : > "$PASTES"
transcribe_local() { echo "późna fraza"; }
( sleep 0.5; touch "$LIVE_DIR/seg-0001.wav"; sleep 0.3; touch "$LIVE_DIR/done" ) &
live_worker
assert_eq "worker waits for segments that arrive later" "późna fraza " "$(tr -d '\n|' < "$PASTES")"

# 3. pełny przebieg: START (plik zamiast mikrofonu) -> mówienie z pauzami -> STOP.
rm -rf "$LIVE_DIR"; : > "$PASTES"; rm -f "$PIDFILE"
COUNT_FILE="$VOICETYPE_DIR/count"; echo 0 > "$COUNT_FILE"
transcribe_local() { local n; n=$(( $(cat "$COUNT_FILE") + 1 )); echo "$n" > "$COUNT_FILE"; echo "fraza$n"; }
( main ) >/dev/null
for _ in $(seq 1 200); do [ -s "$PASTES" ] && break; sleep 0.1; done   # fraza zamknięta pauzą, jeszcze w trakcie nagrania
SEEN_BEFORE_STOP=$(tr -d '\n|' < "$PASTES")
( main ) >/dev/null
FINAL_PASTES=$(tr -d '\n' < "$PASTES")
case "$SEEN_BEFORE_STOP" in "fraza1 "*) echo "ok - phrase pasted before STOP";; *) echo "FAIL - nothing pasted before STOP: '$SEEN_BEFORE_STOP'"; FAIL=1;; esac
case "$FINAL_PASTES" in *"fraza2 |"*) echo "ok - STOP finishes the remaining phrase";; *) echo "FAIL - remaining phrase missing: '$FINAL_PASTES'"; FAIL=1;; esac
assert_eq "clipboard ends with the full text" "$(tr -d '\n|' < "$PASTES" | sed 's/ *$//')" "$(sed 's/ *$//' "$CLIP")"
assert_eq "state idle after live STOP" "idle" "$(state_name)"

# 4. brak tekstu z live -> zwykła transkrypcja całego nagrania.
rm -rf "$LIVE_DIR"; : > "$PASTES"; rm -f "$PIDFILE"
transcribe_local() { case "$(basename "$WAV")" in rec.wav) echo "całe nagranie";; *) echo "";; esac; }
( main ) >/dev/null
for _ in $(seq 1 200); do [ -s "$LIVE_PCM" ] && break; sleep 0.1; done
sleep 1
( main ) >/dev/null
assert_eq "fallback transcribes whole recording and pastes it" "całe nagranie" "$(tr -d '\n|' < "$PASTES")"

# 5. START bez live (domyślnie) też nagrywa — macOS /bin/bash 3.2 wywala pustą tablicę przy set -u.
rm -rf "$LIVE_DIR"; rm -f "$PIDFILE" "$WAV"; LIVE=0
( main ) >/dev/null
for _ in $(seq 1 100); do [ -s "$WAV" ] && break; sleep 0.1; done
assert_eq "START without live records" "yes" "$([ -s "$WAV" ] && echo yes || echo no)"
assert_eq "START without live starts no live helpers" "no" "$([ -f "$LIVE_WORKER_PID" ] && echo yes || echo no)"
kill "$(cat "$PIDFILE")" 2>/dev/null

rm -rf "$VOICETYPE_DIR"
exit $FAIL

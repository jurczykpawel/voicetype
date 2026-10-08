#!/bin/bash
# Testy pliku stanu ($WORKDIR/state): frontendy (menu bar Raycasta) czytają z niego, czy silnik nagrywa,
# transkrybuje albo padł. Gałąź STOP uruchamiana z fake'ami w miejsce mikrofonu, backendów i schowka.
# shellcheck disable=SC2329,SC2034,SC2317  # fake'i i globale używane pośrednio przez sourcowany silnik
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

FAIL=0
assert_eq() { # $1=opis $2=oczekiwane $3=otrzymane
  if [ "$2" = "$3" ]; then echo "ok - $1"; else echo "FAIL - $1: expected '$2', got '$3'"; FAIL=1; fi
}
json_field() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "$STATE_FILE" "$1"; }

VOICETYPE_DIR="$(mktemp -d)"
export VOICETYPE_DIR VOICETYPE_PASTE=0 VOICETYPE_DEBUG=0 VOICETYPE_FORMAT=""
# shellcheck source=/dev/null
source ./voice-type.sh
STATE_FILE="$VOICETYPE_DIR/state"

notify() { :; }
pbcopy() { cat >/dev/null; }

# Gałąź STOP: atrapa trwającego nagrania (żyjący proces + prawdziwy wav z dźwiękiem albo ciszą).
run_stop() { # $1 = sine|silence ; wynik w $? subshella
  sleep 30 & local pid=$!; disown
  echo "$pid" > "$PIDFILE"
  local src='sine=frequency=440:duration=1'; [ "$1" = silence ] && src='anullsrc=r=16000:cl=mono'
  ffmpeg -loglevel error -y -f lavfi -i "$src" -t 1 -ar 16000 -ac 1 "$WAV"
  ( main ) >/dev/null; local rc=$?
  kill "$pid" 2>/dev/null
  return $rc
}

# 1. set_state zapisuje poprawny JSON, także gdy komunikat ma cudzysłowy i ukośniki.
set_state recording 'mic "RØDE" \ test' 4242
assert_eq "state name" "recording" "$(json_field state)"
assert_eq "state pid" "4242" "$(json_field pid)"
assert_eq "state msg stays valid json" 'mic RØDE  test' "$(json_field msg)"

# 2. udana transkrypcja kończy w idle.
transcribe_local() { echo "tekst testowy"; }
BACKEND=local run_stop sine
assert_eq "success ends idle" "idle" "$(json_field state)"

# 3. backend, który pada, zostawia błąd (zamiast wiecznego 'transcribing').
transcribe_local() { return 1; }
BACKEND=local run_stop sine
assert_eq "failed transcription -> error" "error" "$(json_field state)"

# 4. cisza z mikrofonu = błąd z komunikatem.
transcribe_local() { echo "tekst testowy"; }
BACKEND=local run_stop silence
assert_eq "silence guard -> error" "error" "$(json_field state)"

# 5. w trakcie transkrypcji stan to 'transcribing' z pidem silnika.
transcribe_local() { json_field state > "$VOICETYPE_DIR/seen"; echo "tekst"; }
BACKEND=local run_stop sine
assert_eq "state during transcription" "transcribing" "$(cat "$VOICETYPE_DIR/seen")"

rm -rf "$VOICETYPE_DIR"
exit $FAIL

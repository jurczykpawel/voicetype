#!/bin/bash
# Testy transcribe_local(): argumenty przekazywane do whisper-cli (fake w miejscu prawdziwego binarza).
# shellcheck disable=SC2329,SC2034,SC2317  # whisper-cli fake i globale używane pośrednio przez sourcowany silnik
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

FAIL=0
assert_contains() { # $1=opis $2=szukany fragment $3=tekst
  if [[ "$3" == *"$2"* ]]; then echo "ok - $1"; else echo "FAIL - $1: '$2' not in '$3'"; FAIL=1; fi
}

VOICETYPE_DIR="$(mktemp -d)"
export VOICETYPE_DIR
VAD_FILE="$VOICETYPE_DIR/vad.bin"; touch "$VAD_FILE"
export VOICETYPE_VAD_MODEL="$VAD_FILE"
# shellcheck source=/dev/null
source ./voice-type.sh

CALLS="$VOICETYPE_DIR/calls"
whisper-cli() { echo "$*" >> "$CALLS"; }

transcribe_local >/dev/null
ARGS=$(tail -1 "$CALLS")
assert_contains "no previous-text conditioning (whisper drops stretches of speech otherwise)" " -mc 0" "$ARGS"
assert_contains "language is passed" "-l pl" "$ARGS"
assert_contains "vad stays on when model exists" "--vad --vad-model $VAD_FILE" "$ARGS"

PROMPT="Herdr, Parakeet"
transcribe_local >/dev/null
assert_contains "custom vocabulary is still passed" "--prompt Herdr, Parakeet" "$(tail -1 "$CALLS")"

rm -rf "$VOICETYPE_DIR"
exit $FAIL

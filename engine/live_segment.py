#!/usr/bin/env python3
"""Cuts a growing 16 kHz mono s16le PCM stream into phrases at pauses (energy based).

Used by VoiceType live mode: every finished phrase is written as a wav and transcribed while the user keeps talking.
Standard library only.

CLI: live_segment.py <pcm file> <out dir> <stop file>
Writes <out dir>/seg-0001.wav ...; after the stop file appears it flushes the last phrase and creates <out dir>/done.
"""
import array
import math
import os
import sys
import time
import wave
from collections import deque

RATE = 16000
FRAME = RATE // 50  # 20 ms
PAUSE_FRAMES = 22  # 0.44 s of quiet closes a phrase
LEAD_FRAMES = 12  # 0.24 s kept before the first loud frame
TAIL_FRAMES = 10  # 0.2 s of the pause kept after the last loud frame
MIN_SPEECH_FRAMES = 12  # shorter bursts (clicks, breaths) are dropped
MAX_FRAMES = 8 * 50  # a phrase never exceeds 8 s, so text keeps appearing during long runs of speech
CUT_WINDOW = 75  # a forced cut lands on the quietest frame of the last 1.5 s
FLOOR_WINDOW = 150  # noise floor = quiet tenth of the last 3 s
SPEECH_MARGIN_DB = 9.0
MIN_SPEECH_DB = -50.0
MAX_FLOOR_DB = -45.0  # sustained loud audio must not be learned as "background"


def frame_db(frame: array.array) -> float:
    if not frame:
        return -100.0
    mean_sq = sum(s * s for s in frame) / len(frame)
    return 10 * math.log10(mean_sq / (32768.0**2) + 1e-12)


class Segmenter:
    def __init__(self) -> None:
        self._pending = array.array("h")
        self._carry = b""  # odd trailing byte of the previous chunk
        self._recent_db: deque = deque(maxlen=FLOOR_WINDOW)
        self._lead: deque = deque(maxlen=LEAD_FRAMES)
        self._frames: list = []  # (samples, dB, is_speech) of the open phrase, lead included
        self._speech_frames = 0
        self._quiet_run = 0
        self._in_phrase = False

    def _is_speech(self, db: float) -> bool:
        ordered = sorted(self._recent_db)
        floor = min(ordered[len(ordered) // 10], MAX_FLOOR_DB) if ordered else -100.0
        return db > max(floor + SPEECH_MARGIN_DB, MIN_SPEECH_DB)

    @staticmethod
    def _join(frames: list) -> array.array:
        phrase = array.array("h")
        for f, _db, _speech in frames:
            phrase.extend(f)
        return phrase

    def _force_cut(self) -> "array.array | None":
        """Splits an over-long phrase at its quietest recent frame; the rest stays open as the next phrase."""
        start = max(0, len(self._frames) - CUT_WINDOW)
        cut = min(range(start, len(self._frames)), key=lambda i: self._frames[i][1])
        head, rest = self._frames[: cut + 1], self._frames[cut + 1 :]
        phrase = self._join(head) if sum(1 for _f, _d, sp in head if sp) >= MIN_SPEECH_FRAMES else None
        self._frames = rest
        self._speech_frames = sum(1 for _f, _d, sp in rest if sp)
        self._quiet_run = 0
        for _f, _d, sp in reversed(rest):
            if sp:
                break
            self._quiet_run += 1
        return phrase

    def _close(self) -> "array.array | None":
        phrase = None
        if self._speech_frames >= MIN_SPEECH_FRAMES:
            end = len(self._frames) - max(0, self._quiet_run - TAIL_FRAMES)
            phrase = self._join(self._frames[:end])
        self._frames = []
        self._speech_frames = 0
        self._quiet_run = 0
        self._in_phrase = False
        return phrase

    def feed(self, data: bytes) -> list:
        """Adds raw s16le bytes; returns the phrases (array('h')) completed by them."""
        out = []
        data = self._carry + data
        usable = len(data) // 2 * 2
        self._carry = data[usable:]
        self._pending.frombytes(data[:usable])
        while len(self._pending) >= FRAME:
            frame = self._pending[:FRAME]
            del self._pending[:FRAME]
            db = frame_db(frame)
            self._recent_db.append(db)
            speech = self._is_speech(db)
            if not self._in_phrase:
                if speech:
                    self._in_phrase = True
                    self._frames = list(self._lead) + [(frame, db, True)]
                    self._speech_frames = 1
                    self._quiet_run = 0
                else:
                    self._lead.append((frame, db, False))
                continue
            self._frames.append((frame, db, speech))
            if speech:
                self._speech_frames += 1
                self._quiet_run = 0
            else:
                self._quiet_run += 1
            if self._quiet_run >= PAUSE_FRAMES:
                phrase = self._close()
                self._lead.clear()
                if phrase is not None:
                    out.append(phrase)
            elif len(self._frames) >= MAX_FRAMES:
                phrase = self._force_cut()
                if phrase is not None:
                    out.append(phrase)
        return out

    def flush(self) -> list:
        """Ends the stream: returns the phrase still open, if it holds speech."""
        phrase = self._close() if self._in_phrase else None
        return [phrase] if phrase is not None else []


def write_wav(path: str, samples: array.array) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(samples.tobytes())


def run(pcm_path: str, out_dir: str, stop_path: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    seg = Segmenter()
    count = 0

    def emit(phrases: list) -> None:
        nonlocal count
        for p in phrases:
            count += 1
            tmp = os.path.join(out_dir, f".seg-{count:04d}.wav")
            write_wav(tmp, p)
            os.replace(tmp, os.path.join(out_dir, f"seg-{count:04d}.wav"))

    while not os.path.exists(pcm_path):
        if os.path.exists(stop_path):
            break
        time.sleep(0.05)
    with open(pcm_path, "rb") if os.path.exists(pcm_path) else open(os.devnull, "rb") as f:
        while True:
            stopping = os.path.exists(stop_path)
            data = f.read(65536)
            if data:
                emit(seg.feed(data))
                continue
            if stopping:
                break
            time.sleep(0.05)
    emit(seg.flush())
    open(os.path.join(out_dir, "done"), "w").close()


if __name__ == "__main__":
    run(sys.argv[1], sys.argv[2], sys.argv[3])

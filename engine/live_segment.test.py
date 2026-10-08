import array
import math
import os
import random
import tempfile
import unittest
import wave

import live_segment as ls


def tone(seconds: float, db: float = -20.0) -> bytes:
    amp = 32768 * 10 ** (db / 20) * math.sqrt(2)
    n = int(seconds * ls.RATE)
    return array.array("h", (int(amp * math.sin(2 * math.pi * 220 * i / ls.RATE)) for i in range(n))).tobytes()


def quiet(seconds: float, db: float = -70.0) -> bytes:
    rng = random.Random(1)
    amp = 32768 * 10 ** (db / 20) * math.sqrt(3)
    n = int(seconds * ls.RATE)
    return array.array("h", (int(rng.uniform(-amp, amp)) for _ in range(n))).tobytes()


def seconds(phrase: array.array) -> float:
    return len(phrase) / ls.RATE


def run_all(stream: bytes, step: int = 0) -> list:
    seg = ls.Segmenter()
    out = []
    if step:
        for i in range(0, len(stream), step):
            out += seg.feed(stream[i : i + step])
    else:
        out += seg.feed(stream)
    return out + seg.flush()


class SegmenterTests(unittest.TestCase):
    def test_pause_splits_two_phrases(self):
        phrases = run_all(quiet(1) + tone(1) + quiet(1) + tone(1) + quiet(1))
        self.assertEqual(len(phrases), 2)
        for p in phrases:
            self.assertAlmostEqual(seconds(p), 1.0 + 0.24 + 0.2, delta=0.1)

    def test_short_pause_does_not_split(self):
        phrases = run_all(quiet(1) + tone(1) + quiet(0.3) + tone(1) + quiet(1))
        self.assertEqual(len(phrases), 1)

    def test_click_is_ignored(self):
        self.assertEqual(run_all(quiet(1) + tone(0.1) + quiet(1)), [])

    def test_long_speech_is_cut(self):
        phrases = run_all(quiet(0.5) + tone(45) + quiet(1))
        self.assertGreaterEqual(len(phrases), 5)
        self.assertTrue(all(seconds(p) <= 8.1 for p in phrases))

    def test_forced_cut_lands_on_the_quietest_spot(self):
        # a 0.1 s dip is too short to count as a pause, so only the length cap can split this speech
        phrases = run_all(quiet(0.5) + tone(7) + quiet(0.1, db=-60) + tone(5) + quiet(1))
        self.assertGreaterEqual(len(phrases), 2)
        self.assertLess(seconds(phrases[0]), 7.7)  # cut at the dip (~7.3 s), not at the 8 s cap

    def test_trailing_speech_is_flushed(self):
        phrases = run_all(quiet(1) + tone(1.5))
        self.assertEqual(len(phrases), 1)
        self.assertAlmostEqual(seconds(phrases[0]), 1.5 + 0.24, delta=0.1)

    def test_nothing_but_silence_yields_nothing(self):
        self.assertEqual(run_all(quiet(3)), [])

    def test_chunking_of_input_does_not_change_result(self):
        stream = quiet(1) + tone(1) + quiet(1) + tone(2) + quiet(1)
        whole = [p.tobytes() for p in run_all(stream)]
        bits = [p.tobytes() for p in run_all(stream, step=997)]  # odd size, splits frames and samples
        self.assertEqual(whole, bits)

    def test_constant_background_noise_is_not_speech(self):
        noise = quiet(1, db=-42)
        phrases = run_all(noise * 2 + tone(1) + noise * 2)
        self.assertEqual(len(phrases), 1)
        self.assertLess(seconds(phrases[0]), 2.0)


class RunTests(unittest.TestCase):
    def test_cli_writes_segments_and_done_marker(self):
        with tempfile.TemporaryDirectory() as d:
            pcm, out, stop = (os.path.join(d, n) for n in ("live.pcm", "segs", "stop"))
            with open(pcm, "wb") as f:
                f.write(quiet(1) + tone(1) + quiet(1) + tone(1))
            open(stop, "w").close()
            ls.run(pcm, out, stop)
            names = sorted(os.listdir(out))
            self.assertEqual(names, ["done", "seg-0001.wav", "seg-0002.wav"])
            with wave.open(os.path.join(out, "seg-0001.wav")) as w:
                self.assertEqual((w.getnchannels(), w.getsampwidth(), w.getframerate()), (1, 2, ls.RATE))


if __name__ == "__main__":
    unittest.main()

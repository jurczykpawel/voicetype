# VoiceType Changelog

## [Initial Version] - {PR_MERGE_DATE}

- Toggle Dictation command: record from the mic, transcribe, paste at the cursor.
- Dictation History command: search, re-paste, copy and delete past transcripts.
- Backends: local whisper.cpp (default) and Parakeet v3 (offline), plus cloud OpenAI-compatible (Groq/OpenAI), Deepgram and ElevenLabs Scribe.
- Smart microphone selection: `:default` follows the macOS system default input and skips silent virtual devices (Krisp/Teams/BlackHole/Loopback/RØDE Connect), so recording no longer sticks to a dead index-0 device.
- Anti-hallucination: Silero VAD (auto-downloaded, ~0.9 MB, 200ms speech padding to avoid clipping short words like "w"/"z" at segment edges) skips non-speech audio, a silence guard warns "check your mic" on a dead capture, and a phantom-phrase filter drops known Whisper hallucinations (e.g. "Dziękuję za uwagę.", "Thank you for watching") when they are the entire output — so silence/room-noise no longer pastes phantom text.
- Optional `--format <preset>` post-processing: run the transcript through any OpenAI-compatible chat-completions endpoint (cloud like Groq/OpenAI, or local like Ollama/LM Studio) before pasting — e.g. `--format email` turns free-form dictation into a ready-to-paste email. Presets are plain-text system-prompt files in `~/.voicetype/prompts/`; ships with a default `email` preset. Falls back to the raw transcript on any formatting failure.
- Personal mic override: `VOICETYPE_MIC_PRIORITY`/`VOICETYPE_MIC_AVOID` let you pin a preferred microphone ahead of the macOS system default, and demote another to a last resort — useful when you have multiple inputs (e.g. a desk mic and Bluetooth headset) and don't want macOS's current default to decide.
- Local backend no longer feeds previous text back into each decoding window (`-mc 0`), which stops whisper.cpp from skipping whole stretches of speech.
- Dictation Status menu bar command (Raycast): shows recording / transcribing, and reports a crashed recorder, a dead transcription or an engine error with a Dismiss action. The engine writes its state to `<workdir>/state`, so other frontends can read it too. A failing local `whisper-cli` is now reported instead of showing "nothing recognized".
- Raycast: engine timeout raised from 2 to 10 minutes so long dictations are not killed mid-transcription.
- Live mode (macOS, opt-in via `VOICETYPE_LIVE=1` or the Raycast "Live mode" checkbox): each phrase closed by a pause (or every 8 s of continuous speech) is transcribed and pasted while you speak; stopping finishes only the last phrase, and falls back to the whole recording if live produced nothing.
- Fix: text copied to the clipboard keeps Polish characters when the engine starts without a UTF-8 locale (Raycast, Keyboard Maestro), instead of turning "ę" into "ƒô".
- Fix: a recording that starts with a corrupt USB audio stream (ffmpeg/avfoundation "Invalid PCM packet", seen on roughly 1 in 5 opens of a USB microphone) is detected within about a second and the device is reopened, up to 3 times, instead of silently producing an unusable recording. The "recording" sound now plays once the stream is confirmed healthy.
- Persistent event log (`events.log` in the work dir, size-capped, always on): every state change, recorder restarts, stop facts (mic, size, level, stream errors) and whisper-cli failures with their last output. The error menu in Raycast has "Show log".
- Custom vocabulary prompt to bias spelling of names/terms.
- Preferences: backend, language, microphone, custom vocabulary, model path, cloud + Deepgram + ElevenLabs keys, auto-paste.
- 100% local and offline by default — no API, no subscription required.

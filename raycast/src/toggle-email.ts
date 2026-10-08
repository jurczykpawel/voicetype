import { toggleDictation } from "./dictation";

// Same engine as "Toggle Dictation", but always formats as email so it can have its own hotkey.
export default async function Command() {
  await toggleDictation({
    format: "email",
    recordingHud: "🎙️ Recording for email… (run again to stop)",
    transcribingHud: "⏳ Transcribing (email format)…",
  });
}

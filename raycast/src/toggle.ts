import { toggleDictation } from "./dictation";

export default async function Command() {
  await toggleDictation({
    recordingHud: "🎙️ Recording… (run again to stop)",
    transcribingHud: "⏳ Transcribing…",
  });
}

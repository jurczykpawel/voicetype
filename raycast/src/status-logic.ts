export type Phase = "idle" | "recording" | "transcribing" | "error";

export interface Status {
  phase: Phase;
  message: string;
}

interface EngineState {
  state?: string;
  pid?: number;
  msg?: string;
}

const IDLE: Status = { phase: "idle", message: "" };

/** Turns the engine's state file into what the menu bar shows; a dead process behind a live-looking state is an error. */
export function resolveStatus(
  raw: string | null,
  isAlive: (pid: number) => boolean,
): Status {
  let parsed: EngineState;
  try {
    parsed = JSON.parse(raw ?? "");
  } catch {
    return IDLE;
  }
  const alive = typeof parsed.pid === "number" && isAlive(parsed.pid);

  switch (parsed.state) {
    case "recording":
      return alive
        ? { phase: "recording", message: "" }
        : { phase: "error", message: "Recording stopped unexpectedly" };
    case "transcribing":
      return alive
        ? { phase: "transcribing", message: "" }
        : { phase: "error", message: "Transcription process died" };
    case "error":
      return { phase: "error", message: parsed.msg || "VoiceType failed" };
    default:
      return IDLE;
  }
}

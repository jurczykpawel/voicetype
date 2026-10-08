import { MenuBarExtra, Icon, open } from "@raycast/api";
import { readFileSync, writeFileSync } from "node:fs";
import { resolveStatus } from "./status-logic";
import { STATE_FILE, EVENTS_FILE } from "./dictation";

function readState(): string | null {
  try {
    return readFileSync(STATE_FILE, "utf8");
  } catch {
    return null;
  }
}

function isAlive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

function dismiss() {
  writeFileSync(
    STATE_FILE,
    `{"state":"idle","pid":0,"since":${Math.floor(Date.now() / 1000)},"msg":""}\n`,
  );
}

export default function Status() {
  const status = resolveStatus(readState(), isAlive);

  if (status.phase === "idle") {
    return null;
  }

  const title = {
    recording: "🎙 Recording",
    transcribing: "⏳ Transcribing",
    error: "⚠️ VoiceType",
  }[status.phase];

  return (
    <MenuBarExtra title={title} tooltip={status.message || title}>
      {status.phase === "error" && (
        <>
          <MenuBarExtra.Item title={status.message} />
          <MenuBarExtra.Item
            title="Show log"
            icon={Icon.Document}
            onAction={() => open(EVENTS_FILE)}
          />
          <MenuBarExtra.Item
            title="Dismiss"
            icon={Icon.XMarkCircle}
            onAction={dismiss}
          />
        </>
      )}
      {status.phase === "recording" && (
        <MenuBarExtra.Item title="Run Toggle Dictation again to stop" />
      )}
    </MenuBarExtra>
  );
}

import {
  showHUD,
  getPreferenceValues,
  environment,
  LocalStorage,
  launchCommand,
  LaunchType,
} from "@raycast/api";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { homedir } from "node:os";
import { existsSync, statSync } from "node:fs";
import { join } from "node:path";

const exec = promisify(execFile);

interface Prefs {
  backend: string;
  language: string;
  mic: string;
  prompt: string;
  model: string;
  cloudKey: string;
  cloudUrl: string;
  cloudModel: string;
  deepgramKey: string;
  elevenlabsKey: string;
  live: boolean;
  paste: boolean;
}

export interface HistoryItem {
  text: string;
  date: number;
}

export const HISTORY_KEY = "voicetype-history";
const HISTORY_LIMIT = 100;

export const WORKDIR = join(environment.supportPath, "rec");
export const STATE_FILE = join(WORKDIR, "state");
export const EVENTS_FILE = join(WORKDIR, "events.log");
const PIDFILE = join(WORKDIR, "ffmpeg.pid");

// Long dictation + slow backend must not be killed halfway; a truly stuck engine still surfaces as an error.
const ENGINE_TIMEOUT_MS = 10 * 60_000;
const STATUS_REFRESH_DELAY_MS = 1000;

/**
 * MVP: the bundled shell engine (voice-type.sh) does the heavy lifting so behaviour
 * stays identical to the Keyboard Maestro path. Roadmap: reimplement record/transcribe
 * natively in TS to drop the shell dependency before shipping to the Raycast Store.
 */
const ENGINE = join(environment.assetsPath, "voice-type.sh");

function expand(p: string): string {
  return p.startsWith("~") ? join(homedir(), p.slice(1)) : p;
}

function isRecording(): boolean {
  try {
    return existsSync(PIDFILE) && statSync(PIDFILE).size > 0;
  } catch {
    return false;
  }
}

async function saveToHistory(text: string): Promise<void> {
  const raw = await LocalStorage.getItem<string>(HISTORY_KEY);
  const items: HistoryItem[] = raw ? JSON.parse(raw) : [];
  items.unshift({ text, date: Date.now() });
  await LocalStorage.setItem(
    HISTORY_KEY,
    JSON.stringify(items.slice(0, HISTORY_LIMIT)),
  );
}

async function refreshStatus(): Promise<void> {
  try {
    await launchCommand({ name: "status", type: LaunchType.Background });
  } catch {
    // menu bar command disabled by the user: dictation must work without it
  }
}

export interface ToggleOptions {
  /** Passed to the engine as --format <preset>. */
  format?: string;
  recordingHud: string;
  transcribingHud: string;
}

export async function toggleDictation(opts: ToggleOptions): Promise<void> {
  const prefs = getPreferenceValues<Prefs>();
  const stopping = isRecording();

  await showHUD(stopping ? opts.transcribingHud : opts.recordingHud);

  const env: Record<string, string | undefined> = {
    ...process.env,
    PATH: `/opt/homebrew/bin:/usr/local/bin:${join(homedir(), ".local/bin")}:${process.env.PATH ?? ""}`,
    VOICETYPE_DIR: WORKDIR,
    VOICETYPE_BACKEND: prefs.backend || "local",
    VOICETYPE_LANG: prefs.language || "pl",
    VOICETYPE_MIC: prefs.mic || ":default",
    VOICETYPE_PROMPT: prefs.prompt || "",
    VOICETYPE_MODEL: expand(prefs.model),
    VOICETYPE_CLOUD_KEY: prefs.cloudKey || "",
    VOICETYPE_CLOUD_URL: prefs.cloudUrl || "",
    VOICETYPE_CLOUD_MODEL: prefs.cloudModel || "",
    VOICETYPE_DEEPGRAM_KEY: prefs.deepgramKey || "",
    VOICETYPE_ELEVENLABS_KEY: prefs.elevenlabsKey || "",
    VOICETYPE_PASTE: prefs.paste ? "1" : "0",
  };
  // Unchecked = follow ~/.voicetype/config (shared with Keyboard Maestro), so only an explicit "on" is forced.
  if (prefs.live) env.VOICETYPE_LIVE = "1";
  const args = opts.format ? [ENGINE, "--format", opts.format] : [ENGINE];

  try {
    const running = exec("/bin/bash", args, {
      env,
      timeout: ENGINE_TIMEOUT_MS,
    });
    setTimeout(refreshStatus, STATUS_REFRESH_DELAY_MS);
    const { stdout } = await running;
    const text = stdout.trim();
    if (stopping && text) {
      await saveToHistory(text);
      await showHUD(`✅ ${text.length > 60 ? text.slice(0, 60) + "…" : text}`);
    }
  } catch (err) {
    await showHUD(
      `❌ ${err instanceof Error ? err.message : "VoiceType failed"}`,
    );
  } finally {
    await refreshStatus();
  }
}

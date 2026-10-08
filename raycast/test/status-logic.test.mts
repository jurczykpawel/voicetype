import { test } from "node:test";
import assert from "node:assert/strict";
import { resolveStatus } from "../src/status-logic.ts";

const alive = () => true;
const dead = () => false;
const raw = (state: string, extra = "") =>
  `{"state":"${state}","pid":123,"since":1000,"msg":"${extra}"}`;

test("missing or unreadable state file means idle", () => {
  assert.equal(resolveStatus(null, alive).phase, "idle");
  assert.equal(resolveStatus("not json", alive).phase, "idle");
  assert.equal(resolveStatus("", alive).phase, "idle");
});

test("idle stays idle", () => {
  assert.equal(resolveStatus(raw("idle"), alive).phase, "idle");
});

test("recording with a living recorder shows recording", () => {
  assert.equal(resolveStatus(raw("recording"), alive).phase, "recording");
});

test("recording whose recorder is gone is reported as an error", () => {
  const s = resolveStatus(raw("recording"), dead);
  assert.equal(s.phase, "error");
  assert.match(s.message, /recording/i);
});

test("transcribing with a living engine shows transcribing", () => {
  assert.equal(resolveStatus(raw("transcribing"), alive).phase, "transcribing");
});

test("transcribing whose engine died is reported as an error", () => {
  const s = resolveStatus(raw("transcribing"), dead);
  assert.equal(s.phase, "error");
  assert.match(s.message, /transcri/i);
});

test("engine-reported error keeps its message", () => {
  const s = resolveStatus(raw("error", "Cisza z mikrofonu"), dead);
  assert.equal(s.phase, "error");
  assert.equal(s.message, "Cisza z mikrofonu");
});

test("unknown state is treated as idle", () => {
  assert.equal(resolveStatus(raw("weird"), alive).phase, "idle");
});

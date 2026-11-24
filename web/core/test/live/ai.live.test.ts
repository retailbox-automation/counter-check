// Live Firebase AI Logic check: two calls on gemini-3.5-flash-lite (ONLY_IN_CLOUD), one per synthetic sheet,
// through the real route (no device labeler, as on the Web today). Spends 2 of the project's daily flash-lite calls.
// Run: CC_WEB_CONFIG=… CC_APPCHECK_DEBUG_TOKEN_FILE=… npm run live:ai
import { deleteApp } from "firebase/app";
import { afterAll, describe, expect, it } from "vitest";
import { cloudLabeler } from "../../src/cloud";
import { cloudJsonModel } from "../../src/firebase";
import { routeSheet, type LogEvent } from "../../src/route";
import { card } from "../fixtures";
import { appWithAppCheck } from "./setup";

const { app, ai } = appWithAppCheck("live-ai");
const model = cloudJsonModel(ai, process.env.CC_LIVE_MODEL ?? "gemini-3.5-flash-lite");
const VIN = "2T2BAMCA0RC000123";

afterAll(async () => {
  await deleteApp(app);
});

const sheets = [
  {
    card: "lexus_rx-350_2024_20000",
    lines: [
      { id: "h1", text: "Customer: Jane Q. Sample" },
      { id: "h2", text: `VIN: ${VIN}` },
      { id: "l1", text: "Oil & filter change" },
      { id: "l2", text: "REPLACE Cabin Filter, Incl. Sanitizer" },
      { id: "l3", text: "Engine oil service - semi syn" },
      { id: "l4", text: "Throttle body service *due now" },
      { id: "l5", text: "Front brake pads & rotors" },
      { id: "l6", text: "Tire rotation" },
    ],
  },
  {
    card: "subaru_outback-forester_2024_30000",
    lines: [
      { id: "s1", text: "CVT fluid exchange" },
      { id: "s2", text: "Brake fluid flush (recommended)" },
      { id: "s3", text: "Shop supplies" },
      { id: "s4", text: "Nitrogen tire fill" },
    ],
  },
];

describe.skipIf(!process.env.CC_LIVE_AI)("live: Firebase AI Logic, one call per sheet", () => {
  it.each(sheets.filter((s) => !process.env.CC_LIVE_ONLY || s.card === process.env.CC_LIVE_ONLY).map((s) => [s.card, s] as [string, (typeof sheets)[number]]))("%s", async (_k, s) => {
    const logs: LogEvent[] = [];
    const t0 = performance.now();
    const out = await routeSheet({ card: card(s.card), lines: s.lines, device: null, cloud: cloudLabeler(model), cloudAllowed: true, log: (e) => logs.push(e) });
    const ms = Math.round(performance.now() - t0);
    const req = out.cloud.request!;
    console.log(JSON.stringify({ card: s.card, ms, sent: req.sent, dropped: req.dropped, bytes: req.bytes, error: out.cloud.error ?? null,
      verdicts: out.verdicts.map((v) => [v.line_id, v.label, v.source, v.page ?? null]) }));
    expect(out.cloud.error).toBeUndefined();
    expect(req.prompt).not.toContain(VIN);
    expect(req.prompt).not.toContain("Jane");
    expect(JSON.stringify(logs)).not.toContain(VIN);
    expect(out.verdicts.filter((v) => v.source === "cloud").length).toBe(req.sent.length);
  }, 60000);
});

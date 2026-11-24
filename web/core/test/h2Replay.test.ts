// Replays the measured route H2 through the real router: strict match, device and cloud answers are the recorded
// ones from the core measurement (B2 = Apple Foundation Models, C = Gemini 3.5 Flash-Lite), so the router must
// reproduce the measured numbers exactly: 1 false on-schedule in 1 152 lines, recall 309 / 384, 120 of 128 sheets
// need the cloud.
import { describe, expect, it } from "vitest";
import type { CloudLabeler, CloudLineAnswer } from "../src/cloud";
import type { DeviceLabeler } from "../src/model";
import { routeSheet } from "../src/route";
import type { ModelLabel } from "../src/schemas";
import { card, fixture, jsonl } from "./fixtures";

interface Row {
  id: string;
  sheet: string;
  label: string;
  code_on: boolean;
  device: ModelLabel | null;
  cloud: "ON_SCHEDULE" | "ADD_ON" | "REPAIR_OR_FEE" | "UNCLEAR" | null;
}

const rows = jsonl<Row>("h2-replay.jsonl");
const expected = fixture("expected-counts.json").h2_replay;
const anyCard = card("lexus_rx-350_2024_20000"); // the replay matcher ignores the card

async function replay(subset: Row[]) {
  const byId = new Map(subset.map((r) => [r.id, r]));
  const sheets = new Map<string, Row[]>();
  for (const r of subset) sheets.set(r.sheet, [...(sheets.get(r.sheet) ?? []), r]);
  const device: DeviceLabeler = {
    name: "recorded-apple-fm",
    async label(line) {
      const l = byId.get(line.id)!.device;
      if (l === null) throw new Error("no device answer");
      return { label: l, matched_item: "" };
    },
  };
  let calls = 0;
  const cloud: CloudLabeler = {
    model: "recorded-flash-lite",
    async label(req) {
      calls += 1;
      const m = new Map<string, CloudLineAnswer>();
      for (const id of req.sent) {
        const c = byId.get(id)!.cloud;
        if (c) m.set(id, { label: c, matched_item: "" });
      }
      return m;
    },
  };
  let fo = 0, neg = 0, rec = 0, pos = 0, cloudLines = 0, sheetsWithCloud = 0;
  for (const rs of sheets.values()) {
    const out = await routeSheet({
      card: anyCard,
      lines: rs.map((r) => ({ id: r.id, text: `line ${r.id}` })),
      device,
      cloud,
      cloudAllowed: true,
      matcher: (text) => (byId.get(text.slice(5))!.code_on ? "due item" : null),
    });
    const sent = out.cloud.request?.sent.length ?? 0;
    cloudLines += sent;
    sheetsWithCloud += sent > 0 ? 1 : 0;
    for (const v of out.verdicts) {
      const truth = byId.get(v.line_id)!.label;
      if (truth === "ON_SCHEDULE") { pos += 1; rec += v.label === "ON_SCHEDULE" ? 1 : 0; }
      else { neg += 1; fo += v.label === "ON_SCHEDULE" ? 1 : 0; }
    }
  }
  return { fo: [fo, neg], rec: [rec, pos], cloudLines, sheets: sheets.size, sheetsWithCloud, calls };
}

describe("route H2 replayed on the measurement's recorded answers", () => {
  it.each(["all", "main", "heldout"] as const)("%s: same numbers as the measurement", async (set) => {
    const subset = set === "all" ? rows : rows.filter((r) => r.id.startsWith(`${set}:`));
    const r = await replay(subset);
    const e = expected[set];
    expect(r.fo).toEqual(e.false_on_schedule);
    expect(r.rec).toEqual(e.on_schedule_recall);
    expect(r.cloudLines).toBe(e.cloud_lines);
    expect(r.sheets).toBe(e.sheets);
    expect(r.sheetsWithCloud).toBe(e.sheets_needing_cloud);
    expect(r.calls).toBe(e.sheets_needing_cloud); // one cloud call per sheet that needs it
  });

  it("the H2 number is the one in the measurement: 1 of 1 152, recall 309 of 384", () => {
    expect(expected.all.false_on_schedule).toEqual([1, 1152]);
    expect(expected.all.on_schedule_recall).toEqual([309, 384]);
  });
});

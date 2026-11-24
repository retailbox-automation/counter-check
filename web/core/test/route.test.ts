import { describe, expect, it } from "vitest";
import { cloudLabeler } from "../src/cloud";
import type { DeviceLabeler } from "../src/model";
import { isHeaderLine } from "../src/privacy";
import { askCloud, routeLines, routeOnDevice, routeSheet } from "../src/route";
import type { ModelLabel } from "../src/schemas";
import { summarize, sheetLine } from "../src/sheet";
import { card, fixture, jsonl, ScriptedModel } from "./fixtures";

interface Case {
  name: string;
  card: string;
  lines: { id: string; text: string }[];
  device: Record<string, ModelLabel | "error"> | null;
  cloud: Record<string, [string, string]> | "error" | "not_allowed";
  expect_sent: string[];
  expect: Record<string, unknown>[];
}

const cases = fixture<{ cases: Case[] }>("route-cases.json").cases;

function deviceFrom(map: Case["device"]): DeviceLabeler | null {
  if (map === null) return null;
  return {
    name: "scripted-device",
    async label(line) {
      const l = map[line.id];
      if (l === undefined || l === "error") throw new Error("device failed");
      return { label: l, matched_item: "" };
    },
  };
}

describe("route H2 (shared/fixtures/route-cases.json)", () => {
  it.each(cases.map((c) => [c.name, c] as const))("%s", async (_n, c) => {
    const answers =
      typeof c.cloud === "object"
        ? [Object.entries(c.cloud).map(([n, [label, matched_item]]) => ({ n: Number(n), label, matched_item }))]
        : [new Error("429 quota")];
    const model = new ScriptedModel("gemini-3.5-flash-lite", answers);
    const out = await routeSheet({
      card: card(c.card),
      lines: c.lines,
      device: deviceFrom(c.device),
      cloud: cloudLabeler(model),
      cloudAllowed: c.cloud !== "not_allowed",
    });
    expect(out.verdicts).toEqual(c.expect);
    expect(out.cloud.request?.sent ?? []).toEqual(c.expect_sent);
    expect(model.prompts).toHaveLength(c.expect_sent.length > 0 ? 1 : 0);
    if (c.cloud === "error") expect(out.cloud.error).toBeDefined();
  });
});

describe("two steps: the cloud runs only when asked", () => {
  const c = card("lexus_rx-350_2024_20000");
  const lines = [
    { id: "a", text: "Tire rotation" },
    { id: "b", text: "PKG B" },
    { id: "c", text: "PKG C" },
  ];
  it("on the phone first; waiting lines are Not checked until the user asks", async () => {
    const r = await routeOnDevice({ card: c, lines, device: null });
    expect(r.pending.map((l) => l.id)).toEqual(["b", "c"]);
    expect(r.verdicts.map((v) => [v.line_id, v.label, v.source])).toEqual([
      ["a", "ON_SCHEDULE", "code"],
      ["b", "UNKNOWN", "none"],
      ["c", "UNKNOWN", "none"],
    ]);
    const model = new ScriptedModel("m", [[{ n: 1, label: "ADD_ON", matched_item: "" }, { n: 2, label: "REPAIR_OR_FEE", matched_item: "" }]]);
    const out = await askCloud(r, cloudLabeler(model));
    expect(out.verdicts.map((v) => v.label)).toEqual(["ON_SCHEDULE", "ADD_ON", "REPAIR_OR_FEE"]);
  });

  it("cloud_max_lines caps one call; the rest stays Not checked", async () => {
    const r = await routeOnDevice({ card: c, lines, device: null });
    const model = new ScriptedModel("m", [[{ n: 1, label: "ADD_ON", matched_item: "" }]]);
    const out = await askCloud(r, cloudLabeler(model), { maxLines: 1 });
    expect(out.cloud.request!.sent).toEqual(["b"]);
    expect(out.verdicts.map((v) => [v.line_id, v.label, v.source])).toEqual([
      ["a", "ON_SCHEDULE", "code"],
      ["b", "ADD_ON", "cloud"],
      ["c", "UNKNOWN", "none"],
    ]);
  });

  it("nothing waiting: no call", async () => {
    const r = await routeOnDevice({ card: c, lines: [lines[0]!], device: null });
    const model = new ScriptedModel("m", []);
    const out = await askCloud(r, cloudLabeler(model));
    expect(out.cloud.called).toBe(false);
    expect(model.prompts).toHaveLength(0);
  });

  it("the screen summary: totals per group and bytes sent", async () => {
    const sheet = [sheetLine("a", "Tire rotation", "$32.50"), sheetLine("b", "PKG B", "199.00"), sheetLine("c", "PKG C", "$ 49.95")];
    const r = await routeOnDevice({ card: c, lines: sheet.map((l) => ({ id: l.line_id, text: l.text })), device: null });
    const before = summarize(sheet, r.verdicts, "$281.45");
    expect(before.totals.by_label_cents).toEqual({ ON_SCHEDULE: 3250, ADD_ON: 0, REPAIR_OR_FEE: 0, UNKNOWN: 24895 });
    expect(before.bytes_sent).toBe(0);
    expect(before.totals.check).toBe("match");
    const model = new ScriptedModel("m", [[{ n: 1, label: "ADD_ON", matched_item: "" }, { n: 2, label: "ADD_ON", matched_item: "" }]]);
    const out = await askCloud(r, cloudLabeler(model));
    const after = summarize(sheet, out.verdicts, "$281.45", out.cloud);
    expect(after.totals.by_label_cents).toEqual({ ON_SCHEDULE: 3250, ADD_ON: 24895, REPAIR_OR_FEE: 0, UNKNOWN: 0 });
    expect(after.bytes_sent).toBe(new TextEncoder().encode(model.prompts[0]!).length);
    expect(after.lines_sent).toBe(2);
  });
});

describe("what never leaves the phone, and failures stay Not checked", () => {
  const c = card("lexus_rx-350_2024_20000");
  it("a line without a readable price (a name printed without a label) is not sent", async () => {
    const sheet = [sheetLine("n", "John Smith", ""), sheetLine("b", "PKG B", "$49.95")];
    const r = await routeOnDevice({ card: c, lines: routeLines(sheet), device: null });
    const model = new ScriptedModel("m", [[{ n: 1, label: "ADD_ON", matched_item: "" }]]);
    const out = await askCloud(r, cloudLabeler(model));
    expect(out.cloud.request!.sent).toEqual(["b"]);
    expect(out.cloud.request!.dropped).toEqual(["n"]);
    expect(model.prompts[0]).not.toContain("John");
    expect(out.verdicts.find((v) => v.line_id === "n")).toEqual({ line_id: "n", label: "UNKNOWN", source: "none" });
  });

  it("a request the last check refuses: no call, lines stay Not checked", async () => {
    const leaky = { ...c, items: [{ ...c.items[0]!, aliases: ["Call 555-010-2299"] }] };
    const r = await routeOnDevice({ card: leaky, lines: [{ id: "b", text: "PKG B" }], device: null });
    const model = new ScriptedModel("m", []);
    const out = await askCloud(r, cloudLabeler(model));
    expect(out.cloud.called).toBe(false);
    expect(out.cloud.error).toMatch(/^refused/);
    expect(model.prompts).toHaveLength(0);
    expect(out.verdicts).toEqual([{ line_id: "b", label: "UNKNOWN", source: "none" }]);
  });

  it("a negative line cap sends nothing", async () => {
    const r = await routeOnDevice({ card: c, lines: [{ id: "b", text: "PKG B" }], device: null });
    const model = new ScriptedModel("m", []);
    const out = await askCloud(r, cloudLabeler(model), { maxLines: -1 });
    expect(out.cloud.called).toBe(false);
    expect(model.prompts).toHaveLength(0);
  });

  it("no line of the measurement (1 536 OCR'd service lines) is taken for a header", () => {
    const rows = jsonl<{ id: string; text: string }>("strict-match.jsonl");
    expect(rows.filter((r) => isHeaderLine(r.text)).map((r) => `${r.id} ${r.text}`)).toEqual([]);
    const second = fixture<{ sheets: { lines: { text: string }[] }[] }>("sheets-h2.json").sheets.flatMap((s) => s.lines);
    expect(second.filter((l) => isHeaderLine(l.text)).map((l) => l.text)).toEqual([]);
  });
});

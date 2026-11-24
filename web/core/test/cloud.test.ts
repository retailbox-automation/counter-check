import { describe, expect, it } from "vitest";
import { buildCloudRequest, cardText, cloudLabeler, parseCloudAnswer, RULES_V2 } from "../src/cloud";
import { assertNothingPersonal, isHeaderLine, redact } from "../src/privacy";
import { askCloud, routeOnDevice, type LogEvent } from "../src/route";
import { card, fixture, ScriptedModel } from "./fixtures";

const golden = fixture<{ rules_v2: string; cases: any[] }>("cloud-request.json");

describe("cloud request — the prompt the measurement sent, byte for byte", () => {
  it("rules v2 equal the measured text", () => {
    expect(RULES_V2).toBe(golden.rules_v2);
  });

  it.each(golden.cases.map((c: any) => [c.card, c] as [string, any]))("%s", (_k, c: any) => {
    const req = buildCloudRequest(card(c.card), c.lines);
    expect(req.prompt).toBe(c.expect_prompt);
    expect(req.sent).toEqual(c.expect_sent);
    expect(req.dropped).toEqual(c.expect_dropped);
    expect(req.bytes.total).toBe(new TextEncoder().encode(c.expect_prompt).length);
  });

  it("card text lists due items with pages and inspection-only notes", () => {
    const t = cardText(card("lexus_rx-350_2024_20000"));
    expect(t.split("\n")[0]).toBe("FACTORY SCHEDULE CARD: 2024 Lexus RX 350, 20,000-mile service.");
    expect(t).toContain("- Routine inspections (also called: Multi-point inspection, MPI");
    expect(t).toContain("INSPECTION ONLY");
    expect(t).toContain("NOT DUE AT THIS MILEAGE:");
  });
});

describe("no VIN and no name leave the phone — in the request or in the logs", () => {
  const vin = "2T2BAMCA0RC000123";
  const lines = [
    { id: "h1", text: "Customer: Jane Q. Sample" },
    { id: "h2", text: `VIN: ${vin}` },
    { id: "h3", text: "RO# 48213   Advisor: Sam Example" },
    { id: "a", text: "PKG B" },
    { id: "b", text: `Fuel system cleaning for ${vin}` },
    { id: "c", text: "Call jane.sample@example.com or 555-010-2299" },
  ];

  it("the request body has none of them", async () => {
    const logs: LogEvent[] = [];
    const model = new ScriptedModel("gemini-3.5-flash-lite", [[{ n: 1, label: "ADD_ON", matched_item: "" }]]);
    const r = await routeOnDevice({ card: card("lexus_rx-350_2024_20000"), lines, device: null, log: (e) => logs.push(e) });
    expect(r.header).toEqual(["h1", "h2", "h3"]);
    const out = await askCloud(r, cloudLabeler(model), { log: (e) => logs.push(e) });
    expect(model.prompts).toHaveLength(1);
    const body = model.prompts[0]!;
    for (const secret of [vin, "Jane", "Sample", "Sam Example", "48213", "jane.sample@example.com", "555-010-2299"]) {
      expect(body).not.toContain(secret);
      expect(JSON.stringify(logs)).not.toContain(secret);
    }
    expect(body).toContain("Fuel system cleaning for [VIN]");
    expect(out.cloud.request!.sent).toEqual(["a", "b", "c"]);
  });

  it("logs carry counts only, never line text", async () => {
    const logs: LogEvent[] = [];
    const model = new ScriptedModel("m", [[]]);
    const r = await routeOnDevice({ card: card("lexus_rx-350_2024_20000"), lines, device: null, log: (e) => logs.push(e) });
    await askCloud(r, cloudLabeler(model), { log: (e) => logs.push(e) });
    const text = JSON.stringify(logs);
    for (const l of lines) expect(text).not.toContain(l.text);
    expect(text).not.toContain("PKG");
    for (const e of logs) for (const v of Object.values(e)) expect(["string", "number", "boolean"]).toContain(typeof v);
  });

  it("the last check refuses a request with a VIN, an e-mail or a phone number", () => {
    expect(() => assertNothingPersonal(`1. oil change ${vin}`)).toThrow(/VIN/);
    expect(() => assertNothingPersonal("1. a@b.co")).toThrow(/e-mail/);
    expect(() => assertNothingPersonal("1. (555) 010-2299")).toThrow(/phone/);
    expect(() => assertNothingPersonal("1. Oil & filter change, 0W-20, up to 5 qt")).not.toThrow();
  });
});

describe("header lines and redaction (shared/fixtures/privacy.json)", () => {
  const p = fixture<{ header: { text: string; header: boolean }[]; redact: { in: string; out: string }[] }>("privacy.json");
  it.each(p.header.map((h) => [h.text, h.header] as [string, boolean]))("%s -> header %s", (text, header) => {
    expect(isHeaderLine(text)).toBe(header);
  });
  it.each(p.redact.map((r) => [r.in, r.out] as [string, string]))("%s", (i, o) => {
    expect(redact(i)).toBe(o);
  });
});

describe("cloud answer parsing", () => {
  it("maps numbers to ids; ignores unknown numbers, bad labels and repeats", () => {
    const m = parseCloudAnswer(
      [
        { n: 1, label: "ADD_ON", matched_item: "" },
        { n: 1, label: "ON_SCHEDULE", matched_item: "x" },
        { n: 2, label: "MAYBE", matched_item: "" },
        { n: 7, label: "ADD_ON", matched_item: "" },
        "junk",
        { n: 3, label: "UNCLEAR", matched_item: "" },
      ],
      ["a", "b", "c"],
    );
    expect([...m.entries()]).toEqual([
      ["a", { label: "ADD_ON", matched_item: "" }],
      ["c", { label: "UNCLEAR", matched_item: "" }],
    ]);
    expect(parseCloudAnswer({ not: "an array" }, ["a"]).size).toBe(0);
  });

  it("an answer that did not come from the cloud is refused", async () => {
    const onDevice = { name: "x", generateJson: async () => ({ json: [], source: "on_device" as const }) };
    await expect(cloudLabeler(onDevice).label(buildCloudRequest(card("lexus_rx-350_2024_20000"), [{ id: "a", text: "PKG" }]))).rejects.toThrow(/on_device/);
  });
});

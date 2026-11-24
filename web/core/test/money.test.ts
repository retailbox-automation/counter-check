import { describe, expect, it } from "vitest";
import { formatCents, parsePrice } from "../src/price";
import { sheetLine } from "../src/sheet";
import { printedTotalCents, sheetTotals } from "../src/totals";
import { fixture } from "./fixtures";

interface PriceCase { in: string; cents: number | null; flag: string; min?: number; max?: number }

describe("price tokens -> integer cents (shared/fixtures/prices.json)", () => {
  const cases = fixture<{ cases: PriceCase[] }>("prices.json").cases;
  it.each(cases.map((c) => [c.in, c] as const))("%j", (_in, c) => {
    const p = parsePrice(c.in);
    expect(p.flag).toBe(c.flag);
    expect(p.cents).toBe(c.cents);
    if (c.min !== undefined) expect([p.min, p.max]).toEqual([c.min, c.max]);
  });

  it("$19.95 printed without its point is never taken as $19.95 or silently as $1,995", () => {
    const p = parsePrice("1995");
    expect(p).toEqual({ cents: 199500, flag: "no_decimal" });
  });

  it("formats cents", () => {
    expect(formatCents(123450)).toBe("$1,234.50");
    expect(formatCents(-1000)).toBe("-$10.00");
    expect(formatCents(5)).toBe("$0.05");
  });
});

interface TLine { id: string; text: string; price_token: string; label: "ON_SCHEDULE" | "ADD_ON" | "REPAIR_OR_FEE" | "UNKNOWN" }
interface TSheet {
  name: string;
  printed_total: string | null;
  lines: TLine[];
  expect: { menu_cents: number; by_label_cents: Record<string, number>; check: string; fixes: unknown[]; diff_cents?: number; unpriced?: string[] };
}

const totals = fixture<{ sheets: TSheet[]; tampered: TSheet[] }>("sheets-totals.json");

function run(s: TSheet) {
  const lines = s.lines.map((l) => ({ ...sheetLine(l.id, l.text, l.price_token), label: l.label }));
  return sheetTotals(lines, printedTotalCents(s.printed_total));
}

describe("sheet totals in integer cents and the printed-total check (shared/fixtures/sheets-totals.json)", () => {
  it.each([...totals.sheets, ...totals.tampered].map((s) => [s.name, s] as const))("%s", (_n, s) => {
    const t = run(s);
    expect(t.menu_cents).toBe(s.expect.menu_cents);
    expect(t.by_label_cents).toEqual(s.expect.by_label_cents);
    expect(t.check).toBe(s.expect.check);
    expect(t.fixes).toEqual(s.expect.fixes.map((f: any) => ({ line_id: f.id, from_cents: f.from_cents, to_cents: f.to_cents, reason: f.reason })));
    if (s.expect.diff_cents !== undefined) expect(t.diff_cents).toBe(s.expect.diff_cents);
    expect(t.unpriced).toEqual(s.expect.unpriced ?? []);
  });

  it("a price without its point that cannot reach the total stays as printed (mismatch, not a guess)", () => {
    const base = totals.sheets[0]!;
    const s: TSheet = { ...base, lines: base.lines.map((l, i) => (i === 3 ? { ...l, price_token: "7994" } : l)) };
    const t = run(s);
    expect(t.check).toBe("mismatch");
    expect(t.fixes).toEqual([]);
  });

  it("two ways to add up: no repair is applied", () => {
    const s: TSheet = {
      name: "ambiguous",
      printed_total: "$1,015.00",
      lines: [
        { id: "a", text: "Engine oil conditioner", price_token: "1000", label: "ADD_ON" },
        { id: "b", text: "Fuel additive", price_token: "1000", label: "ADD_ON" },
        { id: "c", text: "Shop supplies", price_token: "5.00", label: "REPAIR_OR_FEE" },
      ],
      expect: { menu_cents: 0, by_label_cents: {}, check: "", fixes: [] },
    };
    const t = run(s);
    expect(t.check).toBe("mismatch");
    expect(t.fixes).toEqual([]);
    expect(t.menu_cents).toBe(200500);
  });

  it("25 sheets of the second fixture set (shared/fixtures/sheets-h2.json): sums and the tampered total", () => {
    const s = fixture<{ sheets: { name: string; printed_total_cents: number; lines: { line_id: string; price_cents: number; label: TLine["label"] }[]; expect: any }[] }>("sheets-h2.json").sheets;
    expect(s).toHaveLength(25);
    for (const sh of s) {
      const t = sheetTotals(sh.lines.map((l) => ({ ...l, price_flag: "ok" as const })), sh.printed_total_cents);
      expect({ menu: t.menu_cents, by: t.by_label_cents, check: t.check, diff: t.diff_cents }).toEqual({ menu: sh.expect.menu_cents, by: sh.expect.by_label_cents, check: sh.expect.check, diff: sh.expect.diff_cents });
    }
    expect(s.filter((x) => x.expect.check === "mismatch").map((x) => x.expect.diff_cents)).toEqual([9999]);
  });

  it("printed total must be a readable amount", () => {
    expect(printedTotalCents("$1,486.78")).toBe(148678);
    expect(printedTotalCents("148678")).toBeNull();
    expect(printedTotalCents(null)).toBeNull();
  });
});

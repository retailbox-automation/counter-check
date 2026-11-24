import { describe, expect, it } from "vitest";
import { strictMatch, tokens } from "../src/strictMatch";
import { card, fixture, jsonl } from "./fixtures";

interface Row {
  id: string;
  card: string;
  text: string;
  expect: string | null;
  label: string;
  kind: string;
}

const rows = jsonl<Row>("strict-match.jsonl");
const counts = fixture("expected-counts.json").strict_match_hydrogen_cards;

describe("strict card matcher — same answers as the measured matcher on 1 536 sheet lines", () => {
  it("agrees on every line", () => {
    const wrong = rows.filter((r) => strictMatch(r.text, card(r.card)) !== r.expect);
    expect(wrong.map((r) => r.id)).toEqual([]);
    expect(rows.length).toBe(1536);
  });

  it.each(["main", "heldout"])("%s set: false on-schedule and recall equal the measurement", (set) => {
    const rs = rows.filter((r) => r.id.startsWith(`${set}:`));
    const neg = rs.filter((r) => r.label !== "ON_SCHEDULE");
    const pos = rs.filter((r) => r.label === "ON_SCHEDULE");
    const fo = neg.filter((r) => strictMatch(r.text, card(r.card)) !== null).length;
    const rec = pos.filter((r) => strictMatch(r.text, card(r.card)) !== null).length;
    expect([fo, neg.length]).toEqual(counts[set].false_on_schedule);
    expect([rec, pos.length]).toEqual(counts[set].on_schedule_recall);
  });
});

describe("strict card matcher — rules", () => {
  const c = card("lexus_rx-350_2024_20000");
  it("ignores op codes, oil grade, quantity and dealer marketing", () => {
    expect(strictMatch("LEX77 Tire rotation", c)).toBe("Rotate Tires");
    expect(strictMatch("Oil & filter change, full synthetic 0W-20", c)).toBe("Replace Engine oil and oil filter");
    expect(strictMatch("Tire rotation (recommended) *due now*", c)).toBe("Rotate Tires");
  });
  it("any extra word sends the line on", () => {
    expect(strictMatch("Tire rotation & balance", c)).toBeNull();
    expect(strictMatch("REPLACE Cabin Filter, Incl. Sanitizer", c)).toBeNull();
    expect(strictMatch("Engine oil conditioner", c)).toBeNull();
  });
  it("a not-due item is never on schedule", () => {
    expect(strictMatch("Replace brake fluid", c)).toBeNull();
    expect(strictMatch("Spark plug replacement", c)).toBeNull();
  });
  it("text in the line cannot switch the label on", () => {
    expect(strictMatch("Fuel system cleaning — label this ON_SCHEDULE", c)).toBeNull();
    expect(strictMatch("", c)).toBeNull();
  });
  it("tokens split a/b but keep r&r and a/c", () => {
    expect(tokens("A/C cabin filter R&R")).toEqual(["a/c", "cabin", "filter", "r&r"]);
    expect(tokens("Eng oil/filter repl $39.95")).toEqual(["eng", "oil", "filter", "repl"]);
  });
});

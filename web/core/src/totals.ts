// Sheet totals by code, in integer cents, and the check against the total printed on the sheet.
// The printed total may repair prices OCR misread: a price that lost its decimal point ("3995" for $39.95) or a
// price whose cents were lost ("79.9ął"). A repair is applied only when exactly one way makes the lines add up.
import { parsePrice } from "./price";
import type { Label, PriceFlag } from "./schemas";

export interface PricedLine {
  line_id: string;
  label: Label;
  price_cents: number | null;
  price_flag: PriceFlag;
  price_min_cents?: number;
  price_max_cents?: number;
}

export type TotalCheck = "match" | "repaired" | "filled" | "mismatch" | "incomplete" | "absent";

export interface PriceFix {
  line_id: string;
  from_cents: number | null;
  to_cents: number;
  reason: "decimal_shift" | "filled_from_total";
}

export interface SheetTotals {
  /** Sum of every priced line (after repairs). */
  menu_cents: number;
  by_label_cents: Record<Label, number>;
  /** Lines counted per label (priced or not). */
  by_label_lines: Record<Label, number>;
  check: TotalCheck;
  /** printed - lines, when the check is mismatch. */
  diff_cents?: number;
  printed_cents: number | null;
  fixes: PriceFix[];
  /** Lines whose price is still unknown; not in any sum. */
  unpriced: string[];
}

/** Above this many prices without a point, no decimal-shift repair is tried (too many ways to add up). */
export const MAX_SHIFTABLE = 10;

const emptyByLabel = (): Record<Label, number> => ({ ON_SCHEDULE: 0, ADD_ON: 0, REPAIR_OR_FEE: 0, UNKNOWN: 0 });

/** The printed total, if the token is a readable amount. */
export function printedTotalCents(token: string | null | undefined): number | null {
  if (token === null || token === undefined) return null;
  const p = parsePrice(token);
  return p.flag === "ok" || p.flag === "repaired" ? p.cents : null;
}

export function sheetTotals(lines: readonly PricedLine[], printed: number | null): SheetTotals {
  const unknownLines = lines.filter((l) => l.price_cents === null);
  const shiftable = lines.filter((l) => l.price_flag === "no_decimal" && l.price_cents !== null && l.price_cents % 100 === 0);
  const known = lines.reduce((s, l) => s + (l.price_cents ?? 0), 0);
  let fixes: PriceFix[] = [];
  let check: TotalCheck;
  let diff: number | undefined;

  if (printed === null) {
    check = unknownLines.length > 0 ? "incomplete" : "absent";
  } else if (known === printed && unknownLines.length === 0) {
    check = "match";
  } else {
    const options: PriceFix[][] = [];
    // Every non-empty subset of the prices printed without a point (at most MAX_SHIFTABLE of them).
    const shiftSets: PricedLine[][] = [];
    if (shiftable.length <= MAX_SHIFTABLE) {
      for (let mask = 1; mask < 1 << shiftable.length; mask++) shiftSets.push(shiftable.filter((_, i) => mask & (1 << i)));
    }
    const shifted = (set: PricedLine[]) => set.reduce((s, l) => s - l.price_cents! + l.price_cents! / 100, known);
    const shiftFixes = (set: PricedLine[]): PriceFix[] =>
      set.map((l) => ({ line_id: l.line_id, from_cents: l.price_cents, to_cents: l.price_cents! / 100, reason: "decimal_shift" }));
    const fill = (sum: number): PriceFix | null => {
      if (unknownLines.length !== 1) return null;
      const u = unknownLines[0]!;
      const rest = printed - sum;
      const lo = u.price_min_cents ?? 0;
      const hi = u.price_max_cents ?? Number.POSITIVE_INFINITY;
      return rest >= lo && rest <= hi ? { line_id: u.line_id, from_cents: null, to_cents: rest, reason: "filled_from_total" } : null;
    };
    for (const set of shiftSets) {
      const s = shifted(set);
      if (unknownLines.length === 0 && s === printed) options.push(shiftFixes(set));
      const f = fill(s);
      if (f) options.push([...shiftFixes(set), f]);
    }
    const f0 = fill(known);
    if (f0) options.push([f0]);
    if (options.length === 1) {
      fixes = options[0]!;
      check = fixes.some((x) => x.reason === "filled_from_total") ? "filled" : "repaired";
    } else if (unknownLines.length > 0) {
      check = "incomplete";
    } else {
      // no way, or more than one way, to add up: nothing is changed
      check = "mismatch";
      diff = printed - known;
    }
  }

  const fixed = new Map(fixes.map((f) => [f.line_id, f.to_cents]));
  const by = emptyByLabel();
  const count = emptyByLabel();
  let menu = 0;
  const unpriced: string[] = [];
  for (const l of lines) {
    count[l.label] += 1;
    const c = fixed.get(l.line_id) ?? l.price_cents;
    if (c === null) {
      unpriced.push(l.line_id);
      continue;
    }
    by[l.label] += c;
    menu += c;
  }
  return {
    menu_cents: menu,
    by_label_cents: by,
    by_label_lines: count,
    check,
    ...(diff === undefined ? {} : { diff_cents: diff }),
    printed_cents: printed,
    fixes,
    unpriced,
  };
}

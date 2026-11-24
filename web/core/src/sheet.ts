// From read lines to what a screen shows: lines with prices in cents, verdicts, totals per group and how much left
// the phone.
import type { CloudStep } from "./route";
import { parsePrice } from "./price";
import type { LineVerdict, SheetLine } from "./schemas";
import { printedTotalCents, sheetTotals, type SheetTotals } from "./totals";

export function sheetLine(line_id: string, text: string, priceToken: string): SheetLine {
  const p = parsePrice(priceToken);
  const l: SheetLine = { line_id, text, price_cents: p.cents, price_flag: p.flag };
  if (p.min !== undefined) l.price_min_cents = p.min;
  if (p.max !== undefined) l.price_max_cents = p.max;
  return l;
}

export interface SheetSummary {
  totals: SheetTotals;
  /** Bytes the cloud step sent (0 if it was not called). */
  bytes_sent: number;
  lines_sent: number;
}

/** Totals per label from the verdicts; header lines (no verdict) are not part of the sheet. */
export function summarize(lines: readonly SheetLine[], verdicts: readonly LineVerdict[], printedTotal: string | null, cloud?: CloudStep): SheetSummary {
  const byId = new Map(verdicts.map((v) => [v.line_id, v]));
  const priced = lines.flatMap((l) => {
    const v = byId.get(l.line_id);
    if (!v) return [];
    return [{ ...l, label: v.label }];
  });
  return {
    totals: sheetTotals(priced, printedTotalCents(printedTotal)),
    bytes_sent: cloud?.called && cloud.request ? cloud.request.bytes.total : 0,
    lines_sent: cloud?.called && cloud.request ? cloud.request.sent.length : 0,
  };
}

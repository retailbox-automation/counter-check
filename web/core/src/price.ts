// Price tokens -> integer cents, by code. The amount is never guessed: a token that lost its decimal point
// ("1995" for $19.95) keeps the printed value with flag no_decimal, and a token whose cents were lost keeps a range
// (flag partial). The sheet total check (totals.ts) may resolve both against the printed total.
import type { PriceFlag } from "./schemas";

export interface ParsedPrice {
  cents: number | null;
  flag: PriceFlag;
  min?: number;
  max?: number;
}

const FREE = /^(n\/?c|incl\.?|included|no\s*charge|free)$/i;
// Dollars: ASCII digits only, at most 9 of them (a longer number is a barcode or a part number, not a price).
const DOLLARS = "([0-9]{1,3}(?:,[0-9]{3}){1,2}|[0-9]{1,9})";
const MONEY = new RegExp(`^${DOLLARS}\\.([0-9]{2})$`);
const INTEGER = new RegExp(`^${DOLLARS}$`);
const ONE_CENT_DIGIT = new RegExp(`^${DOLLARS}\\.([0-9])$`);
const NO_CENTS = new RegExp(`^${DOLLARS}\\.$`);
/** ASCII letters OCR returns for digits. */
const LOOKALIKE: Record<string, string> = { O: "0", o: "0", I: "1", l: "1", "|": "1", "!": "1", S: "5", s: "5", B: "8", Z: "2" };

const dollars = (s: string) => Number(s.replace(/,/g, ""));

export function parsePrice(raw: string): ParsedPrice {
  let s = raw.trim();
  if (s === "") return { cents: null, flag: "missing" };
  if (FREE.test(s)) return { cents: 0, flag: "free" };
  let sign = 1;
  if (/^\(.*\)$/.test(s)) {
    sign = -1;
    s = s.slice(1, -1).trim();
  }
  if (s.startsWith("-")) {
    sign = -1;
    s = s.slice(1).trim();
  }
  s = s.replace(/^\$\s*/, "");
  const signed = (c: number) => (c === 0 ? 0 : sign * c);

  let m = MONEY.exec(s);
  if (m) return { cents: signed(dollars(m[1]!) * 100 + Number(m[2])), flag: "ok" };

  // Repairs: each keeps the amount certain or leaves it unresolved.
  let t = s;
  t = t.replace(/[^\x00-\x7F]+$/u, ""); // non-ASCII noise after the number ("24.99ł", "123.5ął")
  const lostCents = NO_CENTS.exec(t); // "79." — the cents were lost, not a stray dot
  if (lostCents) {
    const lo = dollars(lostCents[1]!) * 100;
    return partial(lo, lo + 99, sign);
  }
  t = t.replace(/[.,:;'`·]+$/, ""); // trailing punctuation ("$19.95.")
  t = t.replace(/^[.,:;'`·]+/, ""); // leading punctuation (".272.00")
  t = t.replace(/^[Ss]\s?(?=[0-9])/, ""); // a dollar sign read as the letter S ("S1,144.80"): "$", not "5"
  if (/[0-9]/.test(t) && /^[0-9OoIl|!SsBZ.,\s]+$/.test(t)) t = t.replace(/[OoIl|!SsBZ]/g, (c) => LOOKALIKE[c] ?? c);
  t = t.replace(/^([0-9]+),([0-9]{2})$/, "$1.$2"); // decimal comma ("19,95")
  t = t.replace(/^([0-9]{1,4}) ([0-9]{2})$/, "$1.$2"); // space for the decimal point ("19 95")
  const repaired = t !== s;

  m = MONEY.exec(t);
  if (m) return { cents: signed(dollars(m[1]!) * 100 + Number(m[2])), flag: repaired ? "repaired" : "ok" };
  m = INTEGER.exec(t);
  if (m) return { cents: signed(dollars(m[1]!) * 100), flag: "no_decimal" };
  m = ONE_CENT_DIGIT.exec(t);
  if (m) {
    const lo = dollars(m[1]!) * 100 + Number(m[2]) * 10;
    return partial(lo, lo + 9, sign);
  }
  m = NO_CENTS.exec(t);
  if (m) {
    const lo = dollars(m[1]!) * 100;
    return partial(lo, lo + 99, sign);
  }
  return { cents: null, flag: "unreadable" };
}

function partial(lo: number, hi: number, sign: number): ParsedPrice {
  return sign < 0 ? { cents: null, flag: "partial", min: -hi, max: -lo } : { cents: null, flag: "partial", min: lo, max: hi };
}

/** "$1,234.50", "-$10.00" — for messages and tests; screens format on their own. */
export function formatCents(cents: number): string {
  const neg = cents < 0;
  const a = Math.abs(Math.round(cents));
  const whole = Math.floor(a / 100)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return `${neg ? "-" : ""}$${whole}.${(a % 100).toString().padStart(2, "0")}`;
}

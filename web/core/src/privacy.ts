// What may leave the phone. Header lines of a repair order (customer, VIN, RO, advisor, contact, odometer) are not
// service lines: they are dropped before routing and never sent. Inside a service line a VIN, an e-mail address or a
// phone number is replaced by a mark. The cloud request is checked once more right before it is sent.

const VIN = /\b[A-HJ-NPR-Z0-9]{17}\b/gi;
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const PHONE = /(?:\+?1[\s.-]?)?(?:\(\d{3}\)|\b\d{3})[\s.-]?\d{3}[\s.-]\d{4}\b/g;

const HEADER: RegExp[] = [
  /^(?:customer|cust\.?)\b(?:\s*name)?\s*[:#\-–]?\s*\S/i,
  /^(?:owner|name)\b\s*[:#\-–]\s*\S/i,
  /\bvin\b\s*(?:#|no\.?)?\s*[:#.]?\s*(?=[A-HJ-NPR-Z]*\d)[A-HJ-NPR-Z0-9]{6,17}\b/i,
  /^(?:r\.?\s?o\.?|repair\s+order)(?:\s*#|\s*no\.?|\s*number)?\s*[:#]?\s*\d/i,
  /\b(?:service\s+)?advisor\s*[:#\-–]/i,
  /^(?:phone|tel|cell|mobile)\b\.?\s*[:#]?\s*[\d(+]/i,
  /^(?:e-?mail)\s*[:#]/i,
  /^(?:address|addr\.?)\s*[:#]/i,
  /^(?:license(?:\s+plate)?|plate|tag)\s*(?:#|no\.?)?\s*[:#]?\s*(?=[A-Z]*\d)[A-Z0-9]{2,}/i,
  /^(?:odometer|odo|mileage\s+(?:in|out)|miles\s+in)\b/i,
  /^date\s*[:#]/i,
];

function isVin(s: string): boolean {
  return /\d/.test(s) && /[A-Z]/i.test(s);
}

/** True for a header field of the repair order (not a service line). */
export function isHeaderLine(text: string): boolean {
  const t = text.trim();
  if (HEADER.some((re) => re.test(t))) return true;
  // the whole line is a VIN, an e-mail address or a phone number
  const bare = t.replace(/[\s:#.,;()\-–]+/g, "");
  if (new RegExp(`^(?:${VIN.source})$`, "i").test(bare) && isVin(bare)) return true;
  if (new RegExp(`^(?:${EMAIL.source})$`).test(t)) return true;
  return new RegExp(`^(?:${PHONE.source})$`).test(t);
}

/** Replaces a VIN, an e-mail and a phone number inside a service line. */
export function redact(text: string): string {
  return text
    .replace(VIN, (m) => (isVin(m) ? "[VIN]" : m))
    .replace(EMAIL, "[EMAIL]")
    .replace(PHONE, "[PHONE]");
}

/** Throws if a VIN, an e-mail address or a phone number is in the text about to leave the phone. */
export function assertNothingPersonal(body: string): void {
  for (const m of body.match(VIN) ?? []) if (isVin(m)) throw new Error("a VIN must not leave the phone");
  if (new RegExp(EMAIL.source).test(body)) throw new Error("an e-mail address must not leave the phone");
  if (new RegExp(PHONE.source).test(body)) throw new Error("a phone number must not leave the phone");
}

export interface SplitLines<T> {
  service: T[];
  header: T[];
}

export function splitHeader<T extends { text: string }>(lines: readonly T[]): SplitLines<T> {
  const service: T[] = [];
  const header: T[] = [];
  for (const l of lines) (isHeaderLine(l.text) ? header : service).push(l);
  return { service, header };
}

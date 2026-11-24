// What may leave the phone. Header lines of a repair order (customer, VIN, RO, advisor, contact, odometer) are not
// service lines: they are dropped before routing and never sent. Inside a service line a VIN, an e-mail address or a
// phone number is replaced by a mark. The cloud request is checked once more right before it is sent.

// A VIN as OCR may read it: 17 letters and digits (O, I, Q included — OCR confuses them with 0 and 1).
const VIN = /\b[A-Z0-9]{17}\b/gi;
// "VIN" followed by something with a digit: "VIN: 1HG…", "VIN1HG…", "VIN 1HG CM826 …" (not "VIN etching").
const VIN_LABEL = /\bvin(?=[\s:#.\-]*[A-Z0-9]*[0-9])/i;
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g;
const PHONE = /(?:\+?1[\s.-]?)?(?:\([0-9]{3}\)|\b[0-9]{3})[\s.-]?[0-9]{3}[\s.-]?[0-9]{4}\b|\+[0-9][0-9\s().-]{7,}[0-9]/g;

const HEADER: RegExp[] = [
  /^(?:customer|cust\.?)(?:\s+name)?\s*[:#\-–]\s*\S/i,
  /^customer\s+name\b/i,
  /^(?:owner|name)\b\s*[:#\-–]\s*\S/i,
  /^(?:bill(?:ed)?\s+to|sold\s+to|ship\s+to|attn\.?|(?:service\s+)?writer)\b\s*[:#\-–]?\s*\S/i,
  VIN_LABEL,
  /^(?:ro|r\.\s?o\.?|repair\s+order)(?:\s*#|\s*no\.?|\s*number)?\s*[:#]?\s*[0-9]{3,}/i,
  /(?:^|\s)(?:service\s+)?advisor(?:\s*[:#]|\s+[-–]\s+)\s*\S/i,
  /^(?:phone|tel|cell|mobile)\b\.?\s*[:#]?\s*[0-9(+]/i,
  /^(?:e-?mail)\s*[:#]/i,
  /^(?:address|addr\.?)\s*[:#]/i,
  /^[0-9]{1,6}\s+(?:[A-Za-z0-9.'-]+\s+){0,4}(?:st|street|ave|avenue|rd|road|blvd|boulevard|dr|drive|ln|lane|way|ct|court|hwy|highway|pkwy|parkway|pl|place)\b/i,
  /\b[A-Z]{2}\s+[0-9]{5}(?:-[0-9]{4})?\b/,
  /^(?:license(?:\s+plate)?|plate|tag)\s*(?:#|no\.?)?\s*[:#]?\s*(?=[A-Z]*[0-9])[A-Z0-9]{2,}/i,
  /^(?:odometer|odo|mileage\s+(?:in|out)|miles\s+in)\b/i,
  /^date\s*[:#]/i,
];

/** A 17-character run counts as a VIN when it has at least 6 digits (a VIN ends in a serial number; words
 *  glued together by OCR, like "LEX77Tirerotation", do not). */
function isVin(s: string): boolean {
  return (s.match(/[0-9]/g) ?? []).length >= 6;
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
  if (VIN_LABEL.test(body)) throw new Error("a VIN must not leave the phone");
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

// The cloud step: one Gemini call per sheet (Firebase AI Logic) for the lines the phone could not decide.
// The request carries the schedule card (public factory data), the labelling rules and the unclear line texts —
// never the sheet header (customer, VIN, RO, advisor). The prompt is the one the core measurement sent
// (card v2 + rules v2 + numbered lines); shared/fixtures/cloud-request.json holds it byte for byte.
import type { JsonModel } from "./model";
import { assertNothingPersonal, isHeaderLine, redact } from "./privacy";
import { CLOUD_LABELS, CloudAnswerEntry, type ScheduleCard } from "./schemas";

export const RULES_V2 = `You check lines of a car dealer's service sheet against the factory maintenance schedule card above.
Label each line:
- ON_SCHEDULE: every part of the line is one of the DUE NOW services. Words about grade, quantity or wording do not change that: "full synthetic", "0W-20", "up to 5 qt", "svc", "service", "R&R", "chg", "replace", "perform", op codes. Any inspection, check, top-off of fluids, measuring, or road test is part of "Routine inspections" when that is DUE NOW.
- ADD_ON: the line includes anything that is not a DUE NOW service: a product, additive, conditioner, chemical, treatment, cleaning, flush, sanitizer, protection, plan, nitrogen, balancing, or a service listed as NOT DUE AT THIS MILEAGE; also a DUE NOW service bundled with such an extra ("w/", "+", "incl.", "pkg", "bundle"). Dealer words like "recommended", "factory recommended" or "due now" do not make a line scheduled.
- REPAIR_OR_FEE: a repair or a part replaced because of wear or a fault (brake pads, rotors, tires, alignment, battery, wiper blades, belts, sensors, struts, gaskets), a diagnosis or software update, or a fee or charge.
- UNCLEAR: you cannot tell what the line is.
matched_item: the DUE NOW service name the line contains, or "" if none.`;

const INSPECTION_ONLY = " — INSPECTION ONLY: servicing, flushing, changing or replacing any inspected part or fluid is NOT due";

const thousands = (n: number) => Math.trunc(n).toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");

/** The card as the model reads it (same text on the device and in the cloud). */
export function cardText(c: ScheduleCard): string {
  const out = [`FACTORY SCHEDULE CARD: ${c.year} ${c.make} ${c.model}, ${thousands(c.mileage)}-mile service.`, "DUE NOW:"];
  for (const it of c.items) {
    const al = it.aliases.length ? ` (also called: ${it.aliases.slice(0, 8).join(", ")})` : "";
    const insp = /inspect/i.test(it.name) ? INSPECTION_ONLY : "";
    const page = it.page === null ? "" : ` [page ${it.page}]`;
    out.push(`- ${it.name}${al}${insp}${page}`);
  }
  if (c.not_this_interval.length) {
    out.push("NOT DUE AT THIS MILEAGE:");
    for (const it of c.not_this_interval) {
      const al = it.aliases.length ? ` (also called: ${it.aliases.slice(0, 5).join(", ")})` : "";
      const nd = it.next_due_mileage ? ` — next due at ${thousands(it.next_due_mileage)} miles` : "";
      out.push(`- ${it.name}${al}${nd}`);
    }
  }
  return out.join("\n");
}

/** Response schema of the measured cloud call (Gemini REST form). firebase.ts turns it into firebase/ai Schema. */
export const CLOUD_RESPONSE_SCHEMA = {
  type: "ARRAY",
  items: {
    type: "OBJECT",
    properties: {
      n: { type: "INTEGER" },
      label: { type: "STRING", enum: [...CLOUD_LABELS] },
      matched_item: { type: "STRING" },
    },
    required: ["n", "label", "matched_item"],
  },
} as const;

export interface CloudRequest {
  prompt: string;
  /** Line ids in the order they are numbered in the prompt (n = index + 1). */
  sent: string[];
  /** Header lines and lines without a price, removed before sending. */
  dropped: string[];
  /** UTF-8 size of what leaves the phone: the whole prompt, and the line texts alone. */
  bytes: { total: number; lines: number };
}

const utf8 = (s: string) => new TextEncoder().encode(s).length;

export function buildCloudRequest(card: ScheduleCard, lines: readonly { id: string; text: string; priced?: boolean }[]): CloudRequest {
  const sent: { id: string; text: string }[] = [];
  const dropped: string[] = [];
  for (const l of lines) {
    if (l.priced === false || isHeaderLine(l.text)) dropped.push(l.id);
    else sent.push({ id: l.id, text: redact(l.text) });
  }
  const numbered = sent.map((l, i) => `${i + 1}. ${l.text}`).join("\n");
  const prompt = `${cardText(card)}\n\n${RULES_V2}\n\nLINES:\n${numbered}\n\nReturn one entry per line number.`;
  assertNothingPersonal(prompt);
  return { prompt, sent: sent.map((l) => l.id), dropped, bytes: { total: utf8(prompt), lines: utf8(numbered) } };
}

export interface CloudLineAnswer {
  label: (typeof CLOUD_LABELS)[number];
  matched_item: string;
}

/** Answers by line id. Entries with an unknown number, a bad label or a repeated number are ignored. */
export function parseCloudAnswer(json: unknown, sent: readonly string[]): Map<string, CloudLineAnswer> {
  const out = new Map<string, CloudLineAnswer>();
  if (!Array.isArray(json)) return out;
  for (const e of json) {
    const p = CloudAnswerEntry.safeParse(e);
    if (!p.success) continue;
    const id = sent[p.data.n - 1];
    if (id === undefined || out.has(id)) continue;
    out.set(id, { label: p.data.label, matched_item: p.data.matched_item });
  }
  return out;
}

export interface CloudLabeler {
  readonly model: string;
  label(req: CloudRequest): Promise<Map<string, CloudLineAnswer>>;
}

/** The cloud labeler over a JSON model (Firebase AI Logic in the app, a scripted model in tests). */
export function cloudLabeler(model: JsonModel): CloudLabeler {
  return {
    model: model.name,
    async label(req) {
      const res = await model.generateJson(req.prompt, CLOUD_RESPONSE_SCHEMA);
      if (res.source !== "in_cloud") throw new Error(`cloud step answered from ${res.source}`);
      return parseCloudAnswer(res.json, req.sent);
    },
  };
}

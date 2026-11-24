// Route H2 of the core measurement (hybrid.py), in two steps so the cloud runs only when the user asks for it:
//   1. on the phone: the strict card match says ON_SCHEDULE; otherwise the on-device model keeps ADD_ON and
//      REPAIR_OR_FEE; its ON_SCHEDULE without the strict match, UNKNOWN, UNCLEAR and failures wait for the cloud;
//   2. the cloud (one call for all waiting lines of the sheet): its answer is final for those lines
//      (UNCLEAR -> UNKNOWN). Not asked, offline or failing: the lines stay UNKNOWN with source none.
// On the device ON_SCHEDULE comes only from the strict code, never from the model.
import { buildCloudRequest, type CloudLabeler, type CloudRequest } from "./cloud";
import type { DeviceLabeler } from "./model";
import { splitHeader } from "./privacy";
import type { Label, LineVerdict, ScheduleCard, SheetLine } from "./schemas";
import { findItem, strictMatch } from "./strictMatch";

/** Events carry counts and timings only — never line text, names or numbers from the sheet. */
export type LogEvent = { event: string } & Record<string, string | number | boolean>;
export type Logger = (e: LogEvent) => void;

export type Matcher = (text: string, card: ScheduleCard) => string | null;

export interface Line {
  id: string;
  text: string;
  /** false: the line has no readable price — never sent to the cloud (a name or note printed without a label). */
  priced?: boolean;
}

/** Sheet lines as the router takes them. */
export function routeLines(lines: readonly SheetLine[]): Line[] {
  return lines.map((l) => ({ id: l.line_id, text: l.text, priced: l.price_flag !== "missing" && l.price_flag !== "unreadable" }));
}

export interface DeviceRoute {
  card: ScheduleCard;
  verdicts: LineVerdict[];
  /** Lines waiting for the cloud, in sheet order. */
  pending: Line[];
  /** Header lines (customer, VIN, ...) removed from the sheet. */
  header: string[];
}

function verdict(card: ScheduleCard, id: string, label: Label, source: LineVerdict["source"], matched?: string): LineVerdict {
  const v: LineVerdict = { line_id: id, label, source };
  if (matched) {
    v.matched_item = matched;
    const page = findItem(card.items, matched)?.page;
    if (page) v.page = page;
  }
  return v;
}

export async function routeOnDevice(input: {
  card: ScheduleCard;
  lines: readonly Line[];
  device: DeviceLabeler | null;
  matcher?: Matcher;
  log?: Logger;
}): Promise<DeviceRoute> {
  const { card, device } = input;
  const matcher = input.matcher ?? strictMatch;
  const { service, header } = splitHeader(input.lines);
  const verdicts: LineVerdict[] = [];
  const pending: Line[] = [];
  let code = 0;
  let onDevice = 0;
  let deviceErrors = 0;
  for (const l of service) {
    const m = matcher(l.text, card);
    if (m) {
      verdicts.push(verdict(card, l.id, "ON_SCHEDULE", "code", m));
      code += 1;
      continue;
    }
    if (device) {
      try {
        const a = await device.label({ id: l.id, text: l.text }, card);
        if (a.label === "ADD_ON" || a.label === "REPAIR_OR_FEE") {
          verdicts.push(verdict(card, l.id, a.label, "device", a.matched_item || undefined));
          onDevice += 1;
          continue;
        }
      } catch {
        deviceErrors += 1;
      }
    }
    verdicts.push({ line_id: l.id, label: "UNKNOWN", source: "none" });
    pending.push(l);
  }
  input.log?.({ event: "device_route", lines: service.length, header: header.length, code, device: onDevice, pending: pending.length, device_errors: deviceErrors });
  return { card, verdicts, pending, header: header.map((h) => h.id) };
}

/** Error class, code and HTTP status only — an error message may echo the request, so it is never kept. */
export function errorCode(e: unknown): string {
  if (!(e instanceof Error)) return "error";
  const x = e as Error & { code?: unknown; customErrorData?: { status?: unknown; statusText?: unknown } };
  const parts = [e.name];
  if (typeof x.code === "string") parts.push(x.code);
  if (typeof x.customErrorData?.status === "number") parts.push(String(x.customErrorData.status));
  if (typeof x.customErrorData?.statusText === "string") parts.push(x.customErrorData.statusText.slice(0, 40));
  return parts.join(" ");
}

export interface CloudStep {
  called: boolean;
  request?: CloudRequest;
  error?: string;
  ms?: number;
}

/** Sends the waiting lines (at most `maxLines`, Remote Config cloud_max_lines) in one call; returns the updated verdicts. */
export async function askCloud(
  route: DeviceRoute,
  cloud: CloudLabeler,
  opts: { maxLines?: number; log?: Logger } = {},
): Promise<{ verdicts: LineVerdict[]; cloud: CloudStep }> {
  const log = opts.log;
  if (route.pending.length === 0) return { verdicts: route.verdicts, cloud: { called: false } };
  let request: CloudRequest;
  try {
    request = buildCloudRequest(route.card, route.pending.slice(0, Math.max(0, opts.maxLines ?? route.pending.length)));
  } catch (e) {
    return { verdicts: route.verdicts, cloud: { called: false, error: `refused: ${errorCode(e)}` } };
  }
  if (request.sent.length === 0) return { verdicts: route.verdicts, cloud: { called: false, request } };
  const t0 = Date.now();
  let answers: Awaited<ReturnType<CloudLabeler["label"]>>;
  try {
    answers = await cloud.label(request);
  } catch (e) {
    const error = errorCode(e);
    log?.({ event: "cloud_call", ok: false, sent: request.sent.length, bytes: request.bytes.total, ms: Date.now() - t0, model: cloud.model });
    return { verdicts: route.verdicts, cloud: { called: true, request, error, ms: Date.now() - t0 } };
  }
  const ms = Date.now() - t0;
  const verdicts = route.verdicts.map((v) => {
    const a = answers.get(v.line_id);
    if (!a || v.source !== "none") return v;
    return a.label === "UNCLEAR" ? verdict(route.card, v.line_id, "UNKNOWN", "cloud") : verdict(route.card, v.line_id, a.label, "cloud", a.matched_item || undefined);
  });
  log?.({ event: "cloud_call", ok: true, sent: request.sent.length, answered: answers.size, bytes: request.bytes.total, ms, model: cloud.model });
  return { verdicts, cloud: { called: true, request, ms } };
}

/** Both steps at once (tests, batch runs). `cloudAllowed` = the user asked for it and the cloud switch is on. */
export async function routeSheet(input: {
  card: ScheduleCard;
  lines: readonly Line[];
  device: DeviceLabeler | null;
  cloud: CloudLabeler | null;
  cloudAllowed: boolean;
  maxCloudLines?: number;
  matcher?: Matcher;
  log?: Logger;
}): Promise<{ verdicts: LineVerdict[]; cloud: CloudStep; header: string[] }> {
  const r = await routeOnDevice(input);
  if (!input.cloud || !input.cloudAllowed) return { verdicts: r.verdicts, cloud: { called: false }, header: r.header };
  const c = await askCloud(r, input.cloud, { maxLines: input.maxCloudLines, log: input.log });
  return { ...c, header: r.header };
}

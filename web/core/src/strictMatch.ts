// Strict card matcher: code, no model, no add-on word list. A line is ON_SCHEDULE only when it names a DUE NOW item
// of the card (its name or one of its aliases) and nothing else, apart from neutral words (verbs, oil grade,
// quantity, operation codes, dealer marketing such as "recommended" or "due now"). Anything else returns null and the
// line goes on to the model. Port of the measured matcher (core measurement, approach D0); shared/fixtures/strict-match.jsonl
// holds its answers on 1 536 sheet lines and both ports must agree with every one.
import type { ScheduleCard } from "./schemas";

const NEUTRAL = new Set(
  `replace replacement r&r change chg changed perform install service svc services new set of the a and & w with
synthetic syn full semi blend conventional oil-grade qt qts quart quarts up to 4 four all wheel wheels per spec
recommended factory mfr mfr. suggested due now maint maintenance scheduled interval`.split(/\s+/),
);
const MARKETING = /\((recommended|mfr\.? suggested)\)|-\s*factory recommended|\*?due now\*?/gi;
const OPCODE = /^[A-Z]{0,4}-?\d{1,3}\s+/;
const GRADE = /\b[0o]w-?\d{2}\b|\b\d{1,2}w-?\d{2}\b/gi;
const PRICE_TAIL = /\$?\d+[.,]\d{2}.*$/;
const TOKEN = /[a-z0-9&/]+/g;

export function tokens(s: string): string[] {
  let t = s.replace(MARKETING, " ");
  t = t.trim().replace(OPCODE, "");
  t = t.toLowerCase().replace(GRADE, " ");
  t = t.replace(PRICE_TAIL, " ");
  const out: string[] = [];
  for (const tok of t.match(TOKEN) ?? []) {
    if (tok.includes("/") && tok !== "r&r" && tok !== "a/c") out.push(...tok.split("/").filter((x) => x.length > 0));
    else out.push(tok);
  }
  return out;
}

/**
 * Generic aliases by kind of DUE NOW item, written and reviewed by hand (not by a model) for the dealer wordings the
 * cards built by the cloud model miss ("Lube oil & filter svc", "Eng oil & filt R&R", "MPI - courtesy", "Courtesy
 * check-over"). They are added only to a card item whose own name says what it is, and the strict rule still holds:
 * nothing but these words and neutral words may be in the line. See shared/fixtures/strict-match-kind-aliases.json.
 */
export const OIL_AND_FILTER_ALIASES = ["oil filter", "engine oil filter", "motor oil filter", "eng oil filt", "oil fltr",
  "lube oil filter", "oil filt", "engine oil", "motor oil", "oil service", "express oil service", "oil"];
export const INSPECTION_ALIASES = ["mpi", "mpi courtesy", "multi point inspection", "multipoint inspection",
  "courtesy inspection", "courtesy check over", "vehicle health check", "report card inspection", "inspection"];
const INSPECTIONS_ITEM = /\binspections?\b/i;
const INSPECT_ONE_THING = /inspect\s+\w/i;

export function kindAliases(item: { name: string }): string[] {
  const n = item.name.toLowerCase();
  const out: string[] = [];
  if (n.includes("oil") && n.includes("filter")) out.push(...OIL_AND_FILTER_ALIASES);
  if (INSPECTIONS_ITEM.test(n) && !INSPECT_ONE_THING.test(n)) out.push(...INSPECTION_ALIASES);
  return out;
}

/** The DUE NOW item the line names, or null ("not sure"). `useKindAliases = false` is the measured matcher exactly. */
export function strictMatch(text: string, card: Pick<ScheduleCard, "items">, useKindAliases = true): string | null {
  const lt = tokens(text);
  if (lt.length === 0) return null;
  const lineSet = new Set(lt);
  for (const item of card.items) {
    for (const alias of [item.name, ...item.aliases, ...(useKindAliases ? kindAliases(item) : [])]) {
      const at = new Set(tokens(alias).filter((t) => !NEUTRAL.has(t)));
      if (at.size === 0) continue;
      const rest = lt.filter((t) => !at.has(t) && !NEUTRAL.has(t));
      if (rest.length === 0 && [...at].every((t) => lineSet.has(t))) return item.name;
    }
  }
  return null;
}

/** The card item with that name (exact, then case-insensitive), for its printed page. */
export function findItem<T extends { name: string }>(items: readonly T[], name: string): T | undefined {
  return items.find((i) => i.name === name) ?? items.find((i) => i.name.toLowerCase() === name.trim().toLowerCase());
}

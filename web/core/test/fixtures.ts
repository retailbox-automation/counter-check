import { readFileSync } from "node:fs";
import type { JsonModel, JsonModelResult } from "../src/model";
import { parseCard, type ScheduleCard } from "../src/schemas";

const root = new URL("../../../shared/fixtures/", import.meta.url);

export const fixture = <T = any>(name: string): T => JSON.parse(readFileSync(new URL(name, root), "utf8")) as T;

export const jsonl = <T = any>(name: string): T[] =>
  readFileSync(new URL(name, root), "utf8")
    .split("\n")
    .filter((l) => l.trim() !== "")
    .map((l) => JSON.parse(l) as T);

const cards = new Map<string, ScheduleCard>();
export function card(key: string): ScheduleCard {
  let c = cards.get(key);
  if (!c) {
    c = parseCard(fixture(`cards/${key}.json`));
    cards.set(key, c);
  }
  return c;
}

export const templateDefaults = (): Record<string, string> => {
  const t = JSON.parse(readFileSync(new URL("../../../remoteconfig.template.json", import.meta.url), "utf8"));
  return Object.fromEntries(Object.entries(t.parameters as Record<string, { defaultValue: { value: string } }>).map(([k, v]) => [k, v.defaultValue.value]));
};

/** Scripted cloud model: returns queued JSON answers and records every prompt. */
export class ScriptedModel implements JsonModel {
  readonly prompts: string[] = [];
  constructor(
    readonly name: string,
    private readonly answers: unknown[],
  ) {}
  async generateJson(prompt: string): Promise<JsonModelResult> {
    this.prompts.push(prompt);
    if (this.answers.length === 0) throw new Error("ScriptedModel: no answer queued");
    const next = this.answers.shift();
    if (next instanceof Error) throw next;
    return { json: next, source: "in_cloud", modelVersion: this.name };
  }
}

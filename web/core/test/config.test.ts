import { describe, expect, it } from "vitest";
import { cardKey, isCardKey, slug } from "../src/cardKey";
import { configFromRemote, DEFAULT_CONFIG } from "../src/config";
import { fromCardDoc, toCardDoc } from "../src/firestore";
import { ScheduleCard } from "../src/schemas";
import { CARD_UNVERIFIED, LABEL_TEXT, NOT_NEEDED_NOTE, PRICE_CHECK, TOTAL_MISMATCH } from "../src/uiText";
import { card, fixture, templateDefaults } from "./fixtures";
import { readdirSync } from "node:fs";

describe("Remote Config", () => {
  it("defaults in code equal remoteconfig.template.json", () => {
    const { config, problems } = configFromRemote(templateDefaults());
    expect(problems).toEqual([]);
    expect(config).toEqual(DEFAULT_CONFIG);
    expect(Object.keys(templateDefaults()).sort()).toEqual(Object.keys(DEFAULT_CONFIG).sort());
  });
  it("model names for lines and for cards are separate keys", () => {
    expect(DEFAULT_CONFIG.cloud_model).toBe("gemini-3.5-flash-lite");
    expect(DEFAULT_CONFIG.card_model).toBe("gemini-4-hydrogen");
    expect(DEFAULT_CONFIG.web_device_enabled).toBe(false);
  });
  it("unreadable values keep defaults; an unreadable switch fails closed", () => {
    const { config, problems } = configFromRemote({ cloud_enabled: "yes", cloud_model: "", cloud_max_lines: "0", card_model: "gemini-4-hydrogen" });
    expect(config.cloud_enabled).toBe(false);
    expect(config.cloud_model).toBe(DEFAULT_CONFIG.cloud_model);
    expect(config.cloud_max_lines).toBe(DEFAULT_CONFIG.cloud_max_lines);
    expect(problems.sort()).toEqual(["cloud_enabled", "cloud_max_lines", "cloud_model"]);
  });
});

describe("schedule cards and their Firestore key (year in the key)", () => {
  const files = readdirSync(new URL("../../../shared/fixtures/cards/", import.meta.url)).filter((f) => f.endsWith(".json"));
  it.each(files)("%s parses and its key is its file name", (f) => {
    const key = f.replace(/\.json$/, "");
    const c = card(key);
    expect(cardKey(c)).toBe(key);
    expect(isCardKey(key)).toBe(true);
  });
  it("slug", () => {
    expect(slug("Outback / Forester")).toBe("outback-forester");
    expect(cardKey({ make: "Lexus", model: "RX 350", year: 2024, mileage: 20000 })).toBe("lexus_rx-350_2024_20000");
    expect(cardKey({ make: "Lexus", model: "RX 350", year: 2025, mileage: 20000 })).not.toBe("lexus_rx-350_2024_20000");
  });
  it("a card with an unexpected field is refused", () => {
    expect(ScheduleCard.safeParse({ ...card("lexus_rx-350_2024_20000"), note: "x" }).success).toBe(false);
  });
  it("document round trip; a document under the wrong key is refused", () => {
    const c = card("lexus_rx-350_2024_20000");
    const d = toCardDoc(c, { card_model: "gemini-4-hydrogen", verified: true, created_at: 1 });
    expect(fromCardDoc("lexus_rx-350_2024_20000", d)?.card).toEqual(c);
    expect(fromCardDoc("lexus_rx-350_2025_20000", d)).toBeNull();
    expect(fromCardDoc("lexus_rx-350_2024_20000", { ...d, year: 2025 })).toBeNull();
    expect(fromCardDoc("lexus_rx-350_2024_20000", { ...d, card_json: "{" })).toBeNull();
  });
});

describe("UI texts equal shared/fixtures/ui-text.json", () => {
  const t = fixture("ui-text.json");
  it("labels and notes", () => {
    expect(LABEL_TEXT).toEqual(t.labels);
    expect(NOT_NEEDED_NOTE).toBe(t.not_needed_note);
    expect(CARD_UNVERIFIED).toBe(t.card_unverified);
    expect(PRICE_CHECK).toBe(t.price_check);
    expect(TOTAL_MISMATCH).toBe(t.total_mismatch);
  });
});

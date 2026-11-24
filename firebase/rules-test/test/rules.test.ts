import { readFileSync } from "node:fs";
import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from "@firebase/rules-unit-testing";
import { collection, deleteDoc, doc, getDoc, getDocs, setDoc, updateDoc } from "firebase/firestore";
import { afterAll, beforeAll, beforeEach, describe, it } from "vitest";

const KEY = "lexus_rx-350_2024_20000";
const card = JSON.parse(readFileSync(new URL(`../../../shared/fixtures/cards/${KEY}.json`, import.meta.url), "utf8"));

const cardDoc = (over: Record<string, unknown> = {}) => ({
  card_json: JSON.stringify(card),
  make: "Lexus",
  model: "RX 350",
  year: 2024,
  mileage: 20000,
  card_model: "gemini-4-hydrogen",
  card_version: 1,
  verified: false,
  created_at: Date.now(),
  ...over,
});

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-counter-check",
    firestore: { rules: readFileSync(new URL("../../../firestore.rules", import.meta.url), "utf8") },
  });
});
afterAll(async () => {
  await env?.cleanup();
});
beforeEach(async () => {
  await env.clearFirestore();
});

const anon = () => env.unauthenticatedContext().firestore();
const user = (uid: string) => env.authenticatedContext(uid).firestore();

async function seedShared() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), "cards", KEY), cardDoc({ verified: true }));
  });
}

describe("cards/{key} — shared cards: get only", () => {
  it("anyone gets a card by its key", async () => {
    await seedShared();
    await assertSucceeds(getDoc(doc(anon(), "cards", KEY)));
    await assertSucceeds(getDoc(doc(user("alice"), "cards", KEY)));
  });

  it("listing is refused", async () => {
    await seedShared();
    await assertFails(getDocs(collection(anon(), "cards")));
    await assertFails(getDocs(collection(user("alice"), "cards")));
  });

  it("nobody but admin writes: create, update, delete are refused, signed in or not", async () => {
    await assertFails(setDoc(doc(anon(), "cards", KEY), cardDoc()));
    await assertFails(setDoc(doc(user("alice"), "cards", KEY), cardDoc()));
    await seedShared();
    await assertFails(updateDoc(doc(user("alice"), "cards", KEY), { card_json: "{}" }));
    await assertFails(deleteDoc(doc(user("alice"), "cards", KEY)));
  });

  it("a key that is not a card key cannot be read", async () => {
    await assertFails(getDoc(doc(anon(), "cards", "Lexus RX 350")));
  });
});

describe("users/{uid}/cards/{key} — the owner's own cards", () => {
  it("the owner creates and reads an unverified card", async () => {
    await assertSucceeds(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc()));
    await assertSucceeds(getDoc(doc(user("alice"), "users", "alice", "cards", KEY)));
  });

  it("another user or a signed-out client cannot read or write it", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), "users", "alice", "cards", KEY), cardDoc());
    });
    await assertFails(getDoc(doc(user("bob"), "users", "alice", "cards", KEY)));
    await assertFails(setDoc(doc(user("bob"), "users", "alice", "cards", "toyota_rav4_2024_20000"), cardDoc({ make: "Toyota", model: "RAV4" })));
    await assertFails(getDoc(doc(anon(), "users", "alice", "cards", KEY)));
    await assertFails(getDocs(collection(user("alice"), "users", "alice", "cards")));
  });

  it("a user card can never claim to be verified", async () => {
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ verified: true })));
  });

  it("year and mileage must equal the key", async () => {
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ year: 2025 })));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ mileage: 30000 })));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", "lexus_rx-350_2024"), cardDoc()));
  });

  it("extra fields, sheet data and wrong types are refused", async () => {
    for (const extra of [{ note: "x" }, { vin: "2T2BAMCA0RC000123" }, { lines: ["Oil change"] }, { customer: "Jane Sample" }]) {
      await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc(extra)));
    }
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ year: "2024" })));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ card_version: 0 })));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ card_model: "" })));
  });

  it("size and time limits", async () => {
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ card_json: "x".repeat(24001) })));
    await assertSucceeds(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ card_json: "x".repeat(24000) })));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), cardDoc({ created_at: Date.now() - 3 * 86400000 })));
  });

  it("a missing field is refused", async () => {
    const d = cardDoc() as Record<string, unknown>;
    delete d.card_model;
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "cards", KEY), d));
  });
});

describe("everything else is closed", () => {
  it("other paths", async () => {
    await assertFails(setDoc(doc(anon(), "sheets", "x"), { a: 1 }));
    await assertFails(getDoc(doc(user("alice"), "sheets", "x")));
    await assertFails(setDoc(doc(user("alice"), "users", "alice", "sheets", "x"), { a: 1 }));
  });
});

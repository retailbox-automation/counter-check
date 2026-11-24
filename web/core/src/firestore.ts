// Schedule card cache in Firestore.
//   cards/{key}            shared cards, one per model year and mileage; clients may only get them. We build them
//                          once per vehicle model, check them against the PDF by eye and write them with admin access.
//   users/{uid}/cards/{key} a card the user's app built for a car we have not seeded; owner only, marked unverified.
// The card is stored as one JSON string (card_json) so the rules can cap its size; it is parsed and checked
// against its key on every read. No sheet line, price, name or VIN is ever stored.
import { doc, getDoc, setDoc, type Firestore } from "firebase/firestore";
import { cardKey } from "./cardKey";
import { ScheduleCard } from "./schemas";

export const MAX_CARD_JSON = 24000;
export const CARD_VERSION = 1;

export interface CardDoc {
  card_json: string;
  make: string;
  model: string;
  year: number;
  mileage: number;
  card_model: string;
  card_version: number;
  verified: boolean;
  created_at: number;
}

export interface StoredCard {
  card: ScheduleCard;
  key: string;
  verified: boolean;
  card_model: string;
}

export function toCardDoc(card: ScheduleCard, meta: { card_model: string; verified: boolean; created_at: number }): CardDoc {
  const c = ScheduleCard.parse(card);
  const card_json = JSON.stringify(c);
  if (card_json.length > MAX_CARD_JSON) throw new Error(`card too large to cache (${card_json.length} chars)`);
  return { card_json, make: c.make, model: c.model, year: c.year, mileage: c.mileage, card_model: meta.card_model, card_version: CARD_VERSION, verified: meta.verified, created_at: meta.created_at };
}

/** The card in a document, or null if the document is malformed or does not belong to its key. */
export function fromCardDoc(key: string, d: unknown): StoredCard | null {
  if (!d || typeof d !== "object") return null;
  const x = d as Partial<CardDoc>;
  if (typeof x.card_json !== "string" || x.card_json.length > MAX_CARD_JSON) return null;
  let card: ScheduleCard;
  try {
    const p = ScheduleCard.safeParse(JSON.parse(x.card_json));
    if (!p.success) return null;
    card = p.data;
  } catch {
    return null;
  }
  if (cardKey(card) !== key) return null;
  if (x.make !== card.make || x.model !== card.model || x.year !== card.year || x.mileage !== card.mileage) return null;
  return { card, key, verified: x.verified === true, card_model: typeof x.card_model === "string" ? x.card_model : "" };
}

export interface CardCache {
  get(key: string): Promise<StoredCard | null>;
}

export function sharedCards(db: Firestore): CardCache {
  return {
    async get(key) {
      const snap = await getDoc(doc(db, "cards", key));
      return snap.exists() ? fromCardDoc(key, snap.data()) : null;
    },
  };
}

export interface UserCardCache extends CardCache {
  set(card: ScheduleCard, cardModel: string): Promise<string>;
}

export function userCards(db: Firestore, uid: string): UserCardCache {
  return {
    async get(key) {
      const snap = await getDoc(doc(db, "users", uid, "cards", key));
      const s = snap.exists() ? fromCardDoc(key, snap.data()) : null;
      return s ? { ...s, verified: false } : null;
    },
    async set(card, cardModel) {
      const key = cardKey(card);
      await setDoc(doc(db, "users", uid, "cards", key), toCardDoc(card, { card_model: cardModel, verified: false, created_at: Date.now() }));
      return key;
    },
  };
}

/** Shared card first (checked by a person), then the user's own. */
export async function findCard(key: string, shared: CardCache, own: CardCache | null): Promise<StoredCard | null> {
  return (await shared.get(key)) ?? (own ? await own.get(key) : null);
}

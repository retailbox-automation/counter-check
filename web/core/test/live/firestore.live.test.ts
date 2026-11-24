// Live check of the card cache (no model calls): shared card get with App Check, the same get without App Check
// refused, anonymous Auth owner path, a user card that claims to be verified refused.
// Run: CC_WEB_CONFIG=… CC_APPCHECK_DEBUG_TOKEN_FILE=… npm run live
import { deleteApp } from "firebase/app";
import { deleteDoc, doc, getDoc, getFirestore, setDoc } from "firebase/firestore";
import { afterAll, describe, expect, it } from "vitest";
import { signInAnonymous } from "../../src/firebase";
import { sharedCards, toCardDoc, userCards } from "../../src/firestore";
import { card } from "../fixtures";
import { appWithAppCheck, appWithoutAppCheck } from "./setup";

const KEY = "lexus_rx-350_2024_20000";
const withCheck = appWithAppCheck("live-fs");
const withoutCheck = appWithoutAppCheck("live-fs-control");

afterAll(async () => {
  await deleteApp(withCheck.app);
  await deleteApp(withoutCheck.app);
});

describe.skipIf(!process.env.CC_LIVE)("live: Firestore card cache", () => {
  it("the seeded shared card is read with App Check, checked against its key, verified", async () => {
    const s = await sharedCards(getFirestore(withCheck.app)).get(KEY);
    console.log(JSON.stringify({ step: "shared get", found: !!s, verified: s?.verified, items: s?.card.items.length, card_model: s?.card_model }));
    expect(s?.verified).toBe(true);
    expect(s?.card).toEqual(card(KEY));
  });

  it("the same read without App Check is refused", async () => {
    let code = "ok";
    try {
      await getDoc(doc(getFirestore(withoutCheck.app), "cards", KEY));
    } catch (e) {
      code = (e as { code?: string }).code ?? "error";
    }
    console.log(JSON.stringify({ step: "shared get without App Check", code }));
    expect(code).toBe("permission-denied");
  });

  it("an anonymous user writes and reads their own unverified card, and cannot claim verified", async () => {
    const uid = await signInAnonymous(withCheck.app);
    const db = getFirestore(withCheck.app);
    const own = userCards(db, uid);
    const other = card("toyota_rav4_2024_20000");
    const key = await own.set(other, "gemini-4-hydrogen");
    const back = await own.get(key);
    let claimed = "ok";
    try {
      await setDoc(doc(db, "users", uid, "cards", key), toCardDoc(other, { card_model: "x", verified: true, created_at: Date.now() }));
    } catch (e) {
      claimed = (e as { code?: string }).code ?? "error";
    }
    await deleteDoc(doc(db, "users", uid, "cards", key));
    console.log(JSON.stringify({ step: "user card", key, read_back: !!back, verified: back?.verified, claim_verified: claimed }));
    expect(back?.card).toEqual(other);
    expect(back?.verified).toBe(false);
    expect(claimed).toBe("permission-denied");
  });
});

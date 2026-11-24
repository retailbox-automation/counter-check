// Firebase wiring: AI Logic (the cloud step, ONLY_IN_CLOUD), App Check (debug provider in development,
// reCAPTCHA Enterprise on the hosted demo), anonymous Auth (owner of users/{uid}/cards) and Remote Config.
import { initializeApp, type FirebaseApp, type FirebaseOptions } from "firebase/app";
import { getAI, getGenerativeModel, GoogleAIBackend, InferenceMode, Schema, type AI } from "firebase/ai";
import { CustomProvider, initializeAppCheck, ReCaptchaEnterpriseProvider, type AppCheck } from "firebase/app-check";
import { getAuth, signInAnonymously } from "firebase/auth";
import { CLOUD_LABELS } from "./schemas";
import type { JsonModel, JsonModelResult } from "./model";

export interface InitOptions {
  /** App Check provider. `debug: true` turns on the debug provider (development only; never ship it). */
  appCheck?: { siteKey: string; debug?: boolean };
}

export interface InitDeps {
  isBrowser: boolean;
  /** Starts App Check with reCAPTCHA Enterprise; injected so tests run without a browser. */
  startAppCheck: (app: FirebaseApp, siteKey: string) => unknown;
  name?: string;
}

export interface Initialized {
  app: FirebaseApp;
  ai: AI;
  appCheck: AppCheck | null;
  notes: string[];
}

export function browserStartAppCheck(app: FirebaseApp, siteKey: string): AppCheck {
  return initializeAppCheck(app, { provider: new ReCaptchaEnterpriseProvider(siteKey), isTokenAutoRefreshEnabled: true });
}

export function initFirebase(webConfig: FirebaseOptions, opts: InitOptions, deps: InitDeps): Initialized {
  const app = initializeApp(webConfig, deps.name);
  const notes: string[] = [];
  let appCheck: AppCheck | null = null;
  if (opts.appCheck) {
    if (!deps.isBrowser) {
      notes.push("App Check needs a browser; not started");
    } else {
      // The debug flag must be set before App Check starts (Firebase docs, App Check debug provider for web).
      if (opts.appCheck.debug) (globalThis as { FIREBASE_APPCHECK_DEBUG_TOKEN?: unknown }).FIREBASE_APPCHECK_DEBUG_TOKEN = true;
      appCheck = deps.startAppCheck(app, opts.appCheck.siteKey) as AppCheck;
    }
  }
  const ai = getAI(app, { backend: new GoogleAIBackend() });
  return { app, ai, appCheck, notes };
}

/** The measured response schema of the cloud step, as firebase/ai Schema. */
export const cloudAnswerSchema = Schema.array({
  items: Schema.object({
    properties: {
      n: Schema.integer(),
      label: Schema.enumString({ enum: [...CLOUD_LABELS] }),
      matched_item: Schema.string(),
    },
  }),
});

/** Firebase AI Logic model that only runs in the cloud and answers JSON (temperature 0). */
export function cloudJsonModel(ai: AI, modelName: string): JsonModel {
  return {
    name: modelName,
    async generateJson(prompt: string): Promise<JsonModelResult> {
      const model = getGenerativeModel(ai, {
        mode: InferenceMode.ONLY_IN_CLOUD,
        inCloudParams: {
          model: modelName,
          generationConfig: { responseMimeType: "application/json", responseSchema: cloudAnswerSchema, temperature: 0 },
        },
      });
      const r = await model.generateContent(prompt);
      return {
        json: JSON.parse(r.response.text()),
        source: r.response.inferenceSource === "on_device" ? "on_device" : "in_cloud",
        modelVersion: (r.response as { modelVersion?: string }).modelVersion,
      };
    },
  };
}

/** Remote Config values as strings (browser only; Node has no Remote Config client). */
export async function fetchRemoteValues(app: FirebaseApp, defaults: Record<string, string>): Promise<Record<string, string>> {
  const { getRemoteConfig, fetchAndActivate, getAll } = await import("firebase/remote-config");
  const rc = getRemoteConfig(app);
  rc.defaultConfig = defaults;
  await fetchAndActivate(rc);
  return Object.fromEntries(Object.entries(getAll(rc)).map(([k, v]) => [k, v.asString()]));
}

/** Anonymous Firebase Auth: the uid that owns users/{uid}/cards. */
export async function signInAnonymous(app: FirebaseApp): Promise<string> {
  const auth = getAuth(app);
  if (auth.currentUser) return auth.currentUser.uid;
  return (await signInAnonymously(auth)).user.uid;
}

/**
 * App Check with a token source we supply, for tools that run outside a browser (Node scripts, live tests):
 * `getToken` exchanges a debug token kept outside the repo. Never use it in a shipped app.
 */
export function startCustomAppCheck(app: FirebaseApp, getToken: () => Promise<{ token: string; expireTimeMillis: number }>): AppCheck {
  return initializeAppCheck(app, { provider: new CustomProvider({ getToken }), isTokenAutoRefreshEnabled: false });
}

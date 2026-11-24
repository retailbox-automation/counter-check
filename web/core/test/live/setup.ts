// Shared setup for live checks against the project's Firebase. Both inputs live outside the repo:
//   CC_WEB_CONFIG                   path to the web app config JSON (public browser config)
//   CC_APPCHECK_DEBUG_TOKEN_FILE    path to a file with the App Check debug token (value kept in the vault)
import { readFileSync } from "node:fs";
import { initFirebase, startCustomAppCheck } from "../../src/firebase";

function need(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set`);
  return v;
}

export const webConfig = JSON.parse(readFileSync(need("CC_WEB_CONFIG"), "utf8"));

export async function exchangeDebugToken() {
  const debugToken = readFileSync(need("CC_APPCHECK_DEBUG_TOKEN_FILE"), "utf8").trim();
  const url = `https://firebaseappcheck.googleapis.com/v1/projects/${webConfig.projectId}/apps/${webConfig.appId}:exchangeDebugToken?key=${webConfig.apiKey}`;
  const res = await fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ debugToken }) });
  const j = (await res.json()) as { token?: string; ttl?: string };
  if (!res.ok || !j.token) throw new Error(`App Check exchange failed: HTTP ${res.status}`);
  return { token: j.token, expireTimeMillis: Date.now() + (parseInt(j.ttl ?? "3600", 10) - 60) * 1000 };
}

/** A Firebase app with App Check (custom provider fed by the debug token). */
export function appWithAppCheck(name: string) {
  const init = initFirebase(webConfig, {}, { isBrowser: false, startAppCheck: () => null, name });
  startCustomAppCheck(init.app, exchangeDebugToken);
  return init;
}

/** A Firebase app without App Check (the control). */
export function appWithoutAppCheck(name: string) {
  return initFirebase(webConfig, {}, { isBrowser: false, startAppCheck: () => null, name });
}

// Remote Config values with defaults in code. Keys and defaults equal remoteconfig.template.json and the Swift
// CCConfig (tests on both sides read the template).

export interface CcConfig {
  /** Cloud model for the lines the phone could not decide (one call per sheet). */
  cloud_model: string;
  /** Cloud model that builds a schedule card from a factory guide, once per vehicle model. */
  card_model: string;
  /** Master switch for every cloud call. Off: the phone still labels what it can. */
  cloud_enabled: boolean;
  /** On-device labeling in Chrome. Off until the Chrome path is measured. */
  web_device_enabled: boolean;
  /** Most lines sent in one cloud call; the rest stay UNKNOWN. */
  cloud_max_lines: number;
}

export const DEFAULT_CONFIG: CcConfig = {
  cloud_model: "gemini-3.5-flash-lite",
  card_model: "gemini-4-hydrogen",
  cloud_enabled: true,
  web_device_enabled: false,
  cloud_max_lines: 40,
};

const MODEL_NAME = /^[a-z0-9][a-z0-9.\-]{0,63}$/;

/** Builds the config from Remote Config string values; unreadable values keep defaults and are reported. */
export function configFromRemote(values: Record<string, string>): { config: CcConfig; problems: string[] } {
  const config: CcConfig = { ...DEFAULT_CONFIG };
  const problems: string[] = [];
  for (const k of ["cloud_model", "card_model"] as const) {
    const v = values[k];
    if (v === undefined) continue;
    if (MODEL_NAME.test(v)) config[k] = v;
    else problems.push(k);
  }
  for (const k of ["cloud_enabled", "web_device_enabled"] as const) {
    const v = values[k];
    if (v === undefined) continue;
    if (v === "true" || v === "false") config[k] = v === "true";
    else {
      config[k] = false; // an unreadable switch fails closed
      problems.push(k);
    }
  }
  const n = values.cloud_max_lines;
  if (n !== undefined) {
    const t = n.trim();
    const d = Number(t);
    if (/^[0-9]{1,3}$/.test(t) && d >= 1 && d <= 200) config.cloud_max_lines = d;
    else problems.push("cloud_max_lines");
  }
  return { config, problems };
}

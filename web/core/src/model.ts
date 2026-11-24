// Model seams. Production: Firebase AI Logic (src/firebase.ts). Tests: scripted stand-ins.
import type { ModelLabel, ScheduleCard } from "./schemas";

export interface JsonModelResult {
  json: unknown;
  /** Where Firebase AI Logic says it ran. */
  source: "in_cloud" | "on_device";
  modelVersion?: string;
}

/** A model that answers with JSON for a response schema. */
export interface JsonModel {
  readonly name: string;
  generateJson(prompt: string, schema: unknown): Promise<JsonModelResult>;
}

export interface DeviceAnswer {
  label: ModelLabel;
  matched_item: string;
}

/**
 * The on-device step: labels one sheet line against the card. iOS: Apple Foundation Models through Firebase AI Logic
 * (ios/CCFirebase). Web: none until the Chrome path is measured (Remote Config web_device_enabled stays false).
 * Whatever it says, ON_SCHEDULE from the device never decides a line by itself (route H2).
 */
export interface DeviceLabeler {
  readonly name: string;
  label(line: { id: string; text: string }, card: ScheduleCard): Promise<DeviceAnswer>;
}

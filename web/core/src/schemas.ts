// Shared data contracts. JSON keys equal the Swift core (ios/CounterCheckCore) and shared/fixtures.
import { z } from "zod";

/** Final labels of a sheet line (route H2 of the core measurement). */
export const LABELS = ["ON_SCHEDULE", "ADD_ON", "REPAIR_OR_FEE", "UNKNOWN"] as const;
export const Label = z.enum(LABELS);
export type Label = z.infer<typeof Label>;

/** Labels a model (on the device or in the cloud) may return; UNCLEAR means "cannot tell what the line is". */
export const MODEL_LABELS = ["ON_SCHEDULE", "ADD_ON", "REPAIR_OR_FEE", "UNKNOWN", "UNCLEAR"] as const;
export const ModelLabel = z.enum(MODEL_LABELS);
export type ModelLabel = z.infer<typeof ModelLabel>;

/** Labels the cloud may return (the measured JSON schema). */
export const CLOUD_LABELS = ["ON_SCHEDULE", "ADD_ON", "REPAIR_OR_FEE", "UNCLEAR"] as const;

/** Who decided: code = strict card match, device = on-device model, cloud = cloud model, none = nobody (offline, error). */
export const SOURCES = ["code", "device", "cloud", "none"] as const;
export const Source = z.enum(SOURCES);
export type Source = z.infer<typeof Source>;

const text = (max: number) => z.string().min(1).max(max);

export const CardItem = z.strictObject({
  name: text(200),
  aliases: z.array(text(120)).max(16),
  page: z.number().int().positive().max(5000).nullable(),
});
export type CardItem = z.infer<typeof CardItem>;

export const NotDueItem = z.strictObject({
  name: text(200),
  aliases: z.array(text(120)).max(16),
  next_due_mileage: z.number().int().positive().max(1_000_000).nullable(),
  page: z.number().int().positive().max(5000).nullable(),
});
export type NotDueItem = z.infer<typeof NotDueItem>;

/** What the factory schedule says is due at one mileage for one model year ("DUE NOW" items with printed pages). */
export const ScheduleCard = z.strictObject({
  make: text(60),
  model: text(80),
  year: z.number().int().min(1950).max(2100),
  mileage: z.number().int().min(0).max(1_000_000),
  items: z.array(CardItem).min(1).max(40),
  not_this_interval: z.array(NotDueItem).max(60).default([]),
});
export type ScheduleCard = z.infer<typeof ScheduleCard>;

export const PRICE_FLAGS = ["ok", "free", "repaired", "no_decimal", "partial", "missing", "unreadable"] as const;
export const PriceFlag = z.enum(PRICE_FLAGS);
export type PriceFlag = z.infer<typeof PriceFlag>;

/** One line of the dealer's sheet as read from the photo. Money is integer cents. */
export const SheetLine = z.strictObject({
  line_id: text(64),
  text: z.string().max(500),
  price_cents: z.number().int().nullable(),
  price_flag: PriceFlag,
  price_min_cents: z.number().int().optional(),
  price_max_cents: z.number().int().optional(),
});
export type SheetLine = z.infer<typeof SheetLine>;

export const LineVerdict = z.strictObject({
  line_id: text(64),
  label: Label,
  source: Source,
  matched_item: z.string().max(200).optional(),
  /** Printed page of the factory guide for the matched item. */
  page: z.number().int().positive().optional(),
});
export type LineVerdict = z.infer<typeof LineVerdict>;

/** One entry of the cloud answer: n = the line number in the request. */
export const CloudAnswerEntry = z.object({
  n: z.number().int().positive(),
  label: z.enum(CLOUD_LABELS),
  matched_item: z.string().max(400),
});
export type CloudAnswerEntry = z.infer<typeof CloudAnswerEntry>;

export function parseCard(value: unknown): ScheduleCard {
  return ScheduleCard.parse(value);
}

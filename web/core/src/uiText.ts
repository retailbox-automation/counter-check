// Texts the screens show. Same strings in the Swift core; both are checked against shared/fixtures/ui-text.json.
import type { Label } from "./schemas";

export const LABEL_TEXT: Record<Label, string> = {
  ON_SCHEDULE: "On the factory schedule",
  ADD_ON: "Not on the factory schedule at this mileage",
  REPAIR_OR_FEE: "Repair or fee: ask the service advisor",
  UNKNOWN: "Not checked",
};

/** Shown with every add-on: the schedule is a minimum, not a list of everything a car may need. */
export const NOT_NEEDED_NOTE = "Not on the factory schedule does not mean not needed. Ask the service advisor why it is recommended.";

export const CARD_UNVERIFIED = "This schedule card was built by the cloud and has not been checked by a person. Check the page numbers in the guide.";

export const PRICE_CHECK = "Check this price on the sheet.";

export const TOTAL_MISMATCH = "The lines do not add up to the printed total. Check the prices on the sheet.";

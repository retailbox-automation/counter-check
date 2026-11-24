// Firestore key of a schedule card: {make}_{model}_{year}_{mileage}, each part a lowercase slug.
// The model year is part of the key: schedules change between model years.

export function slug(s: string): string {
  return s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

export interface CardIdentity {
  make: string;
  model: string;
  year: number;
  mileage: number;
}

export function cardKey(c: CardIdentity): string {
  const make = slug(c.make);
  const model = slug(c.model);
  if (!make || !model) throw new Error("card key needs a make and a model");
  if (!Number.isInteger(c.year) || !Number.isInteger(c.mileage) || c.mileage < 0) throw new Error("card key needs an integer year and mileage");
  return `${make}_${model}_${c.year}_${c.mileage}`;
}

/** The same pattern the Firestore rules accept. */
export const CARD_KEY_PATTERN = /^[a-z0-9-]{1,40}_[a-z0-9-]{1,60}_(19|20)[0-9]{2}_[0-9]{1,7}$/;

export function isCardKey(key: string): boolean {
  return CARD_KEY_PATTERN.test(key);
}

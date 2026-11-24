# Counter Check

At the service counter you get a sheet of "recommended" work and about a minute to sign. Counter Check reads the
sheet from a photo and checks every line against the manufacturer's maintenance schedule for your car's model year
and mileage:

| Label | Means |
|---|---|
| **On the factory schedule** | The line is exactly a service the schedule lists as due now (page number shown). |
| **Not on the factory schedule at this mileage** | A product, treatment, flush, plan, or a service due at another mileage — or a due service bundled with one of those. |
| **Repair or fee: ask the service advisor** | Wear-based repairs, diagnosis, fees. Only the technician knows if the pads are worn. |
| **Not checked** | The phone could not decide; one tap sends these lines to the cloud. |

Sums are computed by code in integer cents, per label and for the whole sheet, and checked against the total printed
on the sheet.

> **Not on the factory schedule does not mean not needed.** The schedule is a minimum, not a list of everything a car
> may need. Ask the service advisor why a line is recommended.

## How the hybrid works — what runs where, and why

| Step | Where | What | Why there |
|---|---|---|---|
| Schedule card | Cloud, once per vehicle model | A strong cloud model (Remote Config `card_model`, default `gemini-4-hydrogen`) reads the public factory guide and builds a card: what is due at each mileage, with printed page numbers. Cards are cached in Firestore and shared by every owner of that model; the ones we publish are checked by eye against the PDF. | A 60-page PDF is beyond the on-device model. Card errors are the most dangerous ones, so they get the strongest model and a human check — once per model, not once per visit. |
| Sheet → lines and prices | Phone | Apple Vision reads the text; code groups it into lines (estimates the photo's skew and aligns prices to names in reading order) and turns price tokens into integer cents. | Fast, offline, and the sheet (with the customer's name and VIN at the top) never leaves the phone. |
| "On the factory schedule" | Phone, **code only** | A strict matcher: the line must be a due item of the card (its name or an alias) and nothing else besides neutral words (verbs, oil grade, quantity, op codes, "recommended"). | On the device, "on the factory schedule" is set only by this code — **never by a model**. Calling an add-on "scheduled" is the one mistake that costs the owner money. |
| Add-ons, repairs and fees | Phone, Apple Foundation Models via Firebase AI Logic (`.systemModel()`) | The on-device model labels what the code did not match: add-on, or repair/fee. These lines stay on the phone. If the model says "on schedule" without the code agreeing, the line waits for the cloud. | Most of a sheet is decided without the network. |
| Lines the phone could not decide | Cloud, Firebase AI Logic (`gemini-3.5-flash-lite`, `ONLY_IN_CLOUD`), when you tap **Ask the cloud** | One call per sheet with the schedule card, the labelling rules and only the undecided line texts. The cloud may label such a line "on the factory schedule". | The cloud reads unusual dealer wording better. Header lines (name, VIN, repair order, advisor, phone, e-mail, address) and lines without a price are never sent; a VIN, e-mail or phone number inside a line is masked; the request is checked again just before sending, and the app shows how many bytes it sent. |

Web: the on-device step in Chrome has not been measured yet, so it is off (`web_device_enabled = false`); the Web
build runs the strict code on the device and sends the rest to the cloud on request.

Firebase: AI Logic (both steps above), App Check (debug provider in development; enforced for Firestore), Remote
Config (model names and switches, defaults in code), Firestore (schedule cards only), anonymous Auth (a user's own
cards). Firestore never stores sheet lines, prices, names or VINs.

## What we measured

Core measurement before the build: 1 536 sheet lines (1 152 main + 384 held-out written before the results), 3
public factory guides, 16 make × mileage contexts. All sheets are synthetic — rendered and degraded like phone photos;
a single labeller marked the truth.

| Route | False "on the factory schedule" | "On schedule" found | Cloud |
|---|---|---|---|
| **This route (strict code + Apple Foundation Models + cloud for undecided lines)** | **1 of 1 152 = 0.09 %** [0.02–0.49 %] | 80.5 % | 19 % of lines; a call was needed on 120 of 128 sheets |
| Strict code alone | 1 of 1 152 = 0.09 % | 51 % | — |
| Cloud only (Gemini 3.5 Flash-Lite, whole sheet) | 4 of 1 152 = 0.35 % [0.14–0.89 %] | 99.5 % | every line |
| Apple Foundation Models, cloud only for unclear lines | 4 of 1 152 = 0.35 % [0.14–0.89 %] | 64 % | 1.44 lines per sheet |

Brackets: 95 % Wilson interval. Other numbers from the same measurement:

- Prices read by Apple Vision + code: 1 117 of 1 152 exact = 97.0 % [95.8–97.8 %]; every line found.
- On-device model speed: about 0.9 s per line on a Mac (M5 Max). **Not measured on an iPhone.**
- Schedule cards by `gemini-4-hydrogen`: 72 items right, 1 extra, 1 missing, page numbers 72 of 72. The extra one
  (a Subaru 60k fluid listed as "replace" where the guide says "inspect") is the kind of error the eye check against
  the PDF is for; every line in the app shows its page so the owner can check too.

Not measured yet: the on-device route in Chrome; speed on an iPhone; real phone photos (glare, folds, handwriting);
a second labeller; in the measurement the cloud saw the whole sheet, while the app sends only the undecided lines.

## Repository

| Path | What |
|---|---|
| `web/core` | TypeScript core (Web and the cloud step): schemas, strict matcher, prices, totals, route, cloud request, card cache, Firebase wiring. `npm test` (vitest), `npm run typecheck`. |
| `ios/CounterCheckCore` | Swift core without Firebase: the same logic as `web/core` plus Apple Vision line grouping (`CCCore`) and the on-device answer type (`CCDevice`). `swift test`. |
| `ios/CCFirebase` | Firebase AI Logic for iOS (Firebase Apple SDK 12.19.3): Apple Foundation Models on the device, Gemini for the cloud step, App Check, Remote Config. `swift test`. |
| `shared/fixtures` | One set of test cases read by both cores (see its README). |
| `firestore.rules`, `firebase/rules-test` | Security rules and their emulator tests. |
| `remoteconfig.template.json` | Remote Config keys and defaults (same defaults in both cores). |

Both cores are checked against the same fixtures, including the measured matcher's answers on all 1 536 lines and a
replay of the measured route that must reproduce its false "on schedule" count, recall and cloud use exactly.

Live checks (need a Firebase web config and an App Check debug token outside the repo):
`CC_WEB_CONFIG=… CC_APPCHECK_DEBUG_TOKEN_FILE=… npm run live` (Firestore) and `npm run live:ai` (two AI Logic calls).

## Pre-existing work

This project builds on two of our earlier hackathon projects:

- **Menu Line Check** (AWS Builder Center hackathon, October 2026) — reading a car-service menu photo line by line.
  Reused here: about a quarter of the synthetic sheet-line names in `shared/fixtures` (33 service names from its menu
  set), and the way the measurement rendered and degraded synthetic sheets and called Apple Vision (the Vision
  observations in `shared/fixtures/vision` were produced with that helper). No Menu Line Check code is in this repository.
- **Line by Line** (PayPal hackathon, November 2026) — the same "sheet → lines" domain. No code or data from it is in
  this repository.

New in this project: the comparison with the factory maintenance schedule (schedule cards, the strict matcher, the
labels), the route between the phone and the cloud with Firebase AI Logic, the line grouping for skewed photos, the
price and total checks, and all of the code here.

## License

Apache-2.0. See [LICENSE](LICENSE).

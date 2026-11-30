# Counter Check

**Demo video (2:37):** https://youtu.be/Amht7W9blaU

The demo video was recorded with an earlier build whose card footer reads "Checked by a person against the factory guide". That was wrong: the two cards were checked against the guide pages by a model reviewer, not by a person, and the current build says "Checked against the factory guide page".

At the service counter you get a sheet of "recommended" work and about a minute to sign. Counter Check reads the
sheet from a photo and checks every line against the manufacturer's maintenance schedule for your car's model year
and mileage. It is an iOS app that runs Apple Foundation Models through Firebase AI Logic (we demo and test it in the iOS Simulator on a Mac); the lines the phone cannot
decide go to Gemini in the cloud in one request that you see before it is sent. (In a 2016 AAA survey, 63% of US drivers said they don't trust repair shops; 76% of them cited unnecessary service recommendations.)

A flagged line is a question for the service advisor before you pay — the app writes the questions for you — not a verdict that the work is unnecessary: the factory schedule is a minimum.

## No Mac? See a full run

You do not need a Mac to judge Counter Check. The demo video (https://youtu.be/Amht7W9blaU, 2:37) is recorded in the iOS Simulator and shows the whole path, from the schedule card to the questions for the service advisor. The steps in [Judge it in 90 seconds](#judge-it-in-90-seconds) follow it in order, and the screenshots there come from our recorded Simulator runs on the sample sheets. It is a recording, not a hosted app.

## Judge it in 90 seconds

The video is a recorded walkthrough in the iOS Simulator on sample sheets made for this demo (no real dealer, customer or VIN appears on them):

1. **The car and its schedule card.** 2024 Lexus RX 350, 20,000-mile service. The card lists what the factory schedule
   says is due, with page numbers; it comes from Firestore, read with App Check.
2. **A photo of the service sheet, read on the phone.** Apple Vision reads the text, code turns it into lines with
   prices in integer cents, then every line is checked: strict code first, then Apple Foundation Models through
   Firebase AI Logic for what the code did not match. Nothing has left the phone yet ("0 bytes sent").
3. **The results.** The sheet total is added up by code and checked against the printed total; four groups with their
   sums; the price tower on the left has one block per line. A line on the factory schedule shows its page.
4. **Ask the cloud.** One line is still unknown. Before anything is sent, the app shows what goes out (that line, the
   schedule card and the labelling rules), the size in bytes and the whole request byte for byte. Only after
   **Send 1 line** does Gemini 3.5 Flash-Lite label it through Firebase AI Logic.
5. **Questions for the service advisor**, written by code from the labels.

**Run it yourself** (Mac with Apple silicon, Xcode 27.2, iOS 27.2 simulator): follow [Try it in the iOS Simulator](#try-it-in-the-ios-simulator) — 1) your own Firebase project with Firebase AI Logic (Gemini Developer API) and an App Check debug token; 2) build with `CC_FIREBASE_PLIST`; 3) tap **Try the sample sheet**. This repository ships no Firebase config or key: without your own Firebase project the cloud step does not answer, and the app calls Apple Foundation Models directly instead of through Firebase AI Logic. Measured on synthetic sheets: of 1,152 add-on and repair lines, none was
called factory-scheduled (upper bound 0.33 %); 77 % of the truly scheduled lines were found ([details](#what-we-measured)).

| <img src="docs/media/1-reading-on-device.jpg" width="260" alt="Counter Check reading a synthetic service sheet photo on the phone: Apple Vision done, 12 lines with prices in cents by code, checking each line 7 of 12, 0 bytes sent"> | <img src="docs/media/2-results-groups-and-tower.jpg" width="260" alt="Results: Sheet total $1,144.80, totals added up by code match the printed total; On the factory schedule 2 lines $39.95, Dealer add-ons 8 lines $995.35, Repair or fee 1 line $98.50, Unknown 1 line $11.00; price tower on the left; scheduled lines show schedule page 50"> | <img src="docs/media/3-ask-the-cloud.jpg" width="260" alt="Ask the cloud sheet: one request to gemini-3.5-flash-lite through Firebase AI Logic; what is sent, its size in bytes, what is never sent, the one line that will be sent, the whole request byte for byte, and the Send 1 line button"> |
|:---:|:---:|:---:|
| The photo is read on the phone: Apple Vision, then lines and prices by code, then each line is checked. | "Sheet total $1,144.80 · match the printed total", the four groups and the price tower. Scheduled lines carry their schedule page. | Before the cloud step: exactly what will be sent, and what never leaves the phone. |

| Group on the screen | Means |
|---|---|
| **On the factory schedule** | The line is exactly a service the schedule lists as due now (page number shown). |
| **Dealer add-ons** | A product, treatment, flush, plan, or a service due at another mileage — or a due service bundled with one of those (the app names the due part inside). |
| **Repair or fee** | Wear-based repairs, diagnosis, fees. Only the technician knows if the pads are worn: ask the service advisor. |
| **Unknown** | The phone could not decide; **Ask the cloud** sends these lines, and only these. |

Sums are computed by code in integer cents, per group and for the whole sheet, and checked against the total printed
on the sheet. The price tower on the left of the results has one block per line, its height computed from the price.
At the end the app lists questions for the service advisor, written by code from the labels.

> **Not on the factory schedule does not mean not needed.** The schedule is a minimum, not a list of everything a car
> may need. Ask the service advisor why a line is recommended.

## Try it in the iOS Simulator

We demo and test Counter Check in the iOS Simulator on a Mac. Apple Foundation Models then run on the Mac's Apple
silicon; we have not measured the app on an iPhone.

**You need:** a Mac with Apple silicon and Apple Intelligence turned on (System Settings → Apple Intelligence & Siri),
macOS 27, Xcode 27.2 with the iOS 27.2 simulator runtime, and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`). The app targets iOS 26 and uses Firebase Apple SDK 12.19.3 (Swift Package Manager fetches it).

**1. Build and run without Firebase (fastest look).** The app uses the sample schedule card shipped with it. In that
build the app runs the strict code and calls Apple Foundation Models directly, not through Firebase AI Logic, and there is no
cloud step. The Firebase AI Logic path (`.systemModel()` on the device and Gemini in the cloud) needs your own Firebase
project — step 2.

```bash
cd ios/CounterCheckApp
xcodegen generate
open CounterCheck.xcodeproj        # choose an iPhone simulator (iOS 27.2) and Run
```

In the app tap **Try the sample sheet**, or put a photo of a sheet into the simulator's Photos
(`xcrun simctl addmedia booted ios/CounterCheckApp/CounterCheck/Resources/sample-sheet-lexus_rx-350_2024_20000.jpg`) and tap
**Choose a photo of the sheet**.

**2. With your own Firebase project (the full hybrid through Firebase AI Logic, with the cloud step).** No Firebase
config or key is in this repository; use your own project:

1. Create a Firebase project. Add an iOS app with bundle id `com.retailbox.countercheck` (or change
   `PRODUCT_BUNDLE_IDENTIFIER` in `ios/CounterCheckApp/project.yml`) and download its `GoogleService-Info.plist` to a
   folder outside the repository.
2. Firebase AI Logic → Get started → **Gemini Developer API**.
3. App Check → register the iOS app with the **debug provider**. Debug builds print `App Check debug token: …` to the
   Xcode console on first launch; add that token under App Check → Apps → Manage debug tokens. (Or create a token
   there and pass it to the app as the `FIRAAppCheckDebugToken` environment variable in the scheme.)
4. Optional: Firestore with `firestore.rules` from this repository. Schedule cards live in `cards/{key}`; your new
   project has none, so the app uses the sample card shipped with it and says so on the first screen.
5. Build with the plist path (copied into the app bundle at build time, never committed):

```bash
cd ios/CounterCheckApp
xcodegen generate
xcodebuild -project CounterCheck.xcodeproj -scheme CounterCheck \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=27.2' \
  -derivedDataPath /tmp/cc-derived CC_FIREBASE_PLIST=/path/outside/repo/GoogleService-Info.plist build
# or: CC_FIREBASE_PLIST=… scripts/run-sim.sh <simulator-udid>   (builds, installs and launches headless)
```

Tests: `cd ios/CounterCheckCore && swift test` (core), `cd web/core && npm ci && npm test` (TypeScript core),
`xcodebuild … test -only-testing:CounterCheckTests` (screen model). `CounterCheckUITests` is the recorded walkthrough
we use for the demo video (`scripts/walkthrough.sh`).

## How the hybrid works — what runs where, and why

| Step | Where | What | Why there |
|---|---|---|---|
| Schedule card | Cloud, once per vehicle model | A strong cloud model built a card from the public factory guide: what is due at each mileage, with printed page numbers. Cards are cached in Firestore (`cards/{key}`, read with App Check) and shared by every owner of that model; the ones we publish are checked against the PDF page. | A 66–82-page PDF is beyond the on-device model. Card errors are the most dangerous ones, so they get the strongest model and a check against the guide page — once per model, not once per visit. |
| Sheet → lines and prices | Phone | Apple Vision reads the text; code groups it into lines (estimates the photo's skew and aligns prices to names in reading order), drops what is printed below the total, keeps shop charges, tax and fees apart from the services, and turns price
tokens into integer cents. A sheet that prints only a total is still checked line by line; the app says the lines have
no prices and asks the advisor to price them. | Fast, offline, and the sheet (with the customer's name and VIN at the top) never leaves the phone. |
| "On the factory schedule" | Phone, **code only** | A strict matcher: the line must be a due item of the card (its name or an alias, plus a short hand-written list of dealer wordings for oil & filter and routine inspections) and nothing else besides neutral words (verbs, oil grade, quantity, op codes, "recommended"). | On the device, "on the factory schedule" is set only by this code — **never by a model**. Calling an add-on "scheduled" is the one mistake that costs the owner money. |
| Add-ons, repairs and fees | Phone, Apple Foundation Models via Firebase AI Logic (`.systemModel()`) | The on-device model labels what the code did not match: add-on, or repair/fee. These lines stay on the phone. If the model says "on schedule" without the code agreeing, the line waits for the cloud. A "due part inside" the model names is shown only if it is a due item of the card. | Most of a sheet is decided without the network. |
| Lines the phone could not decide | Cloud, Firebase AI Logic (`gemini-3.5-flash-lite`), when you tap **Ask the cloud** | The app first shows exactly what will be sent — the line texts, the size in bytes and the whole request — then one call for the sheet with the schedule card, the labelling rules and only the undecided lines. The cloud may label such a line "on the factory schedule". | The cloud reads unusual dealer wording better. Header lines (name, VIN, repair order, advisor, phone, e-mail, address) and lines without a price are never sent; a VIN, e-mail or phone number inside a line is masked; the request is checked again just before sending, and the app shows how many bytes left the phone. |

Firebase in the app: AI Logic (both model steps above), App Check (debug provider in development builds; enforced for
Firebase AI Logic and Firestore — a request without a token is refused), Remote Config (model names and switches, defaults in code), Firestore (schedule cards only). Firestore never
stores sheet lines, prices, names or VINs.

The TypeScript core (`web/core`) has the same logic for a Web build; the on-device step in Chrome is off
(`web_device_enabled = false`) because we have not measured it. The submitted app is the iOS one.

## What we measured

The 1,152-line test below uses synthetic sheets — rendered and degraded like phone photos; a single labeller marked the truth.
In a synthetic test of 1,152 add-on and repair lines the app called none of them factory-scheduled (0 of 1,152, upper
bound 0.33 %); the cloud step was replayed from recorded answers and spot-checked live. Of the lines that really were
on the factory schedule, the app found 77 %.

**Real dealer menus (November 29, 2026).** We ran the app's own path (Apple Vision, the strict code, Apple Foundation Models on the device; no cloud call, because menu lines carry no price of their own) on six mileage blocks from two real dealer maintenance menus posted online (Toyota and Subaru; 137 service lines, each labelled against the page of the factory guide by one labeller — a model looking at the page image, not a person). It marked none of the 87 off-schedule lines as on schedule (0 of 87, 95 % CI 0–4.2 %) and flagged 51 of them for a question, including 25 of 27 paid extras (for example a brake-fluid flush sold at 12,000–15,000 miles, which the guide schedules at 30,000). It confirmed only 2 of the 43 due items: menus word the same service differently from the guide. We tried tuning the line matcher on the Toyota menu (due items confirmed there: 0 of 12 → 5 of 12); on the held-out Subaru menu it confirmed no more (2 of 31 before and after), so it is not shipped. Two dealers, and lines within a menu are not independent, so the real uncertainty is wider than the interval.

Not measured yet: real phone photos of sheets (glare, folds, handwriting); speed on an iPhone; a second labeller.

## Platform findings

- **Apple Vision read "$" as "S" in the printed total.** In the Simulator, Vision returned the sheet total as
  "S1,144.80". A plain look-alike table (S → 5) turns that into $51,144.80 and the totals check fails. The price parser
  now reads a leading S before a digit as "$" (`ios/CounterCheckCore/Sources/CCCore/Price.swift`), and the demo sheet's
  total matches.
- **App Check for Firebase AI Logic is the App Check service `firebaseml.googleapis.com`** (the name
  `firebasevertexai` is refused as not supported). Enforcement took about 15 minutes to take effect: a request without a
  token was still answered a few minutes after the switch and was refused with 401 at about 15 minutes. Firestore
  enforcement applied at once. Test "no token → refused" only after that wait.
- **Firebase Apple SDK 12.19.3, not 13.x.** 12.19.3 has the on-device Apple Foundation Models path for an app that
  targets iOS 26; 13.x requires iOS 27.
- **Apple Foundation Models run in the iOS 27.2 Simulator** on an Apple silicon Mac with Apple Intelligence on, through
  the same `.systemModel()` call, so the whole hybrid can be tried without an iPhone. We do not quote speed from the
  Simulator.

## How AI was used

Every model call in the app goes through Firebase AI Logic:

| Model | Where it runs | Call site | What it does |
|---|---|---|---|
| Apple Foundation Models (`.systemModel()`) | On the device | `ios/CCFirebase/Sources/CCFirebase/CCFirebase.swift:51` (greedy sampling, line 54; an answer that did not come from the on-device model is refused, line 55) | Labels the lines the strict code did not match as add-on or repair/fee, with a structured answer (`@Generable LineLabelAnswer`, `ios/CounterCheckCore/Sources/CCDevice/DeviceStep.swift`). |
| Gemini 3.5 Flash-Lite (Remote Config `cloud_model`) | Cloud | `ios/CCFirebase/Sources/CCFirebase/CCFirebase.swift:37` (JSON response schema, temperature 0); client created at line 90 | One request per sheet for the undecided lines, built by `ios/CounterCheckCore/Sources/CCCore/Cloud.swift:59` and checked for personal data at line 67. |
| Gemini 4 Hydrogen (Remote Config `card_model`) | Cloud, outside the app | — | Built the schedule cards from the public factory guides once per vehicle model; we checked the published cards against the PDF page. |

The route between them — strict code first, then the on-device model, then the cloud only for what is left — is
`ios/CounterCheckCore/Sources/CCCore/Route.swift:69` (on the phone) and `:102` (the cloud step).

**Without the on-device model** (Apple Intelligence off, or an iOS 26 simulator): the app does not crash, but on the sample sheet 11 of 12 lines stay "Unknown · not checked yet"; only lines the strict code matches get a group.

## Known deviations from the guide

- RAV4, 30,000 miles: the card item reads "Perform Propeller shaft bolt (4WD)"; the guide (page 41) says "Re-torque propeller shaft bolt (4WD)". Same item and page, different verb.
- RAV4, 30,000 miles: the card's list of items not due at this mileage leaves out the vacuum pump vane replacement that the guide lists at 120,000 miles (page 53, note 8). No demo sheet has such a line.

## Known limitations

- A price read onto the wrong line (every price shifted by one row) keeps the same sum, so the totals check cannot see
  it. The app warns when exactly one line at the top or the bottom has no price — the usual sign of such a shift — and
  then does not fill that line from the printed total; it never moves a price, and the warning can also appear when
  nothing moved.
- The strict code reads a sheet's wording literally; a dealer wording it does not know goes to the on-device model,
  which keeps some due services as "repair or fee" (they still show up, just not as scheduled).
- Header lines are recognised by labels ("Customer:", "VIN", "RO #" …); a name printed in the price column without a
  label is not caught (lines without a price are never sent, which limits this).
- Cards are published for two vehicles so far (2024 Lexus RX 350 at 20,000 miles, 2024 Toyota RAV4 at 30,000 miles).

## Repository

| Path | What |
|---|---|
| `ios/CounterCheckApp` | The iOS app (SwiftUI): XcodeGen spec, screens, screen model tests, walkthrough UI test, scripts. |
| `ios/CounterCheckCore` | Swift core without Firebase: strict matcher, prices, totals, route, cloud request, privacy, Apple Vision line grouping (`CCCore`) and the on-device answer type (`CCDevice`). `swift test`. |
| `ios/CCFirebase` | Firebase AI Logic for iOS (Firebase Apple SDK 12.19.3): Apple Foundation Models on the device, Gemini for the cloud step, App Check, Remote Config, schedule cards from Firestore. |
| `web/core` | TypeScript core with the same matcher, route and cloud request (no photo reading), and its tests. |
| `shared/fixtures` | One set of test cases read by both cores (see its README). |
| `firestore.rules`, `firebase/rules-test` | Security rules and their emulator tests. |
| `remoteconfig.template.json` | Remote Config keys and defaults (same defaults in both cores). |

## Pre-existing work

This project builds on two of our earlier hackathon projects:

- **Menu Line Check** (AWS Builder Center hackathon, October 2026) — reading a car-service menu photo line by line.
  Reused here: about a quarter of the synthetic sheet-line names in `shared/fixtures` (33 service names from its menu
  set), and the way the measurement rendered and degraded synthetic sheets and called Apple Vision (the Vision
  observations in `shared/fixtures/vision` were produced with that helper). No Menu Line Check code is in this repository.
- **Line by Line** (PayPal AI Hackathon, November 2026) — the same "sheet → lines" domain. No code or data from it is in
  this repository.

New in this project: the comparison with the factory maintenance schedule (schedule cards, the strict matcher, the
labels), the route between the phone and the cloud with Firebase AI Logic, the iOS app, the line grouping for skewed
photos, the price and total checks, and all of the code here.

## License

Apache-2.0. See [LICENSE](LICENSE).

# Shared fixtures

The TypeScript core (`web/core`) and the Swift core (`ios/CounterCheckCore`) read these same files, so both
implementations are checked against one set of answers.

| File | What it holds | Where the expected answers come from |
|---|---|---|
| `cards/*.json` | 16 schedule cards (3 public factory guides × 5–6 mileages); file name = Firestore key | Built by a cloud model (gemini-4-hydrogen) from the public guides: PDF → schedule table → card by code. Known error kept on purpose: Subaru 60k lists differential oil as "replace" (the guide says inspect). These are test data; only cards checked by eye against the PDF are seeded to Firestore. |
| `strict-match.jsonl` | 1 536 OCR'd sheet lines with the item the strict matcher must return (or null) | The measured matcher run on these lines with the cards above |
| `h2-replay.jsonl` | The same lines with the recorded answers of the measurement: strict match, on-device model (Apple Foundation Models), cloud (Gemini 3.5 Flash-Lite, whole-sheet call) | Core measurement records; `expected-counts.json` holds the numbers the router must reproduce (1 false on-schedule in 1 152 lines, recall 309 / 384, 120 of 128 sheets need the cloud) |
| `cloud-request.json` | Cloud prompts byte for byte, with header lines (customer, VIN, RO, phone) that must be dropped | Built with the measured card text (v2) and rules (v2) |
| `prices.json` | Price tokens → integer cents + flag; seven noisy tokens are real Apple Vision output | Hand-written |
| `sheets-totals.json` | 6 sheets with their printed menu total, plus tampered copies (price without its point, lost cents, total +$99.99, no total) | Sheets of the measurement; tampered cases computed by hand |
| `vision/*.json` | Apple Vision observations of 5 sheet photos and the rows the measured grouping builds from them | Measured grouping code |
| `sheets-h2.json` | 25 more sheets (300 lines) with printed totals in integer cents; the last one is a tampered copy, printed total $99.99 too high | A second, independent fixture set prepared by another lane; cross-checked against the measurement data (300/300 lines, 25/25 totals) |
| `route-cases.json` | Route H2 cases: device answers, cloud answers, offline, errors | Hand-written from the route definition |
| `privacy.json` | Header lines that must never be sent, redaction of VIN / e-mail / phone | Hand-written; every name and number is made up |
| `ui-text.json` | Texts the screens show | Product text |

All sheets are synthetic (rendered and degraded like phone photos). About a quarter of the line names come from the
menu-line set of our earlier project Menu Line Check (see "Pre-existing work" in the top README); the rest were written
for this project. No real customer, dealer, VIN or repair order is in these files.

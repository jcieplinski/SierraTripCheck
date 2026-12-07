# Sierra Trip Check (SwiftUI, iOS 17+)

SF to Bridgeport via I-80, US-50 and US-395. Pulls weather, chain control and closures, and gives a GO / CAUTION / NO-GO verdict.

## Run it

Option A (XcodeGen):
1. `brew install xcodegen`
2. `cd SierraTripCheck && xcodegen`
3. Open `SierraTripCheck.xcodeproj`, set your Team under Signing, run on a device or simulator.

Option B (manual): new iOS App project (SwiftUI, iOS 17), delete the template files, drag in everything in `SierraTripCheck/`, and add `SierraTripCheckTests/` to a unit test target. Swift language mode 5.

Optional: Settings (gear icon) takes a free Nevada 511 developer key for Spooner Summit and Carson Valley road status.

## Data sources

| What | Source | Notes |
|---|---|---|
| Snow, wind gusts, ice, temps, alerts | api.weather.gov (NWS) | No key. Forecast covers about 7 days, so Dec 27 appears around Dec 20. |
| Chain control (R-0 to R-3, closed, held) | Caltrans CWWP2 `ccStatusD03.json`, `ccStatusD09.json` | Official feed, refreshed every minute. D3 = US-50 and I-80 east of Sacramento, D9 = US-395 Mono. |
| Planned lane and full closures | Caltrans CWWP2 `lcsStatusD03.json`, `lcsStatusD09.json` | Refreshed every 5 minutes. Works for future dates. |
| Nevada road status and closures | nvroads.com REST API | Needs a free developer key. Limit 10 calls/min. Tries v3 then v2. |
| Closure notices as text | roads.dot.ca.gov/?roadnumber=50, 395, 80 | HTML scrape, display only. Fragile by nature. |

## How the verdict works

Same scoring as the web version: alerts, forecast snow in your window, snow in the prior 48 hours, gusts, ice, freezing temps. Route score = worst point + 10% of the others. Under 3 GO, 3 to 6 CAUTION, 6+ NO-GO.

Road overlays:
- Full closure (Caltrans planned or Nevada) forces NO-GO.
- Chain control or traffic held/closed on your route forces NO-GO. R-1/R-2 raise the verdict to at least CAUTION. R-3 adds 3 points.
- Chain control and Nevada status describe now, so they only count when you depart within 36 hours. They are always shown.
- If a Caltrans chain-control feed fails, the verdict is at least CAUTION. A failed feed is never treated as "clear".

## Known gaps (check these first)

- This code was written without a Swift compiler. It parses cleanly but has not been built or run. Expect to fix a few small compile errors.
- The Caltrans and Nevada JSON shapes follow their published documentation. First run: the Road status section should list Echo Summit and Bridgeport chain-control points. If it says none while QuickMap shows signs, check the `route` and `latitude` fields in `RoadService.parseChain`.
- Storm closures and CHP holds sometimes show on QuickMap before they reach these feeds. That is why the manual "I see a closure" toggle exists.
- Caltrans District 4 (Bay Area I-80) is not included. Nevada incidents (`/get/event`) are not included.
- Scoring thresholds are judgment calls, not an official standard.

## Tests

`SierraTripCheckTests` covers feed parsing, closure detection, NWS time-interval parsing and snow pro-rating, and the three demo scenarios (quiet = GO, storm the day before = CAUTION, big storm = NO-GO).

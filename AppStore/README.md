# App Store listing

What goes into App Store Connect for the first release, in English (U.S.). Nothing here is submitted by itself: copy it over by hand.

## Texts (`en-US/`)

| File | Field | Limit |
|---|---|---|
| `name.txt` | App name | 30 characters |
| `subtitle.txt` | Subtitle | 30 characters |
| `promotional_text.txt` | Promotional text; can change without a new version | 170 characters |
| `description.txt` | Description | 4,000 characters |
| `keywords.txt` | Keywords, commas without spaces | 100 bytes |
| `release_notes.txt` | What's New | 4,000 characters |

App Store Connect has no What's New field for an app's first version. Until the second one, `release_notes.txt` is for TestFlight.

Category: Health & Fitness, with Sports as the second one.

Rules for a change: only what the shipped app does; no price; no medical claim, and the closing note stays; no em dash; no other company's app or brand among the keywords.

## Screenshots (`en-US/screenshots/`)

| Folder | Size | App Store Connect |
|---|---|---|
| `iphone-large` | 1320 × 2868 | iPhone, large display |
| `iphone-medium` | 1206 × 2622 | iPhone, medium display |
| `ipad` | 2064 × 2752 | iPad, 13-inch |
| `watch` | 422 × 514 | Apple Watch Ultra 3; smaller watches use these scaled |

They are the app's real screens with a sample runner's data: `StoreScreen` on iPhone and iPad, `SampleScreen` on the watch. The order and the captions are in `screenshots.tsv`. A PR that changes one of those (or a manual run of the "Store screenshots" workflow) makes them again, as the run's `store-screenshots-…` artifacts. Look at each picture before it goes into this folder: a map can come out without its tiles.

## Still the owner's

- The price (roadmap D-11).
- Turning on the privacy policy and support pages (D-03): repository Settings → Pages → Deploy from a branch → `main`, `/docs`. Then App Store Connect gets `https://attila-tamasi.github.io/pace-off-app/privacy.html` and `https://attila-tamasi.github.io/pace-off-app/support.html`. The privacy page says the same as the app's Legal screen (`LegalView`): change the two together.
- The copyright line, the App Review contact, the age rating, and the declaration on regulated medical devices.

## Notes for App Review

> Pace Off needs no login: choose "Continue without an account". It reads running, heart and sleep data from Apple Health, so on a device without any runs it shows how to log a first one, and the "Start running" plan on the Plan tab works without earlier data. The app has no server. If the user turns on weather-aware advice, the approximate location is used for an Apple Weather forecast. Suggestions are for general training, not medical advice.

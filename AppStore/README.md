# App Store listing

What goes into App Store Connect for the first release, in English (U.S.). `listing.md` has the texts, `screenshots/` the pictures, and [asc-push](https://github.com/attila-tamasi/asc-push) sends both to the version being prepared. It never submits the app for review with these commands:

```bash
cd AppStore
asc-push validate                        # the texts alone, no key needed
asc-push check                           # the key, the app and the version
asc-push metadata                        # what it would send; --apply sends it
asc-push screenshots --replace           # the same for the pictures
asc-push artwork --replace               # the same for the header and search results
```

It needs an App Store Connect API key with the App Manager role in `~/.appstoreconnect/private_keys/`, and `ASC_KEY_ID` and `ASC_ISSUER_ID` in the environment (asc-push's README). The key never goes into this repository.

## Texts

App Store Connect has no What's New field for an app's first version. Until the second one, asc-push leaves that field out, and the text is for TestFlight.

Category: Health & Fitness, with Sports as the second one.

Rules for a change: only what the shipped app does; no price; no medical claim, and the closing note stays; no em dash; no other company's app or brand among the keywords.

## Screenshots (`screenshots/en-US/`)

| Folder | Size | App Store Connect |
|---|---|---|
| `iphone-large` | 1320 × 2868 | iPhone, large display |
| `iphone-medium` | 1206 × 2622 | iPhone, medium display |
| `ipad` | 2064 × 2752 | iPad, 13-inch |
| `watch` | 422 × 514 | Apple Watch Ultra 3; smaller watches use these scaled |

They are the app's real screens with a sample runner's data: `StoreScreen` on iPhone and iPad, `SampleScreen` on the watch. The order and the captions are in `screenshots.tsv`. A PR that changes one of those (or a manual run of the "Store screenshots" workflow) makes them again, as the run's `store-screenshots-…` artifacts. Look at each picture before it goes into this folder: a map can come out without its tiles.

## Header and search results (`artwork/`)

`universal.png` (5244 × 2950, no alpha) fills both places on App Store Connect's "Header and Search Results" tab. It is the first iPhone screenshot's Today screen on the brand's blue with the track behind it, with the target card inside the area Apple never crops. `universal.html` is its source; render it again when that screenshot changes.

## Still the owner's

- The price (roadmap D-11).
- Turning on the privacy policy and support pages (D-03): repository Settings → Pages → Deploy from a branch → `main`, `/docs`. They have to answer before the app is submitted; `listing.md` already has the addresses `https://attila-tamasi.github.io/pace-off-app/privacy.html` and `https://attila-tamasi.github.io/pace-off-app/support.html`. The privacy page says the same as the app's Legal screen (`LegalView`): change the two together.
- The copyright line, the App Review contact, the age rating, and the declaration on regulated medical devices.

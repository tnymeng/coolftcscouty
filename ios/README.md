# Pit Scout for iPhone (SwiftUI)

Native iOS version of Pit Scout. Same live FTCScout data, and the same saved-data format as the website, so scouts on the app and on the web can combine backups.

## Install on your iPhone (free Apple ID works)

1. Open `ios/PitScout.xcodeproj` in Xcode 16 or newer.
2. Select the **PitScout** target → **Signing & Capabilities** → choose your **Team** (sign in with your Apple ID if asked).
   If Xcode says the bundle identifier is taken, change `com.tnymeng.pitscout` to something unique.
3. Plug in your iPhone, pick it as the run destination, press **Run** (⌘R).
4. First time only, on the iPhone: **Settings → General → VPN & Device Management** → trust your developer certificate.
   Developer Mode may also need turning on (**Settings → Privacy & Security → Developer Mode**).

With a free Apple ID the app expires after 7 days; just press Run again to reinstall. Your data stays on the phone.

## What's inside

- **Scout:** team search, watchlist, top teams; team pages with OPR, key numbers, BIOBUZZ scoring breakdown, match chart, events, upcoming matches, notes/tags, travel map.
- **Rankings / Events / Map:** region + season filters, sortable rankings, competition finder, event pages with teams, schedule + predictions, awards; city map of teams.
- **Matches:** preview (predicted score, both alliances with pit data, strategy notes, SWARM/POLLINATOR estimates) and full score breakdown after play.
- **Pit:** pick your event, team checklist, BIOBUZZ pit form with camera, next-match cards, schedule, drag-to-reorder pick list, CSV/backup export and backup import.

Requires iOS 17. Every push to `ios/` is compiled by the "iOS build check" GitHub Action.

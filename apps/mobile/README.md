# SongMate mobile

The SongMate app for iPhone and Android, built with Flutter. It talks to the
same API as the web app (`apps/api`) and has the same features.

## Features

Six tabs, as on the web: Home, Search, Create, Tools, Library and Profile.

| Area | What it does |
| --- | --- |
| Welcome and accounts | Use it as a guest, or create an account and sign in with email |
| Home | Recent songs and takes, the practice plan and progress |
| Search and catalog | Search your songs and the catalog; open a catalog song with its lyrics |
| Create | Write an idea (typed or dictated), pick a language (11), mood and style, hear style samples, get lyric suggestions, edit the lyrics, then make the song; keeps an idea history |
| Song page | Play versions, read the lyrics, make and share a lyric picture ("Dedicate"), sing, open in Tools |
| Sing | Sing studio with word-by-word lyrics, a pitch lane and loop practice of one line |
| Take review | Score, pitch over time, coach notes, take audio |
| Voice | Voice test (vocal range), pitch matching, voice profile and consent recording |
| Tools | Change singer, split vocals and music, make it longer, remix, replace a part, final polish, turn into notes, save as a song; works on your songs, an uploaded file or another tool's result |
| Note editor | Piano roll for "Turn into notes" results: move, stretch, add and erase notes, select with a box, undo, play, save, share as a `.mid` file |
| Library | Your songs, takes and tool results |
| Profile and Settings | Coach, account, appearance (light/dark), headphones reminder, privacy (delete voice data, clear this phone), server address, version |

Billing is turned off for now, so plans and credits are hidden. They show
again when the server reports billing as on.

Not in the app yet (web only):

- Lyric video (needs a video encoder)
- "Sing again" in the same key (a take doesn't keep its transpose)
- A note editor that isn't tied to a tool result

## Run it

You need Flutter 3.44 or newer and a running API (`apps/api`, port 8787).

```sh
cd apps/mobile
flutter pub get
flutter run                                   # simulator, emulator or a plugged-in phone
flutter run --dart-define=API_BASE_URL=https://api.example.com
```

Which server the app uses, first match wins:

1. An address typed in Settings → Server (kept on the phone)
2. `--dart-define=API_BASE_URL=…` at build time
3. The default: `http://10.0.2.2:8787` on the Android emulator, `http://localhost:8787` everywhere else

A real phone can't reach `localhost` on your computer. Use the computer's
local network address (for example `http://192.168.1.20:8787`, allowed on the
same Wi-Fi) or a public `https://` address.

Checks:

```sh
flutter analyze
flutter test
```

## Install on iPhone

This Mac has no Xcode, so iPhone builds run on GitHub Actions and go to
TestFlight. From TestFlight you install the app on any iPhone you invite.

### One-time setup

1. **Apple Developer account** (paid). In
   [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list),
   register the App ID `com.songmate.songmate`.
2. **App Store Connect app.** In [App Store Connect](https://appstoreconnect.apple.com) → Apps → "+",
   create an app named SongMate with the bundle id `com.songmate.songmate`.
3. **API key.** App Store Connect → Users and Access → Integrations →
   App Store Connect API → create a key with the App Manager (or Admin) role.
   Note the Key ID and Issuer ID and download the `AuthKey_XXXX.p8` file
   (it can be downloaded only once).
4. **A public https API.** iPhones block plain `http` outside the local
   network, so the API needs an `https://` address the phone can reach.
5. **GitHub settings** for the repo (Settings → Secrets and variables → Actions):

   | Kind | Name | Value |
   | --- | --- | --- |
   | Secret | `APP_STORE_CONNECT_KEY_ID` | Key ID from step 3 |
   | Secret | `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID from step 3 |
   | Secret | `APP_STORE_CONNECT_KEY_P8` | The whole contents of the `.p8` file |
   | Variable | `APPLE_TEAM_ID` | Your 10-character team id (Membership details) |
   | Variable | `SONGMATE_API_URL` | The `https://` API address from step 4 |

### Each build

1. GitHub → Actions → **iOS TestFlight** → Run workflow. You can type a
   different API address for this build; it must start with `https://`.
2. The workflow runs `flutter analyze` and `flutter test`, builds and signs
   the app (signing is automatic through the API key) and uploads it. The
   build number is the run number.
3. After Apple finishes processing (usually 5 to 30 minutes) the build shows
   in App Store Connect → TestFlight. Add yourself and testers under Internal
   Testing; the first external test needs a short Apple review.
4. On the iPhone, install the **TestFlight** app from the App Store, open the
   invite and tap Install.

The workflow lives in `.github/workflows/ios-testflight.yml`; export settings
are in `ios/ExportOptions.plist`.

### With Xcode instead

On a Mac with Xcode, plug in the iPhone and run
`flutter run --release --dart-define=API_BASE_URL=https://…`, choosing your
team in `ios/Runner.xcworkspace` → Runner → Signing & Capabilities the first
time. A free Apple ID works for this, but the app stops opening after 7 days.

## Android

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://…
```

The APK is in `build/app/outputs/flutter-apk/` and installs on any Android
phone that allows apps from unknown sources.

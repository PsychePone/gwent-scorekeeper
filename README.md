# Gwent Scorekeeper

A score counter for the physical Gwent card game (The Witcher 3 rules), for Android and iOS. One player creates a game, the others join over the same Wi-Fi, and everyone shares one live board. Each player edits their own cards, sees everyone else's as they're played, and the app does the maths.

The interface is in Polish when the phone's language is Polish, and in English otherwise.

<p align="center">
  <img src="docs/screenshots/board_weather.jpg" width="200" alt="Board with frost, fog and rain">
  <img src="docs/screenshots/board.jpg" width="200" alt="Board with engraved rows and ruby life gems">
  <img src="docs/screenshots/play_card.jpg" width="200" alt="Play a card: rows and abilities">
  <img src="docs/screenshots/muster.jpg" width="200" alt="Cards pulled by Muster">
</p>

## Features

- **Create / join over Wi-Fi, no server.** The host sets the rules and advertises the game over mDNS/Bonjour. Other players pick it from a list and only set their own nickname, faction and leader. Phones then talk directly over a WebSocket.
- **Game modes** from the official rules: duel, tournament (best of 3 games, faction locks), team 2 vs 2 (shared board, A1 B1 A2 B2 turns), 3–5 player free-for-all (points per opponent beaten), and solo against a virtual opponent (with the Leaders variant).
- **Leaders.** Pick one per faction (remembered, since the leader stays with the deck). Active abilities run once per game (weather, horn, row scorch…). Passive ones are always applied: The White Flame cancels opposing leaders, Invader of the North makes revives random, The Treacherous doubles spies, King Bran halves weather. A custom leader covers cards outside the built-in set.
- **Drops don't end the game.** The screen stays on during a game. If a phone sleeps or loses Wi-Fi it reconnects to its seat by itself, and the host keeps the game waiting. Closing the app is fine too: **Back to the game** in the menu resumes it, for the host as well.
- **NFC card tags (Android).** Stick a cheap NTAG213 sticker on each physical card and write the card to it once under **Card tags (NFC)** in the menu. During a game, holding a card to the back of the phone plays it: no typing. The tag holds a few bytes of JSON (`application/x-gwent-card`), so any NTAG sticker works.
- **Automatic scoring** in Witcher 3 order: weather → Tight Bond → Morale Boost → Commander's Horn. Heroes are immune to all of it.
- **Tight Bond pairs automatically**: cards in the same row with the same base strength count as a bond. Manual groups A/B/C cover the rare case of two different bond units with equal strength.
- **Scorch and Row Scorch, graveyard with Medic revive (or a random revive), spies** (a spy goes to the opponent's side but still belongs to whoever played it), **Decoy**.
- **Physical-edition abilities:** Berserker + Mardroeme (Berserker → Vildkaarl 14 with Morale, Young Berserker → Young Vildkaarl 8 with Tight Bond) and Summon (when the card leaves the battlefield, including at the end of a round, its side-deck card takes its place: Cow → Bovine Defense Force, Kambi → Hemdall, or your own).
- **Original card icons** for rows, abilities, weather and factions (the hero card uses a gold star).
- **A wooden table with live weather.** Rows are grooves cut into the planks with the row symbol engraved in the middle; frost, fog and rain are animated by a fragment shader (in the browser guest too, via WebGL). Animations stop when the system asks for reduced motion.
- **GWENT font** for titles, strengths and scores, loaded from `assets/fonts/` (see [assets/fonts/README.md](assets/fonts/README.md)).
- **Random outcomes are drawn by the app** and shown in a dialog: which Monsters unit stays, which cards Skellige revives, random revives.
- **All five standard factions** with their perks: Northern Realms (draw a card after each round won), Nilfgaard (wins ties), Scoia'tael (chooses who starts), Monsters (keep one unit), Skellige (2 cards back in round 3).
- **Two turn modes** for duels: free play, or enforced turns where a round ends when everyone has passed. You can also choose who starts the first round and the rounds after it (by default the round winner, as the manual says). Every setup choice is remembered.
- **Join from a browser, no install.** A friend with an iPhone (or any phone without the app) scans a QR code shown by the host and plays in Safari or Chrome on the same Wi-Fi.
- **One-device mode** for counting both sides on a single phone (duel, tournament, solo).
- **Self-update** (Android): the app checks GitHub Releases on launch, then downloads and installs the new APK.

## Card icons and copyright

The row, ability, weather and faction icons in `assets/card_icons/` are artwork from The Witcher 3: Wild Hunt and the Gwent card game, and the GWENT font in `assets/fonts/` is by CD PROJEKT RED and Nicolai Gogoll. They are the property of CD PROJEKT S.A. (CD PROJEKT RED). This is a free, non-commercial fan project, not affiliated with or endorsed by CD PROJEKT. The icons and the font are included for personal use only and will be removed on request. Gwent, The Witcher and related marks are trademarks of CD PROJEKT S.A.

## Textures

The wood textures in `assets/textures/` are made from [Weathered Brown Planks](https://polyhaven.com/a/weathered_brown_planks) and [Wood Table Worn](https://polyhaven.com/a/wood_table_worn) by [Poly Haven](https://polyhaven.com), released under CC0. Thanks!

## Install

### Android

Download `gwent-scorekeeper-<version>.apk` from the [latest release](../../releases/latest) and open it. Android will ask you to allow installs from your browser or file manager. After that, new versions show up as a banner in the app menu.

Android may still warn about an app from an unknown developer (Play Protect). That's normal for apps installed outside Google Play. Every release is signed with the same key, so updates install over the existing app without errors.

### iOS

Apple only allows signed apps, so CI publishes an **unsigned** `gwent-scorekeeper-<version>-unsigned.ipa`. Ways to install it:

1. **Sideloadly or AltStore** (Windows or macOS) with a free Apple ID. The tool signs the IPA with your account and installs it over USB. With a free Apple ID the app expires after 7 days. Re-sign it (AltStore can refresh automatically), or reinstall it from the newest release.
2. **Apple Developer Program** (99 USD/year). Signed builds last a year and you can distribute through TestFlight, which also handles updates. You'd need to add signing to CI: certificates plus a provisioning profile.
3. **Xcode on a Mac**: open `ios/Runner.xcworkspace`, select your Apple ID team, and run on the device.

iOS apps can't update themselves outside the App Store or TestFlight. When a new version is out, the menu shows a banner that opens the release page.

On first launch iOS asks for **Local Network** access. Allow it, or the app won't find other players.

## Playing over Wi-Fi

1. The host taps **Create game**, sets their nickname, faction and leader, picks the mode and rules, and taps **Create game**.
2. The others tap **Join game**, set their nickname, faction and leader, and pick the game from the list.
3. The host sees everyone in the room (in team play, tap a player to switch teams) and taps **Start game**.

The host phone applies every move and sends the full state to everyone, so all boards always match. If a phone drops off, the game waits for it, and that phone reconnects as soon as it can.

### Friend without the app (e.g. iPhone)

1. On the phone with the app, open **Play over Wi-Fi** and tap **Player without the app?**. A QR code appears.
2. Your friend scans it with the phone camera. They need to be on the same Wi-Fi, or on your hotspot.
3. The game page opens in their browser. They enter a nickname, pick a faction and leader, and tap **Join the game**. They show up in your room.

The host phone serves the page itself, so no internet connection or installation is needed. Browser guests play under the host's match settings.

Some guest or office Wi-Fi networks isolate devices from each other. Discovery won't work there. A home router or a phone hotspot works fine.

## Development

```bash
flutter pub get
flutter test            # engine tests
flutter run
```

- `lib/engine.dart`: game state, scoring and actions, in pure Dart. It's unit tested in `test/engine_test.dart`.
- `lib/net.dart`: rooms (create, browse, join), the host-authoritative WebSocket session, reconnection and resume.
- `lib/updater.dart`: GitHub Releases update check and APK install.
- `lib/i18n.dart`: Polish and English strings. Engine messages are translation keys, so two phones with different languages can play together.
- `lib/ui/`: menu, setup, room, join, board and bottom sheets.
- `assets/web/guest.html`: the browser guest client. The host app serves it at `/` with the string table injected, and it speaks the same WebSocket protocol as the app.

## Releases and signing

`.github/workflows/release.yml` runs on every push to `main`. It runs analysis and tests, builds the APK and an unsigned IPA, and publishes release `v1.0.<run number>`. The build number equals the run number, which is how the app tells whether an update is newer.

A release is only published when the Android signing key is available. Add these **repository secrets** (Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | the release keystore (`.jks`), base64-encoded |
| `ANDROID_KEYSTORE_PASSWORD` | keystore and key password |

The key alias is `gwent`. For local release builds, create `android/key.properties` (git-ignored):

```properties
storeFile=/path/to/gwent-release.jks
storePassword=...
keyAlias=gwent
keyPassword=...
```

Keep the keystore safe. If it's lost, existing installs can't be updated, and every player has to uninstall and reinstall.

## License

MIT

## Downloads

Latest release: [all files and release notes](https://github.com/PsychePone/gwent-scorekeeper/releases/latest)

| Platform | File |
| --- | --- |
| Android | [gwent-scorekeeper.apk](https://github.com/PsychePone/gwent-scorekeeper/releases/latest/download/gwent-scorekeeper.apk) |
| iOS (unsigned, for sideloading) | [gwent-scorekeeper-unsigned.ipa](https://github.com/PsychePone/gwent-scorekeeper/releases/latest/download/gwent-scorekeeper-unsigned.ipa) |

Older versions are on the [releases page](https://github.com/PsychePone/gwent-scorekeeper/releases).

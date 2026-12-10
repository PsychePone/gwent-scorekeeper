# Gwent Counter

A score counter for the physical Gwent card game (The Witcher 3 rules), for Android and iOS. Two phones on the same Wi-Fi find each other and share one live board. Each player edits their own cards, sees the opponent's cards as they're played, and the app does the maths.

The interface is in Polish when the phone's language is Polish, and in English otherwise.

## Features

- **Wi-Fi multiplayer, no server.** Phones find each other on the local network over mDNS/Bonjour. Pick a player from the list and send an invite. After that the phones talk directly over a WebSocket.
- **Automatic scoring** in Witcher 3 order: weather → Tight Bond → Morale Boost → Commander's Horn. Heroes are immune to all of it.
- **Tight Bond pairs automatically**: cards in the same row with the same base strength count as a bond. Manual groups A/B/C cover the rare case of two different bond units with equal strength.
- **Scorch and Row Scorch, graveyard with Medic revive, spies** (a spy goes to the opponent's side but still belongs to whoever played it).
- **All five standard factions** with their perks: Northern Realms (draw a card after each round won), Nilfgaard (wins ties), Scoia'tael (chooses who starts), Monsters (keep one unit), Skellige (2 cards back in round 3).
- **Two turn modes**: free play, or enforced turns where a round ends when both players pass. You can also choose who starts the first round and the rounds after it. Every setup choice is remembered.
- **Join from a browser, no install.** A friend with an iPhone (or any phone without the app) scans a QR code shown by the host and plays in Safari or Chrome on the same Wi-Fi.
- **One-device mode** for counting both sides on a single phone.
- **Self-update** (Android): the app checks GitHub Releases on launch, then downloads and installs the new APK.

## Install

### Android

Download `gwent-counter-<version>.apk` from the [latest release](../../releases/latest) and open it. Android will ask you to allow installs from your browser or file manager. After that, new versions show up as a banner in the app menu.

Android may still warn about an app from an unknown developer (Play Protect). That's normal for apps installed outside Google Play. Every release is signed with the same key, so updates install over the existing app without errors.

### iOS

Apple only allows signed apps, so CI publishes an **unsigned** `gwent-counter-<version>-unsigned.ipa`. Ways to install it:

1. **Sideloadly or AltStore** (Windows or macOS) with a free Apple ID. The tool signs the IPA with your account and installs it over USB. With a free Apple ID the app expires after 7 days. Re-sign it (AltStore can refresh automatically), or reinstall it from the newest release.
2. **Apple Developer Program** (99 USD/year). Signed builds last a year and you can distribute through TestFlight, which also handles updates. You'd need to add signing to CI: certificates plus a provisioning profile.
3. **Xcode on a Mac**: open `ios/Runner.xcworkspace`, select your Apple ID team, and run on the device.

iOS apps can't update themselves outside the App Store or TestFlight. When a new version is out, the menu shows a banner that opens the release page.

On first launch iOS asks for **Local Network** access. Allow it, or the app won't find other players.

## Playing over Wi-Fi

1. Both players open **Play over Wi-Fi**, set a nickname, faction and rules, then tap **Find players**.
2. Each phone lists the other players on the network. Tap **Invite** next to the player you want.
3. The invited player sees your rules and accepts. The game starts on both phones.

The invited phone acts as host: it applies every move and sends the full state to the other phone, so both boards always match. If the connection drops, both players return to the menu.

### Friend without the app (e.g. iPhone)

1. On the phone with the app, open **Play over Wi-Fi** and tap **Player without the app?**. A QR code appears.
2. Your friend scans it with the phone camera. They need to be on the same Wi-Fi, or on your hotspot.
3. The game page opens in their browser. They enter a nickname, pick a faction and tap **Join the game**. You accept, and you're playing.

The host phone serves the page itself, so no internet connection or installation is needed. Browser guests play under the host's match settings.

Some guest or office Wi-Fi networks isolate devices from each other. Discovery won't work there. A home router or a phone hotspot works fine.

## Development

```bash
flutter pub get
flutter test            # engine tests
flutter run
```

- `lib/engine.dart`: game state, scoring and actions, in pure Dart. It's unit tested in `test/engine_test.dart`.
- `lib/net.dart`: mDNS discovery, invites and the host-authoritative WebSocket session.
- `lib/updater.dart`: GitHub Releases update check and APK install.
- `lib/i18n.dart`: Polish and English strings. Engine messages are translation keys, so two phones with different languages can play together.
- `lib/ui/`: menu, setup, lobby, board and bottom sheets.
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

Latest release: [all files and release notes](https://github.com/PsychePone/psychepone-gwent-counter/releases/latest)

| Platform | File |
| --- | --- |
| Android | [gwent-counter.apk](https://github.com/PsychePone/psychepone-gwent-counter/releases/latest/download/gwent-counter.apk) |
| iOS (unsigned, for sideloading) | [gwent-counter-unsigned.ipa](https://github.com/PsychePone/psychepone-gwent-counter/releases/latest/download/gwent-counter-unsigned.ipa) |

Older versions are on the [releases page](https://github.com/PsychePone/psychepone-gwent-counter/releases).

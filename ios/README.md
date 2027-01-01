# Darkbox for iPhone

SwiftUI and Metal, iOS 17 or later, no third-party packages. Everything stays on the phone. The interface is in Chinese and English.

## Install on your own iPhone

1. Open `ios/Darkbox.xcodeproj` in Xcode.
2. Select the Darkbox target, then Signing & Capabilities, and choose your Apple account as the team. A free Personal Team works. If the bundle identifier is taken, change it.
3. Connect the iPhone, select it at the top and press ⌘R. The first time, turn on Developer Mode on the phone and trust your account under Settings > General > VPN & Device Management.

Apps signed with a free account stop opening after 7 days. Press ⌘R again to renew, or to install a newer version after `git pull`. The rolls on the phone are kept, as long as the app is not deleted.

## What is where

- `Darkbox/Engine`: negative conversion, film simulation, borders and video. The maths and the shader are ports of `engine.js`, the engine of the web version under `web/`.
- `Darkbox/Store`: the app's state. `Darkroom` holds rolls and frames, `Lab` does the slow file work, `Disk` knows where files are, `Exporter` saves to Photos.
- `Darkbox/Camera`, `Darkbox/Views`: the camera and the interface.
- `DarkboxTests`: compares the engine with pictures and numbers made by `engine.js`, and checks that rolls survive restarts and failures.
- `Darkbox/Resources/Localizable.xcstrings`: the English texts. In the code every text is written in Chinese inside `tr(…)`, which gives it in the language chosen in the settings. `scripts/check-strings.js` finds texts that miss `tr` or their translation.
- Type uses `scaledFont`, so that it follows the text size chosen in iOS. Only what stands on the camera, film, its boxes and the developing line has a fixed size.
- `Darkbox/Resources/RollPacks`: the packs of the films, the same pictures as in the web version. They are named after the film and the format. `PackPlace` knows where things are in them.
- `scripts/make-fixtures.js`: makes the test pictures again. They are drawn by the script; no photographs are used.
- `scripts/screenshots.sh`: one screenshot per screen from a simulator.

Saved rolls are one JSON file plus the pictures. Pictures that the file does not know, or all of them if it is damaged, are found again at the next start. When a saved type changes, older files must still open; `testOldLibraryStillOpens` checks this.

## Tests

Press ⌘U in Xcode, or run `xcodebuild test -project ios/Darkbox.xcodeproj -scheme Darkbox -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`. GitHub runs them for every pull request that touches `ios/`.

## Licence

See [the main README](../README.md#licence). The licence texts ship in the app. Its settings page shows the film data licence in full and names the font licence.

The bundled ZCOOL QingKe HuangYou font only holds the two characters of the app's name.

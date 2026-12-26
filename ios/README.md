# Darkbox for iPhone

SwiftUI and Metal, iOS 17 or later, no third-party packages. Everything stays on the phone. The interface is in Chinese.

## Install on your own iPhone

1. Open `ios/Darkbox.xcodeproj` in Xcode.
2. Select the Darkbox target, then Signing & Capabilities, and choose your Apple account as the team. A free Personal Team works. If the bundle identifier is taken, change it.
3. Connect the iPhone, select it at the top and press ⌘R. The first time, turn on Developer Mode on the phone and trust your account under Settings > General > VPN & Device Management.

Apps signed with a free account stop opening after 7 days. Press ⌘R again to renew. The rolls on the phone are kept, as long as the app is not deleted.

## What is where

- `Darkbox/Engine`: negative conversion, film simulation, borders and video. The maths and the shader are ports of `engine.js`, the engine of the web version under `web/`.
- `Darkbox/Store`: the app's state. `Darkroom` holds rolls and frames, `Lab` does the slow file work, `Disk` knows where files are, `Exporter` saves to Photos.
- `Darkbox/Camera`, `Darkbox/Views`: the camera and the interface.
- `DarkboxTests`: compares the engine with pictures and numbers made by `engine.js`, and checks that rolls survive restarts and failures.
- `scripts/make-fixtures.js`: makes the test pictures again. They are drawn by the script; no photographs are used.
- `scripts/screenshots.sh`: one screenshot per screen from a simulator.

Saved rolls are one JSON file plus the pictures. When a saved type changes, older files must still open; `testOldLibraryStillOpens` checks this.

## Tests

Press ⌘U in Xcode, or run `xcodebuild test -project ios/Darkbox.xcodeproj -scheme Darkbox -destination 'platform=iOS Simulator,name=iPhone 17 Pro'`. GitHub runs them for every pull request that touches `ios/`.

## Changing text in the display font

`Font.display` uses a subset of ZCOOL QingKe HuangYou that only holds the characters it is used for. A character that is missing falls back to the system font without a warning. To add some, download the font from Google Fonts and rebuild the file with fontTools, listing every character that is needed:

`pyftsubset ZCOOLQingKeHuangYou-Regular.ttf --text="..." --output-file=ios/Darkbox/Resources/Fonts/ZCOOLQingKeHuangYou-Subset.ttf`

## Licences

- `Darkbox/Resources/Films`: derived from [spektrafilm](https://github.com/andreavolpato/spektrafilm) by Andrea Volpato, CC BY-SA 4.0. See `SPEKTRAFILM_LICENSE.txt` and `CHANGELOG.txt` there. Both ship in the app and are shown on its About page.
- `Darkbox/Resources/Fonts`: SIL Open Font License 1.1, texts next to the fonts. ZCOOL QingKe HuangYou is subset to the words the app uses.

# ChalkScript Try

A small iPad app that plays an explainer document on the package's learner's screen
(`GuidedView`), so that an explainer can be tried by hand on a touch screen. It is the package's
own views in a second host. It is not a product and keeps no record of a learner.

## What it does

- It lists the documents built into it: the two examples of `docs/format/examples` and the clock
  of the studio's test fixtures.
- It opens a `.explainer` file from the Files app, either from its own list or when the file is
  opened with it from Files.
- It plays the document's watched part, its do it with me and its try one. A document with no
  step for a learner to do is played as watched steps only.
- The options are behind a control at the top right that opens only when it is held for a second
  and a half, so that a child does not open it by a tap. They set which steps the learner does
  (every step, or backward fading at a chosen visit), the part to start from, the sample
  problem, whether the lines are spoken, the writing hand, and whether the size of each contact
  on the drawing is shown.
- The lines are spoken with the system voice.

## Build for the simulator

    brew install xcodegen
    TryApp/build.sh

The script generates `ChalkScriptTry.xcodeproj`, builds the app for the iPad simulator into
`TryApp/build`, and prints the app's path. Nothing is signed.

## Run on an iPad

The iPad needs iPadOS 27 and Developer Mode (Settings, Privacy & Security, Developer Mode).

1. Run `TryApp/build.sh open`. It generates the project and opens it in Xcode.
2. Connect the iPad, and choose it as the run destination in the toolbar.
3. Give the signing team. If `Studio/Config/Local.xcconfig` exists, its team is used and there is
   nothing to do. Otherwise copy `TryApp/Config/Local.xcconfig.template` to
   `TryApp/Config/Local.xcconfig` with your team id and run `TryApp/build.sh open` again, or
   choose the team in the target's Signing & Capabilities pane.
4. Press Run. With a free Apple account the app's identifier must be one no other team has used;
   set `TRY_BUNDLE_IDENTIFIER` in `Local.xcconfig`.

To open a document of your own, put the `.explainer` file where the Files app can reach it
(iCloud Drive or AirDrop), and choose "Open a document from Files" in the app.

## Measuring a hand

On iOS the drawing follows one touch and ignores a contact larger than a fingertip
(`Sources/ChalkScript/Player/TouchTracking.swift`). The limit, 40 points, is a first value that
has not been measured against a child's hand. With "Show touch sizes" on, the bar at the top
shows the largest radius of each contact as it lifts and whether the drawing followed it, which
is how the limit is checked on a device.

The distance within which a touch takes hold of a drag's handle is the act's `pad` in the
document (24 units without one). To try another, change `pad` in the document and open it again.

## Tests

`ChalkScriptTryUITests` drives the app in the simulator: it opens the clock, turns the short
hand through the drawing's touch layer, and reads the element a screen reader is given. A
simulated touch is one small contact, so these tests say nothing of a hand.

    xcodebuild -project TryApp/ChalkScriptTry.xcodeproj -scheme ChalkScriptTry \
        -destination 'platform=iOS Simulator,name=iPad mini (A17 Pro)' test

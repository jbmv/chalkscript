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
- A bar above the learner's screen is for the adult who is trying the explainer. It goes back to
  the list, plays a chosen part from its start, and starts the explainer over, each by a tap.
- A progress dot plays its step when it is pressed. A learner's dots only show progress, so an
  option turns this off for a child's session.
- The options are behind a control at the top right that opens only when it is held for a second
  and a half, so that a child does not open it by a tap. They set which steps the learner does
  (every step, or backward fading at a chosen visit), the sample problem, whether a dot plays
  its step, whether the lines are spoken, the writing hand, the largest contact the drawing
  follows, and whether the size of each contact on the drawing is shown.
- The lines are spoken with the system voice.

## Build for the simulator

    brew install xcodegen
    TryApp/build.sh

The script generates `ChalkScriptTry.xcodeproj`, builds the app for the iPad simulator into
`TryApp/build.noindex`, and prints the app's path. Nothing is signed.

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

On iOS the drawing follows one touch and ignores a contact larger than a finger
(`Sources/ChalkScript/Player/TouchTracking.swift`). The limit is 90 points and is changed in the
options. It is set so that a finger is not turned away: readings of `UITouch.majorRadius` that
others have published for an iPad put a fingertip at 12 to 31 points, a finger laid flat at 51 to
64, and a hand at 115 and over. These come from older devices, and the limit has not been
measured against a child's hand.

With "Show touch sizes" on, a line under the bar gives each contact as it lifts: the radius it
landed with, the largest it had, and why it was or was not followed. A second line says whether
the controls beside the drawing take a press, and names the control whose press was last
ignored. The controls ignore a press while a touch is on the drawing and for a second after it
lifts, which is the rule for a resting palm.

The distance within which a touch takes hold of a drag's handle is the act's `pad` in the
document (24 units without one). To try another, change `pad` in the document and open it again.

## Tests

`ChalkScriptTryUITests` drives the app in the simulator: it opens the clock, turns the short
hand through the drawing's touch layer, reads the element a screen reader is given, and gets
around by the bar, a dot and Again. A simulated touch is one small contact, so these tests say
nothing of a hand.

    xcodebuild -project TryApp/ChalkScriptTry.xcodeproj -scheme ChalkScriptTry \
        -destination 'platform=iOS Simulator,name=iPad mini (A17 Pro)' test

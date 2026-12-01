# ChalkScript Studio, the app

ChalkScript Studio is the macOS app in which an explainer is made. A person keeps it open beside
Claude's desktop app or Claude Code, asks the agent for a change, and sees the change played in the
studio's window. The agent reaches the studio through the helper, `chalkscript-mcp`, in the
protocol of [helper-protocol.md](helper-protocol.md). This document says how the app is built,
what it does and what it does not do yet.

## Building

XcodeGen and Xcode are needed. From a checkout of this repository:

```
Studio/build.sh
```

It generates `Studio/ChalkScriptStudio.xcodeproj` from `Studio/project.yml`, builds the app into
`Studio/build.noindex/`, builds the desktop extension from the app's helper, and prints the paths
of both. The folder's name ends in `.noindex` so that Spotlight does not offer a built copy beside
the installed app. The generated project and `Studio/build.noindex/` are not committed. Run
`xcodegen generate` in `Studio/` to open the project in Xcode instead.

The script builds the Debug configuration by default. The Release configuration does not build
with Swift 6.4.2, whose optimiser crashes on the engine (`swift build -c release` fails the same
way).

**Signing.** The signing team is read from `Studio/Config/Local.xcconfig`, which is not committed.
Copy `Studio/Config/Local.xcconfig.template` to that name and give your team id. Without the file,
the app is signed ad hoc and runs only on the Mac that built it.

## Where things are

| Path | Holds |
|---|---|
| `Sources/ChalkScriptStudioCore/` | Everything that is not user interface: the open project and its documents, checking, applying and saving an edit, watching the folder, and the studio's end of the helper protocol. `swift test` covers it. It also holds the options bar, so that `swift test` can read what a screen reader is given by it. |
| `Studio/Sources/` | The window, in SwiftUI. |
| `Studio/UITests/` | The UI tests, which take the screen, and the script that runs them (see Testing). |
| `Studio/Extension/` | The desktop extension's `manifest.json` and the script that packs it. |
| `Studio/Scripts/drive-helper.py` | An MCP client that drives the helper over stdio, for testing the loop without Claude. |
| `docs/format/authoring-guide.md` | The guide the helper's `guide` tool returns. |

The app carries the helper at `Contents/Helpers/chalkscript-mcp`, and the example documents of
`docs/format/examples/` as resources.

## What it does

- **A project folder.** The app opens a folder of `.explainer` documents, by default
  `~/Documents/ChalkScript`. The first time, it makes the folder and copies the example documents
  into it. File > Open Project Folder chooses another, and File > Add Example Documents copies any
  example that is missing. A document is named by its path in the folder without `.explainer`.
- **Making a document.** The studio makes documents. The agent's `create` tool, which the person
  asks for by saying what the explainer is to be about, writes a small starter document to the
  project folder's top level, named from its title, as the helper protocol's section 6.8 says; or
  a copy of another document of the project, with its own `id` and title. The studio reads the
  folder again at once, lists the new document, selects it and shows it in the Square preview,
  where it draws "Ask Claude to make this explainer." until the agent builds it. The code that
  does so is `StudioModel.createDocument(title:name:from:)`.
- **New Explainer.** File > New Explainer (Command-N) makes the same starter document from the
  window. Its sheet asks for a title and nothing else; the document's name and `id` are made
  from the title, with `-2` added when the name is taken. Create is unavailable while the title
  is empty, Return in the field creates, and Cancel or Escape makes nothing. If the document
  cannot be made, the sheet stays open and says why.
- **Open Document.** File > Open Document (Shift-Command-O) asks for a `.explainer` file. A file
  the project already lists is selected, and nothing is copied. A file from anywhere else is
  copied, byte for byte, to the project folder's top level and the copy is selected; the original
  is not changed, and later edits are made to the copy. The studio copies the file because an
  agent reaches a document by its name in the project folder, so a document opened where it lies
  could not be shared with one. The copy keeps the file's name when that is a valid document name
  and otherwise gets one made from it as from a title; a name the project has gets `-2`, `-3`
  and so on. The document's `id` is left as the file has it. The status line says where the copy
  came from and what it is named until the copy changes or another document is selected. If the
  file cannot be copied, an alert says why. Opening is not a step of Edit > Undo. The code is
  `StudioModel.openDocument(at:)`. In a debug build, the distributed notification
  `org.chalkscript.studio.openDocument`, with a file's path as its object, does the same without
  asking which file.
- **Opening from Finder.** The app declares the `.explainer` document type
  (`org.chalkscript.explainer`, a kind of JSON) in `Studio/project.yml`, so Finder offers
  ChalkScript Studio under Open With for such a file, and a file can be dropped on the app's
  icon. Each file is opened as File > Open Document opens one, in the one window: a file of the
  project is selected, and any other is copied into the project folder and the copy selected.
  When several files are opened at once, the last is the one shown, a file given twice is opened
  once, and the status line names the copies when there is more than one. A file that cannot be
  opened is named in an alert, and the others are still opened. Files the app is launched with
  are opened once the project folder is open. The code is `StudioDelegate.application(_:open:)`
  and `StudioModel.openDocuments(at:)`.
- **Rename, Duplicate and Move to Trash.** A document's context menu in the sidebar holds the
  three commands, with Show in Finder and Open in Text Editor. **Rename** opens a sheet that
  asks for a title, with the present one filled in. The title, the file's name and the
  document's `id` change together: the name is made from the title as New Explainer makes it,
  the file keeps its folder, and a name another document has gets a number added. The document
  stays selected if it was, on the step and with the problem it was shown with. An agent that
  holds the old name is told that no document has it. **Duplicate** makes a copy at the project
  folder's top level, titled as the original with "copy" added, and "copy 2" and so on when
  that title is in use, with the name and `id` made from that title, and selects it. **Move to
  Trash** asks first, then moves the file to the Mac's Trash, from which Finder's Put Back
  returns it to the project, where the studio lists it again. If the document was selected, the
  one after it in the sidebar is selected, or the one before it when it was the last. Rename
  and Duplicate are unavailable for a file that cannot be read as a document. None of the three
  is a step of Edit > Undo. After a rename, Edit > Undo still takes back the edits made before
  it, on the renamed document, which keeps the title, name and `id` the rename gave it. Move to
  Trash forgets the steps made on the document it removes and keeps those made on the others. A
  step is never done to a document other than the one it was made on, whatever has since taken
  its name, and opening another project folder forgets every step. The code is
  `StudioModel.renameDocument(_:title:)`, `duplicateDocument(_:)` and `trashDocument(_:)`. An
  agent has no tool for renaming or removing a document.
- **Playing.** The window plays the selected document's watched steps with the engine's player and
  view (`ExplainerView`), for a problem chosen from the document's samples or typed within its
  parameters, in a chosen wording and language, paced or skippable. In either playback a click on
  a progress dot plays that step from the picture before it (`ExplainerView`'s `dotsJump`). Lines are shown, and are
  spoken only when Speak lines is ticked. Without it the window plays with `EstimatedVoice`, a
  stand-in that says nothing and finishes each line once its estimate has passed on the player's clock: 0.3 seconds
  and a third of a second for each word of the spoken form (`ReadingTime.seconds`), divided by
  the player's pace, and nothing for a line with no spoken form. It reaches a mark of a line after
  the estimate of the words before it. A `wait: "voice"` or a wait for a mark therefore
  holds and a step lasts about as long as it would spoken. The estimate was fitted to the system
  voice at its default rate and is not the time of any particular voice. The voice is chosen in
  one place, `StudioModel.makeVoice`, for the watched part and for do it with me alike: the
  player moves the voice's time while a line is said, whether or not a motion plays.
- **Do it with me.** The control labelled "Part", at the start of the second row, chooses the
  part of the learner's version that the window plays: **Watch**, the watched steps in the
  studio's own player, or **Do it with me** (EXP-14), which is played by the package's player
  for the learner (`GuidedPlayer` in `GuidedView`, from `GuidedDocument`). There the mouse is
  the learner's pencil: a click on the drawing is a tap and a drag is a stroke, read against
  the step's targets as section 15.3 of the format reference states. A miss shows its line
  under the caption, a step's tally is drawn under that, and Show me plays the step as
  watched, all as an app shows them. Start begins the part. A click on a progress dot plays
  that step, as does a click on a finding. The part is played on the problem shown in the
  options bar. An app plays it on another problem of the same kind (the format reference,
  section 5.5); the studio does not, so that the problem under test is the one chosen. It is
  always paced, since the skippable playback has only the watched part: the Playback control
  is unavailable meanwhile, and its choice is used again in Watch. Preview, Appearance, App
  arrangement, Reduce Motion and Speak lines apply as they do to the watched part. After the
  last step the player goes on to What if?, for a document that has one, and then offers Try
  one, which shows the document's `try`, and then Watch again, which returns the window to
  Watch. A document none of whose steps has an `act` has
  no do it with me: the control is unavailable, "No act" stands beside it, and its help gives
  the reason in full. The same is done, with its own reason, when the problem shown has no
  step the learner does, or the wording lacks an entry that do it with me says. Another
  document is first shown in Watch, and an agent's `show` returns the window to Watch. The
  choice is the window's: it changes nothing in the document and is not one of Edit > Undo's
  steps. The code is `StudioModel.setPart(_:)` and `StudioModel.guided`.
- **What if?** For a document whose `whatIf` can be played, the Part control has a third part,
  **What if?** (EXP-15; section 15.6 of the format reference). Choosing it opens the part at
  once, in the same player as do it with me and on the problem shown, with every step done as
  it is watched, so that the part can be tried without doing the steps first. The opening
  plays, the first goal's line is shown, and the mouse then drags the handle; a release that
  meets the goal says its line and the next goal opens, and Show me moves the handle to where
  the goal is met. After the last goal the player offers Try one. The control also shows What
  if? as the part chosen when the player reaches it from the last step of do it with me, and
  Do it with me can then be chosen to start that part again. Playback and the Learner does
  menu are unavailable meanwhile, since the part is paced and has no steps. A document
  without a `whatIf` has the two parts alone; with the third, the control and the Learner
  does menu are wider together than the pane of a window of the least width, and the menu
  then goes to the next row. Where a document has a `whatIf` that cannot be
  played, because do it with me cannot be played or the wording chosen lacks an entry the
  part says, the control does not offer it and its help gives the reason. An edit to the
  document while the part is shown starts the part again. The code is `PreviewPart.whatIf`,
  `StudioModel.hasWhatIf` and `StudioModel.shownPart`.
- **A drag's handle without the mouse.** While a step waits for a drag that names a handle, such
  as the clock's short hand, the handle is an element over the drawing that takes the
  keyboard's focus (EXP-14, `GuidedView`). Tab reaches it after the progress dots; with
  VoiceOver on, a click on the drawing gives it the focus as well, so that the click is spoken. The Right and Up Arrows move it one place of rest
  on, the Left and Down Arrows one back, and Return or Space checks it where it is, which stands
  in for letting go; a focus ring is drawn round the drawing while it has the focus, and a mouse alone does not
  give it. With VoiceOver on, the
  same keys serve, and VoiceOver speaks the handle as a slider named and valued by the step,
  such as "pointing to the twelve, the short hand, slider", and each place it is moved to.
  VoiceOver's own keys reach it too: VO-Right (Control-Option-Right Arrow) moves VoiceOver's
  cursor through the window to the handle, VO-Shift-Down starts interacting with it, VO-Right
  and VO-Left move it, VO-Shift-Up stops interacting, and VO-Space checks it. Under VoiceOver's
  default settings the pointer resting on the handle says nothing (VoiceOver Utility,
  Navigation, Mouse pointer); a click on it is spoken because the click gives it the focus. A
  miss's line, or a hint, is shown under the caption and takes no focus, so with VoiceOver on
  and the window's voice not saying lines, the player has VoiceOver announce it as it appears
  (EXP-14, `GuidedPlayer.announce`). So are the lines said once a step is done right, and the line
  said when a What if? goal is met (EXP-15). When the voice says a line, VoiceOver does not repeat it.
- **Learner does.** Which steps the learner does is the choice of the app that plays the
  explainer, from the steps the document allows (EXP-14). The menu labelled "Learner does",
  beside Part, stands in for that choice. "Every step", the default, has the learner do each
  step a learner can do. The entries "Fading, visit 1" and after are for an author whose
  player fades support backward: such an app counts the times a learner has done the
  explainer, and on visit 1 the learner does only the last of those steps, on visit 2 the
  last two, and so on, watching the rest. The dots of the steps the learner does are ringed
  in the player, and the menu's help names them. The menu offers as many visits as the
  problem shown has steps a learner can do, since a later visit is the same. Changing the
  choice starts the part again. The menu is available while Do it with me is chosen. The
  choice is the window's: it is kept from one document to the next, is not kept from one
  launch to the next, and is saved to no document. The code is
  `StudioModel.setLearnerSteps(_:)`, which gives the player its `learnerSteps`.
- **The learner's screen in a short window.** The learner's screen is arranged by the
  package's own rules, as the watched one is (EXP-17), and the studio adds none. Its column,
  where it is narrower than 340 points, needs 451 points of height, which the player has not
  got in a window of the least size. There Automatic and Caption Beside both show the caption
  below the drawing, and with Caption Beside chosen the status line says "Too short for Caption
  Beside; the caption is below." Nothing scrolls at the least size in either part.
- **Reduce Motion.** The tick labelled "Reduce Motion", beside Playback, shows each step as a
  player shows it to a learner whose device has Reduce Motion on (EXP-11): the step's finished
  picture at once, with the camera on the view the step ends on, while its lines are shown and
  said as before. It is off when the studio opens and is not kept; taking it off plays motion again
  from the next step played, without the document being opened again. When Reduce Motion is on in
  the Mac's Accessibility settings the player is still whatever the tick says, so the tick is shown
  on and cannot be taken off. The tick is `StudioModel.reduceMotion`, which the window passes to
  `ExplainerView` as `forceStill`. It changes the window only: an agent asks `show` for
  `reduceMotion` to get the timeline and the picture of a step as Reduce Motion shows it, whatever
  the tick is (the helper protocol, section 6.6). In a debug build the launch argument
  `-StudioReduceMotion YES` starts with it ticked.
- **Speak lines.** The tick labelled "Speak lines", beside Playback, makes the window say each
  line aloud while its step plays. It is off when the studio is first used, and is kept from one
  launch to the next in the app's settings, not in any document. With it on, the window plays
  with `SystemVoice` (`Studio/Sources/SystemVoice.swift`), which speaks a line's spoken form
  with the Mac's system voice (`AVSpeechSynthesizer`) for the language the document is played
  in, at the voice's own rate and the Mac's volume, and finishes the line when it has been heard
  to its end. A `wait: "voice"` action therefore starts when the line before it has been heard.
  An action that waits for a mark starts when the synthesizer is about to speak the word after
  it, which `SystemVoice` takes from the character range the synthesizer reports for each word.
  A line with no spoken form says nothing. Again, another step, another document, an edit, and
  closing the window each stop what is being said at once. Ticking or unticking plays the step
  shown again. A Mac with no voice for the document's language speaks in its own voice. The
  system voice is for hearing a draft while it is made. It is not the voice of anything sent to
  others: a video exported from the studio has no narration, whatever the tick says. What an
  agent reads through the helper does not change with the tick.
- **Export Video.** File > Export Video… (Shift-Command-E) writes an mp4 of the shown
  document's watched steps for one problem, to send to someone who has no player (EXP-21). It
  is available while the window shows a document that can be played, and opens a sheet with
  these choices:

  | Choice | Offers | Starts at |
  |---|---|---|
  | Problem | The document's samples, and the problem shown if it was typed | The problem shown |
  | Video shape | Widescreen 16:9 (1920 by 1080 pixels), Standard 4:3 (1440 by 1080), Custom | Widescreen 16:9 |
  | Drawing shape | The shapes the explainer is made for, when there are several | The one nearest the video's drawing space |
  | Appearance | Light or Dark, when the explainer is made for both | The window's Appearance |
  | Captions | In the picture, As subtitles the viewer turns on, Both, None | In the picture |
  | Pause between steps | None, Half a second, One second, Two seconds | None |

  **Custom** shows two fields, Width and Height, for whole or decimal numbers, such as 1 : 1
  for a square video or 9 : 16 for a phone held upright, with a small picture of the frame
  and the drawing's place in it, and the size in pixels: 1080 on the shorter side, the longer
  rounded to an even number. A shape wider than 3 to 1 or taller than 1 to 3 is refused in a
  sentence under the fields, and Export is unavailable until it is corrected. Changing the
  video's shape starts the drawing's shape again at the nearest. Under the choices, a line
  gives what will be made, such as "1920 × 1080 pixels · about 38 seconds", worked out from the
  steps' timelines, and a second line says that the video has no narration.

  The drawing is laid out at the chosen shape's preview ratio, as the Preview control shows
  it, inside the frame less a margin of 4.5 per cent of its shorter side, and the sheet colour
  of the appearance fills the rest. Captions in the picture are drawn under the drawing as the
  player shows them, in a band of two lines; without them the drawing has that room too.
  Subtitles are a track inside the mp4, in the language played, which the viewer turns on in
  a video player (in QuickTime Player, View > Subtitles); they do not carry the colour of a
  line's emphasis, and a player that ignores subtitle tracks does not show them. The video
  plays the intro, held for the time its line takes to say and at least 2 seconds, then every
  step as the window plays it with Speak lines off, each finished picture held for the pause
  chosen, and the last picture for 2 seconds. The wording and language are those the window
  plays, and the version is the learner's. The video is H.264 at 30 frames a second, with no
  narration and no audio track.

  **Export…** opens a save panel, offering the document's title and the problem's values as
  the name, in the folder last used or in Movies the first time. While the video is made the
  sheet shows how many seconds of it are done, with Cancel, which stops the export, leaves no
  file and returns to the choices. A file of the same name already in the folder is replaced
  only when the whole video has been made. When the video is saved, the sheet names the file
  and offers Show in Finder, Open, which opens it in the Mac's video player, and Done. If it
  cannot be saved, the sheet says why and offers Try Again, which makes it again in the same
  place, and Cancel, which returns to the choices. The video's shape, with the custom
  numbers, the captions and the pause are kept from one export to the next, and from one
  launch to the next, in the app's settings; the problem, the drawing's shape and the
  appearance start each time from the window and the video's shape. Nothing is written to the
  document, and the export has a player of its own, so the window's player stays where it
  was. The code is `VideoExport`, `VideoExportSettings` and `VideoExportPlan` in
  `Sources/ChalkScriptStudioCore/VideoExport.swift`, and the sheet is
  `Studio/Sources/ExportSheet.swift`. An agent has no tool for export.
- **What the studio authors.** A document holds the drawing and its words. The arrangement of
  the question, the line and the controls round the drawing belongs to the app that plays the
  document (EXP-17), and nothing the studio's view controls choose is saved in the document or
  has any bearing on an app that plays it. The options bar therefore keeps two kinds of control
  apart: the Preview, Appearance and Arrangement controls sit in one group, with Preview labelled
  "not saved",
  and the ticks for the shapes and the appearances the explainer is made for, which change the
  document, stand at the end of the row above the line "Saved to document — tells the player app which views it
  can use."
- **Presets.** The studio names three ranges of the drawing area's ratio of width to height:
  **Tall**, 0.6 to 0.9; **Square**, 0.9 to 1.35; **Wide**, 1.35 to 2.2. Each has a nominal ratio,
  0.75, 1.1 and 1.78, at which it is previewed and for which an agent arranges. Square is the
  common case, since an app that puts the caption beside or below the drawing leaves an area
  about as wide as it is high. The format has no presets: a document stores ranges in `areas`
  (the format reference, section 8.2), and the studio reads an entry whose range is exactly one
  preset, or several that follow one another, as those presets.
- **Preview.** The Preview control chooses the shape of area the drawing is shown in: Tall,
  Square or Wide, each at its nominal ratio, whether or not the document is made for it. A
  document is first shown in Square, so the bounds of the drawing are always seen. The
  window previews no other ratio; an agent sees any ratio with the helper's `show`. A preview lays the player out for the largest area of
  that ratio inside the pane, centred and framed with a thin line in the `line` role, and
  changes nothing in the document.
- **Appearance.** The control labelled "Appearance", beside Preview, draws the player in the
  light or the dark appearance: the sheet, the drawing, the line and the player's controls. It
  starts at the Mac's own appearance and follows the Mac until Light or Dark is chosen. The
  sidebar, the options bar and the findings keep the Mac's appearance. A colour that reads well
  on one sheet may not on the other, so both can be checked without changing the Mac's setting.
  A document that is not made for the appearance chosen is drawn as a player draws it, in the
  appearance it is made for, with the line and the controls, and the status line says why:
  "Previewing Light; the explainer is made for dark only, so it is drawn dark." To see such a
  document in the other appearance, tick it under "Made for", which is one step of Edit > Undo.
  The choice is the window's: it changes nothing in the document, is not one of Edit > Undo's
  steps, and is not kept from one launch to the next. In a narrow window the group takes two
  rows, and then three.
- **Arrangement.** The menu labelled "App arrangement" previews how an app that plays the
  explainer might arrange the screen round the drawing (EXP-17): **Automatic**, the default,
  puts the caption and controls below the drawing in a pane taller than wide and in a column
  beside it in a wider one; **Caption Below** and **Caption Beside** keep that arrangement
  whatever the pane's shape. The column needs a player at least 448 points wide, and Automatic
  and Caption Beside use that one figure, so Caption Beside gives a column wherever Automatic
  does. The window's least width, 660 points, gives the player 448 beside the sidebar at its
  usual width of 180. Beside a sidebar dragged wider the player can be narrower; Caption Beside
  then shows the caption below, and the status line says "Too narrow for Caption Beside; the
  caption is below." The rows of the options bar wrap, so nothing in the pane is cut off at the
  least width. The drawing area changes with it, so a document that lays itself out for its area is
  laid out again, and a preview is taken inside the new area. It is not a setting of the
  document, and it is kept when another document is chosen.
- **Made for.** Three ticks, Tall, Square and Wide, say which shapes the explainer is made
  for. A preset is ticked when the document's `areas` declares its nominal ratio; a document
  without `areas` has none ticked and is laid out for whatever area it is given. Ticking or
  unticking one writes one patch through the same path as an agent's edit, so it is checked,
  saved at once and one step of Edit > Undo. The patch writes `areas` and nothing else: each
  ticked preset's range names the layout the document's own rule (`suits`) chooses there,
  split where the rule changes layout, with neighbouring ranges in the same layout joined. No
  layout is made, removed or given another rule; a different arrangement of the scene for one
  shape is a layout the agent adds to the document. A declared range that lies wholly outside
  the presets' ratios is kept. Unticking the last preset removes `areas`.
- **Made for: Light and Dark.** Two more ticks, after the shapes and a little apart from them,
  say which appearances the explainer is made for (EXP-20). Each is ticked when the document is
  made for that appearance; a document without `appearances` is made for both, so both are
  ticked. Ticking or unticking one writes one patch through the same path as an agent's edit,
  so it is checked, saved at once and one step of Edit > Undo. The patch writes `appearances`,
  placed just before `areas` when it is new. Unticking leaves each colour's value for that
  appearance in place, unchecked and not drawn, so that ticking again restores it; the
  warnings about that appearance leave the findings. The last ticked appearance cannot be
  unticked, since a document is made for at least one.
- **A value the studio derives.** Ticking an appearance for which a colour of the document's own
  has no value writes one for each such colour in the same patch, and the status line says so:
  "Added light values for hour and minute; preview Light to see them." The value keeps the hue
  and chroma of the colour's value in the other appearance, at a CIELAB lightness of 52 for
  light or 72 for dark, and is then moved to the nearest colour that keeps 3:1 with the sheet
  and with its own soft form and is 20 apart from `text`, `pencil` and `line` for every kind of
  colour vision the reader checks. It is an aid at the moment of ticking: the value is written
  to the document, where it is checked and can be changed like any other. A colour that names a
  suggested colour has both values already. No player derives a value.
- **The status line.** On its left, the status line says what an agent last asked, or, while
  there is something to say of the document's appearances, that instead: the values a tick has
  just added, until the document changes or another is shown, or why the preview is not drawn
  in the appearance chosen. On its right, the status line names the layout the document is drawn in
  and the area shown: "Layout tall · pane 1.04", or "Layout tall · previewing Square at 1.10".
  When that area is not one the document is made for, the document is drawn as a player draws
  it, at the nearest declared shape, and the status line says so, such as "Layout tall · pane
  0.40 is not a shape the document is made for; drawn at 0.60". A document without `areas` is
  laid out for any area it is given, so for it the status line names the layout only.
- **A document that cannot be played.** In place of the player, the window lists the document's
  first errors under "Ask Claude to fix it; Claude sees the same errors.", since the agent's
  tools report the same findings.
- **A changed operation colour.** A document of the maths profile may draw an operation in a
  colour a person asked for in place of the standard one (EXP-6). While the shown document does,
  a notice stands above the findings for each such operation: "This explainer changes the colour
  for taking away.", then why the colour is normally fixed (operation colours are the same in
  every maths explainer, are chosen from research on colour vision, and are checked so that
  colour-blind viewers can tell them apart), and the request the document records. The notice
  informs and prevents nothing: the document plays in the colour it gives. Its button, "Use the
  Standard Colour", removes that operation's override through the same path as an agent's edit,
  so the change is checked, saved at once and one step of Edit > Undo. The findings list the
  same override as a warning, which the agent's tools also report.
- **Findings.** Below the player are the document's findings: the reader's, and what refuses any
  sample in any wording when the document is played. Each shows its line in the file and its JSON
  Pointer; clicking one on a step plays that step. The panel is a heading, which gives the
  count of errors and warnings, over a list. The list is as tall as its findings up to 100
  points, which is one finding of two lines and most of a second, and scrolls within that, so
  the panel takes the same height from the player for twelve findings as for two. Clicking
  the heading closes the list and opens it again; closed, the panel is as tall as it is for a
  document with no findings. Whether the list is open is the app's setting
  (`StudioFindingsExpanded`), kept from one launch to the next and the same for every document.
  The notices above the panel have a limit of their own, 120 points, and scroll within it. The
  player keeps the height in which its drawing, line and controls are all shown; in a window too
  short for both, the list gives way first.
- **The agent's edits.** An accepted patch is saved to the file at once, the window plays the step
  it was on again, and the edit is one step of Edit > Undo. A file changed by another program is
  read again within a moment. The status line under the window says what the agent last asked.
- **Connecting.** The toolbar's link button shows how to install the extension in Claude's desktop
  app and the command that adds the helper to Claude Code, with the path of the helper inside this
  copy of the app.

A saved document keeps its keys in their order. It is written with two-space indentation and an
object or array kept on one line where it fits in 100 columns, so a file laid out by hand changes
little after an edit.

## Testing

The window has two kinds of automated check, kept apart by what they take from the person at the
Mac.

**Checks that take nothing from the screen.** `AccessibilityTreeTests`, in
`Tests/ChalkScriptStudioCoreTests/`, hosts the learner's screen and the options bar in a window
that is never shown and reads their accessibility elements in the test's own process: roles,
labels, values, value descriptions, identifiers and the actions an element allows, which they also
call. They show no window, do not make the process active and use neither the pointer nor the
keyboard, so they run at any time, with another app in front, and are part of `swift test`:

```
swift test --filter AccessibilityTreeTests
```

They cover views that can be built without the app: those of `Sources/ChalkScript` and of
`Sources/ChalkScriptStudioCore`. They do not read the Studio's whole window, its menus or its
sheets, and they do not hear VoiceOver. Reading the running app through the accessibility API from
another process would need that process to be given Accessibility access in System Settings, which
a test run does not have.

**Checks that take the screen.** The XCUITest tests in `Studio/UITests/` launch a copy of the app,
built as `org.chalkscript.studio.uitest` on a project folder made for the run, bring it to the
front and use the pointer and the keyboard: they turn the clock's hand with the mouse, mark
subtraction's trade step, choose from the Learner does menu, choose What if? in the Part
control and drag the comparison tape's bar, read the window's tree and run XCTest's
accessibility audit. A person's typing during a run goes to the copy, so they need a free,
unlocked Mac.

```
Studio/UITests/run.sh                        every test
Studio/UITests/run.sh StudioUITests/testX    one test
Studio/UITests/run.sh VoiceOver              the VoiceOver walk, in a virtual machine only
Studio/UITests/run.sh --build-only           builds them, which takes nothing from the screen
```

The script refuses to start when the Mac's keyboard or pointer has been used in the last minute, or
the screen is locked, unless `STUDIO_UITEST_FORCE=1` is set, and it prints how long the tests held
the screen, a little over a minute for all of them. Neither `swift test` nor `Studio/build.sh`
runs them, and they have a scheme of their own, `ChalkScriptStudioUITests`, so that testing the
app's scheme does not start them. They are run on demand, before a change to the window or to the learner's
screen is merged.

**The tests in a virtual machine.** `scripts/ui-tests-in-vm.sh` runs the same tests in a macOS
guest, so that they take the guest's pointer, keyboard and screen and leave the Mac's own free to
use. The guest is run by [Tart](https://tart.run) (`brew install openai/tools/tart`) without a window, and
Apple's licence for macOS allows two macOS guests on each Mac for software development and
testing. It needs room for the guest: the Xcode image it clones is about 90 GB, and the guest's
disk is declared at 140 GB. The environment chooses where things
go, so that both can be kept on an external disk:

```
export TART_HOME=/Volumes/Disk/tart                 Tart's images and guests (default ~/.tart)
export UITEST_VM_WORK=/Volumes/Disk/chalkscript     the tree under test and each run's results
scripts/ui-tests-in-vm.sh setup                     once: clone the image, give it XcodeGen
scripts/ui-tests-in-vm.sh run                       test the commit at HEAD, in the guest
scripts/ui-tests-in-vm.sh run StudioUITests/testX   one test
```

`setup` sets the guest's processors, memory and display, installs XcodeGen in it, enables
Automation Mode in it, which XCTest needs to drive apps without a password, and gives it this
Mac's languages and region. `run` tests the committed tree, not uncommitted changes (`UITEST_VM_REF`
names another commit), copies it into the guest's own disk so that builds after the first are
incremental, starts the guest if it is stopped and stops it again afterwards (`UITEST_VM_KEEP_RUNNING`
leaves it running), and copies the run's log, result bundle, pictures and `measure.txt` to
`results/` in the work folder. `UITEST_VM`, `UITEST_VM_IMAGE` and the other variables are listed
at the top of the script. A run takes about the time given in the next paragraph plus the
guest's start and stop.

One command uses the guest at a time. A second `run`, `stop` or `setup` that finds it in use
says which command holds it, by which process and since when, and exits with 75, or waits first
for `UITEST_VM_WAIT` seconds. The lock is a link in the work folder naming the process, so a run
that was killed does not hold it. When `TART_HOME` or `UITEST_VM_WORK` is on a volume that is
not attached, the script says so in one line and exits with 69 before it touches anything.

In the guest, `run` with no test named also runs the VoiceOver walk, `Studio/UITests/voiceover.sh`,
and `scripts/ui-tests-in-vm.sh run VoiceOver` runs it alone. It turns VoiceOver on, so it refuses
to run anywhere but a virtual machine, and `run.sh` on the Mac itself leaves it out. It lets
VoiceOver be controlled by AppleScript (a user default and a file in
`/private/var/db/Accessibility`, written with the guest account's password-free `sudo`), answers
the system's question whether a script may control VoiceOver, and sets the clock's short hand
to the hour in do it with me twice: once with VoiceOver's cursor and its own keys, and once with
Tab and the arrow keys, and then sets it to an hour past the one asked and to one short of it,
with the window's voice not saying lines, and reads what VoiceOver says of the miss and of the
hint. Each time it sets the hand to the right hour it waits for VoiceOver to say the line that
follows. It presses keys as a person does, through a small helper,
`voiceover-hands.swift`, and reads what VoiceOver says at each stop from VoiceOver's AppleScript
dictionary, writing it to `voiceover.txt` beside `measure.txt`. It takes about four minutes.

The guest has this Mac's languages because the image lists some thirty preferred languages, among
them Thai and Vietnamese, which make each line of text taller (18.5 points for 16) and so move
what a test finds from a picture. The tests place their points from the frames of the elements,
and pass with either set: `UITEST_VM_LANGUAGES=image scripts/ui-tests-in-vm.sh run` gives the
guest the image's own languages for one run, after `scripts/ui-tests-in-vm.sh image-languages` has
read them, and the next run sets them back to the Mac's.

`Studio/UITests/run.sh` on the Mac itself is still used for what the guest cannot show: a
comparison with how the tests behave on the Mac's own display, and a check of the tests in the
Mac's own languages, scale or appearance. It needs the Mac free and unlocked, so it is not run
while the Mac is in use; otherwise the tests are run in the guest.

## Testing without Claude

With the app running, `Studio/Scripts/drive-helper.py HELPER` launches the helper and speaks MCP
to it as a client would: it lists the documents, reads and edits the equal-groups example, checks
it and shows a step, and, in the phase `create`, makes a new document, patches it and shows it.
Both edit the open project, so run it against a temporary folder: the app's launch arguments
`-StudioProjectFolder` and `-StudioSocketPath` open a folder and listen on a socket of your choice
without changing the app's saved settings. In a Debug build, the launch argument
`-StudioPreviewAppearance` with `light` or `dark` starts the preview in that appearance, for a
session that cannot click the control, and `-StudioPart doWithMe` and `-StudioFading 2` start
with that part and with fading at that visit; `-StudioPart whatIf` starts in What if?. In a Debug build, the distributed notification
`org.chalkscript.studio.arrangement` with `automatic`, `captionBelow` or `captionBeside` as its
object chooses the arrangement, and `org.chalkscript.studio.windowSize` with a width and a height
in points as its object, such as `660 748`, sets the window's size, or its least size if that is
larger. `org.chalkscript.studio.mouse` uses the mouse in the window, for a session that has
none: its object is `click 398 480`, a press and a release at a point, or
`drag 398 440 398 680`, a press at the first point, a drag to the second and a release there,
with each point in points from the window's top left corner, as a picture of the window shows
it. The events are put in the app's own queue, so they reach the controls and the drawing's
gesture as the mouse's do, and the pointer is not moved. A window that is not the key window
gives a first press to its controls and not to the drawing, as it does a press of the mouse,
so a mark on the drawing needs the app in front; the object `front` brings it there. The
names of these three notifications, and of the others in this section, begin with the bundle
identifier of the copy that answers them, which is `org.chalkscript.studio` unless the app is
built with another: a copy built under another identifier, for testing beside the one in use,
hears only what is posted under its own. In a Debug build, posting the distributed notification
`org.chalkscript.studio.windowPicture` with a file path as its object makes the app write a
picture of its window to that path, for a session that cannot capture the screen. For a session
that cannot send keys to another app, `org.chalkscript.studio.newExplainer` opens the New
Explainer sheet, and `org.chalkscript.studio.keys` presses the keys its object names, `return`,
`escape` or text to type, in the sheet if one is open. `org.chalkscript.studio.exportVideo` does
what File > Export Video does, and with a file's path as its object it also makes the video
there, with the choices the sheet opens with and without the save panel. The choices are user
defaults, `ExportVideoShape` (`widescreen`, `standard` or `custom`), `ExportVideoCustomWidth`,
`ExportVideoCustomHeight`, `ExportVideoCaptions` (`inPicture`, `subtitles`, `both` or `none`)
and `ExportVideoPause` in seconds, so launch arguments of those names set them for a session
that cannot click. None of the notifications but `mouse` with `front` brings the app to the
front, so the menu items and their shortcuts are tried by hand.

## Not built yet

Narration in a voice fit to send to others (the window speaks lines with the system voice, for
drafts only), in the window or in an exported video; a video of every sample at once; a way
to open try one other than from the end of do it with me or of What if?; do it with me on
another problem of the same kind, as an app plays it; a
timeline or inspector, editing in the window other than the ticks for the shapes an explainer is made for
and a document's title, a document's own palette, and
notarisation.

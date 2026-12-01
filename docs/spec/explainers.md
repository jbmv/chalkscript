# ChalkScript specification (EXP)

ChalkScript makes step-by-step visual explanations, called explainers. This document states the requirements that an explainer and the package meet, with the reason for each.

## Scope

- **Covered:** what an explainer shows, how it moves, how it speaks, how it is paced, how the learner takes part, how it is laid out, how its style and motion are stored as data, and how its revision is computed.
- **Not covered:** the application around an explainer. How a learner reaches an explainer, how practice is scored, who an explainer is shown to, and whether it has been reviewed or approved belong to the app that uses it, or to the repository that holds the content.
- **Generality:** the requirements are written for any subject. The explainers in the package today, in the `ChalkScriptExplainers` target, are for early elementary arithmetic; the `ChalkScript` target holds the engine they share. Notes headed *In the package* describe that case, and a requirement worked out only for that case says so.
- **Ids:** each requirement has a stable id, which the code and commit messages cite. The sections are grouped by topic, not by number. A requirement that is replaced or withdrawn stays as a tombstone.
- **Metadata:** `status` and `governs` are `key: value` lines under a heading. `governs` lists the files a requirement chiefly describes.

## Terms

- **Explainer:** a sequence of steps that shows a method or an idea on one problem.
- **Template:** an explainer written once and filled from a problem's values (EXP-2).
- **Document:** one file that holds an explainer in the explainer document format (EXP-19).
- **Wording:** what an explainer shows and says, as text. A document may hold several wordings, each in several languages (EXP-10, EXP-19).
- **Style:** a set of design values that every explainer shares and that can be replaced as a whole: colours, easing curves, default durations, and the camera's defaults, including how strongly the rest of the picture is dimmed (EXP-6, EXP-19). A *profile* is a style file that also says which colours have a fixed meaning and whether the motion rules about what a learner can follow are rules or advice (EXP-20). A style is not a template.
- **Step:** one change to the picture, with one spoken line.
- **Learner:** the person the explainer is for.
- **Revision:** a fingerprint of everything an explainer shows and says (EXP-1).
- **Part:** a stage of the learner's version: watch, do it with me, What if?, try one (EXP-8, EXP-14, EXP-15).
- **Shot:** a region of the drawing that the camera frames (EXP-18).

## EXP-2. An explainer is a template filled from a problem's values

status: draft
governs: Sources/ChalkScriptExplainers/Subtraction/SubtractionProblem.swift, Sources/ChalkScriptExplainers/PlaceValue/TensOnesProblem.swift

An explainer is written once as a template. Its drawing, motion, narration and numbers all come from a small model of the problem. The template declares the values it accepts, and its steps may depend on them.

**Why:** one template serves every problem of its kind. A value that is computed cannot disagree with the problem.

**Acceptance:**
- Every number drawn, shown or spoken is computed from the model. A template has no typed numbers.
- A value outside the declared range is refused, and no explainer is made for it.
- A template's tests play every step for values at the edges of its range.

*In the package:* the subtraction template takes two numbers and shows a trade only when one is needed.

## EXP-3. A template can make another problem of the same kind

status: draft

A template can produce a problem of the same kind and the same case as a given one, with different numbers and a different answer.

**Why:** a worked example followed by an attempt on an equivalent problem is a studied sequence (Renkl, Atkinson and colleagues 2000 to 2003).

**Acceptance:**
- A template can produce another problem of the same kind and case, with different numbers and a different answer.
- In the guided presentation, the problems watched, done together and tried alone differ from one another.

*In the package:* `isomorph(_:)` on a problem model, and `GuidedLesson`, which holds the problems of the parts. Which problem an app shows, and when it offers an explainer, are the app's.

## EXP-7. An explainer can use the representation its learners already work with

status: draft

Where learners already work with a representation, an explainer can animate that representation as they are asked to draw it, rather than substitute a different model. Where material shows one idea in more than one way, the template takes the representation as one of its values.

**Why:** the explainer then rehearses the work the learner will do.

**Acceptance:**
- A template whose subject has more than one common representation takes the representation as a value.
- Each representation a template offers follows a stated convention for its pieces, marks and layout.

*In the package:* base-ten drawings in the common worksheet convention (a tall rectangle for a ten, a small square for a one, a crossed line for taking away, a box for a traded ten), tape diagrams and bar graphs. Tens and ones are drawn either as rectangles and squares or as sticks and circles in a chart. Which representation a learner sees is chosen by the author or the app.

## EXP-5. Every motion shows what happens to which quantity

status: draft
governs: Sources/ChalkScriptExplainers/Subtraction/SubtractionExplainer.swift, Sources/ChalkScriptExplainers/Subtraction/SubtractionLayout.swift, Sources/ChalkScriptExplainers/PlaceValue/TensOnesExplainer.swift, Sources/ChalkScriptExplainers/PlaceValue/TensOnesLayout.swift

Each step changes one thing and shows what the change does to the quantities. Nothing is erased: what is traded or taken away stays as a faded ghost with its mark. A result is built in view, by moving and counting the pieces that make it. The part of the problem a step acts on is marked while the step runs.

**Why:** marking what matters, and little else, directs attention (the signalling principle; Mayer).

**Acceptance:**
- A piece that is traded divides into its parts, which travel to their new place. The original stays as a crossed-out ghost.
- A piece that is taken away is crossed out and fades to a ghost. It is not removed.
- A result is counted in view, and each counted piece stays marked as counted.
- A step marks at most two things, or three when it compares two amounts.
- A mark stays while its step is paused.

## EXP-6. In the maths profile, colour means an operation, the same in every explainer

status: draft
governs: Sources/ChalkScript/Drawing/Palette.swift, Sources/ChalkScript/Resources/style.json

In an explainer made for the maths profile (EXP-20), each operation has one colour and a second cue that does not depend on colour. A colour always says which operation is happening. The operation roles are fixed by the profile. Their values come from the style file (EXP-19). In another profile the roles keep their values, and a document that requires `components.arithmetic` may draw them, but the profile does not fix their meaning.

| Meaning | Light (fill) | Light (ink) | Dark | Second cue |
|---|---|---|---|---|
| subtract, take away | #D55E00 | #D55E00 | #F08A4B | the cross-out line; the minus sign |
| trade, regroup | #CC79A7 | #A04676 | #D28CA9 | the arrow and the box |
| what is left, the answer | #0072B2 | #0072B2 | #5AA7E0 | the count area; the equals sign |
| add, join | #4D6B43 | #4D6B43 | #95E3A5 | a joining motion; the plus sign |
| multiply, groups of | #6B4301 | #6B4301 | #FED252 | rings around equal groups |
| divide, share | #3937A2 | #3937A2 | #6A72D8 | dealing into equal groups |

Subtract, the answer and the fill for trade are Okabe-Ito colours. Add, multiply and divide leave that set. A thin stroke must keep 3:1 contrast with the sheet, and within that range the set's remaining colours could not be told apart from the others under a simulated deficiency.

A document of the maths profile may change the colour of one operation, for that document alone, when a person asks for it. The person is first told why the colour is fixed: it is the same in every explainer, the set was chosen with reference to research on colour vision, and it is checked so that people with a colour-vision deficiency can tell the colours apart. The document records the change with the person's request, every check of the document reports it as a warning, and the studio's window shows a notice with a control that restores the standard colour. The notice does not prevent the change.

**Why:** a colour with one meaning is learned once. Red-green colour vision deficiency is common, so the palette is checked with a simulation and every colour has a second cue. Colour follows the problem's structure and not its words, because key-word rules fail ("5 more than" can require addition).

**Acceptance:**
- An operation's colour comes from the problem's structure, never from its wording.
- Every coloured mark has its second cue. An explainer reads correctly in greyscale.
- Pieces are drawn in pencil and are not coloured by place value.
- Thin strokes and text use the ink value, which keeps at least 3:1 contrast with the paper.
- Any two colours shown together stay at least 20 apart (CIE76 in CIELAB, D65), with normal vision and under simulated protanopia, deuteranopia and tritanopia (Machado, Oliveira and Fernandes 2009), in each appearance the explainer is made for (EXP-20), which is light and dark unless its document declares otherwise. A test checks this for the colours each explainer draws.
- Every colour drawn is one of these roles, resolved from the style, or a colour of the document's own (EXP-20). A style with other values changes every colour of a role, with no change to an explainer's code, and is held to the same checks.
- In a document made for the maths profile, a colour of its own within 20 of an operation colour with normal vision is reported as a warning, since a learner may read it as that operation.
- A document made for the maths profile may change an operation's colour under `style.overrides`, with a value for each appearance it is made for and the person's request in `asked`. It reads with a warning that names the operation, and the colour is drawn in each appearance and held to the checks of a document's own colour (EXP-20). An override without `asked` is an error. A document of the open profile, which fixes no colour, may change an operation's colour in the same way with no `asked`, no warning and no notice, and the colour is drawn wherever the operation's colour is drawn (the components' crosses, tallies and boxes included).
- An agent that authors documents for the maths profile explains why the colour is fixed and asks before it writes an override; in the open profile it writes one when a person asks, with no explanation. The studio shows a notice while a maths document has one, with a control that removes it as one step of undo, and none for an open document.
- An app that plays a document may draw an overridden operation in the document's colour or in the standard colour.

*In the package:* `ExplainerStyle` reads `Resources/style.json`; `ExplainerPalette.light` and `.dark` are the bundled values. `ExplainerDocument.overrides` gives a document's changed operations, a document's scenes carry their colours (`Scene.operationColours`), and `ExplainerStage` draws them with `ExplainerPalette.overriding`.

## EXP-20. A document declares a style profile, and its colours can be seen by everyone

status: draft
governs: Sources/ChalkScript/Resources/profiles/*.json, Sources/ChalkScript/Drawing/ColourVision.swift, Sources/ChalkScript/Style/ExplainerStyle.swift

A document declares the style profile it is made for: `maths` or `open`, or a later profile added as a style file. A document that declares none is made for `open`. A profile says which colours have a fixed meaning and offers suggested colours. The maths profile fixes the operation colours (EXP-6) and offers none. The open profile fixes none, lets a document change an operation's colour with no explanation (EXP-6), and suggests `orange`, `green` and `purple`. In a profile that fixes no colour, a document may give colours of its own, each by light and dark values or by naming a suggested colour, and states for each what tells its marks apart without colour.

A profile also says whether the motion rules of EXP-11 and EXP-18 that concern what a learner can follow are rules or advice. In the maths profile they are rules, and a document that breaks one is refused. In the open profile they are advice: the reader reports each breach as a warning that gives its reason and says that the maths profile refuses it, and the document plays. A document that declares no profile is read as the open profile. The rules a player needs in order to draw a document (where the camera is, what a value is, where a step ends) are errors in every profile, and so are Reduce Motion's stills and cuts, which apply whatever the profile.

A document may declare the appearances it is made for, light, dark or both, and is made for both when it declares none. A colour of its own gives a value for each appearance the document is made for, and a value for another is optional and not checked. The document is drawn only in the appearances it is made for, with the screen round the drawing (EXP-17), and no colour is derived for another appearance. This binds players, which draw the colours as written; the studio writes a derived value into the document when a creator ticks an appearance.

**Why:** a fixed colour for each operation helps a learner of arithmetic and is a constraint in other subjects. What every document needs is that its colours can be seen and told apart, which is the same for all profiles.

**Acceptance:**
- An unknown profile is an error that names it, so that a player does not draw a document under another profile.
- Every coloured mark has a second cue that does not depend on colour. An explainer reads correctly in greyscale. A colour of a document's own has a `cue` that says what the cue is; a missing one is reported as a warning.
- Thin strokes and text keep at least 3:1 contrast with the sheet, and text on a tint of a colour keeps 3:1 on that tint, in each appearance the document is made for. A colour drawn only as a fill is held instead to being at least 20 apart from the sheet, as two colours drawn together are.
- Any two colours drawn together, one of them a colour of the document's own, stay at least 20 apart (CIE76 in CIELAB, D65), with normal vision and under simulated protanopia, deuteranopia and tritanopia (Machado, Oliveira and Fernandes 2009), in each appearance the document is made for.
- Two colours that are equal in every appearance the document is made for are reported as one colour under two names. A step that names a colour of the document's own and also draws an arithmetic operation's colour that the document does not change is reported, since the colour may stand for the operation.
- The reader reports each failure as a warning that explains it in plain words and, for contrast, names the nearest colour that passes. The studio advises and does not refuse, and a warning does not stop a document playing.
- The suggested colours of a profile keep the contrast of the first criterion with each sheet and are 20 apart from each other and from the neutral roles, in the same conditions; tests check them.
- A document colour is drawn as given, in each appearance the document is made for, wherever a role is taken.
- In a profile whose motion is advice, a breach of a motion rule about what a learner can follow is reported as a warning with the code `motion` that names it, gives its reason and says that the maths profile refuses it, and the document plays; in a profile whose motion is rules it is an error with the same code. A rule a player needs in order to draw is an `eval` error in both. A `frame` that has other actions running during it gives one warning at the `frame`, naming each of them.
- A document without `appearances` is made for both. A colour without a value for an appearance the document is made for is an error; a value for another appearance is not checked and gives no finding. An unknown name, an empty list and a repeated name in `appearances` are errors, and the schema refuses them.
- A player asked for an appearance the document is not made for draws it in one it is made for, whatever the device's setting, and tells its host which appearance it used. `chalkscript-render` does the same and prints a line saying so.

*In the package:* `ExplainerStyle.profiles` reads the profile files in `Resources/profiles/`; `ColourVision` is the simulation, and `ColourChecks` the contrast measure and the search for the nearest colour that passes; the reader reports the warnings with the code `colour`, and the motion findings with the code `motion` (`StyleProfile.motion`, read from a profile's file, is `rules` where the file does not say). `Appearance.use` finds the appearance a player draws in, and `ExplainerDocument.appearances` is what the document declares. A player that accepts only some profiles, or replaces one with its own, is not built.

## EXP-13. One visual language across explainers

status: draft
governs: Sources/ChalkScript/Drawing/Components.swift, Sources/ChalkScript/Drawing/Scene.swift, Sources/ChalkScript/Drawing/Stage.swift, Sources/ChalkScript/Drawing/Timing.swift

Explainers share their drawing components. How a drawn representation looks (in the package, pencil on paper) is set by the components and the style, not by each explainer. Colour follows EXP-6.

**Why:** explainers are designed one at a time, and shared components keep them consistent.

**Acceptance:**
- An explainer uses the shared components and does not define its own versions of them.

*In the package:* pencil pieces, stick, circle, ghost, cross-out, arrow, box, count area, number tag, the written number and its ring, and block. Type faces are given by the app (`ExplainerFonts`).

## EXP-11. Motion is slow enough to follow and has a still alternative

status: draft

One change happens at a time. A piece moves only where the motion carries meaning, which is where a quantity changes form or place. Everything else appears or fades in place. With Reduce Motion on, each step shows its finished picture with the change marked. In the maths profile these are rules; in a profile that takes them as advice, such as open, the reader reports a breach of one it can check as a warning with its reason (EXP-20).

**Why:** animation rarely improves on equivalent still pictures unless it shows a change the stills cannot (Tversky, Morrison and Bétrancourt 2002).

**Acceptance:**
- With Reduce Motion on, each still picture shows the same ghosts, marks and counts as the end of the motion.
- No step runs two unrelated motions at once. The reader does not check this, since whether two motions are related is not something it can compute; it is held by review.
- A mark or a label never travels, except that one may move with the quantity it marks while that quantity changes, as a ring follows the Moon round its orbit as the phase changes. The reader does not check this; it is held by review.
- A camera move (EXP-18) and a step's own motion never run at once, except that the camera may follow a quantity that grows or shrinks during a step, while nothing else in the step moves. In the maths profile a breach is an error; where the profile takes it as advice it is a warning (EXP-20).

## EXP-18. A camera frames what each step acts on

status: draft
governs: Sources/ChalkScript/Drawing/Camera.swift, Sources/ChalkScript/Drawing/Planes.swift, Sources/ChalkScriptExplainers/Subtraction/SubtractionMotion.swift

An explainer may show its drawing through a camera. Each step names a shot, and the view eases to it, or the step cuts to it instead. A step may also move the camera to other shots at times within it, with nothing else moving while it does, and its still is framed on the last of them. A shot may follow a number that changes during a step, and is then framed at each moment on what that number's change draws. A shot with no region, and a step with no shot to hold, frame the drawing's extent grown by the camera margin, so that nothing lies on the picture's edge, and a document is warned where an instance that the camera does not dim lies at an edge or is cut by a sliver. What is out of shot is dimmed, not cropped. A document's shot may turn the view with `up`, the direction in the drawing shown at the top of the picture, in degrees clockwise from twelve; text stays level, and the shot is framed and dimmed as the turned picture shows it. A document that requires `drawing.planes` may place flat drawings on named planes in space, and a shot may tilt, with `tilt`, the angle the camera is raised from looking straight down, and be on a plane. The camera then sees the planes with perspective through one lens; text stays level, strokes are painted on their plane, and planes are drawn back to front. A tilted shot may say where its camera stands, and a shot may fill its picture behind the planes with a colour. The statement of the problem stays fixed outside the camera. Only the explainer moves the camera.

**Why:** on a small screen, the pieces of a whole drawing are too small to mark. Narration given with the picture it describes is better understood than narration before or after it (Mayer and Anderson 1991; Ginns 2006), so the camera moves while the line that introduces a shot is said.

**Acceptance:**
- A step's shot and the camera's move to it come from the motion file (EXP-19). A step that names no shot keeps the current one.
- The centre of the view moves in a straight line, its size changes geometrically, and its angle turns the shorter way round, clockwise when the two shots face opposite ways.
- A shot in a step in which a number changes is framed on its region over every checked value of the change, so that what grows stays in the picture.
- A shot that follows a number is framed, at every moment of the change, on its region with the number at its value then; the camera holds when the number holds, and the step's still is framed at the number's end value. The camera follows only a region that grows or shrinks, steadily and by at least a quarter, in a change of at least the camera's move, and nothing else in the step runs while it does; a region is steady if it never turns back by more than 2 percent of the largest size it has reached. In the maths profile a breach is an error; where the profile takes the motion rules as advice it is a warning (EXP-11, EXP-20). The finding for a region that keeps its size, as the Moon's does when it goes round the Earth, names the limit that failed and the values at which it fails, and names the two forms that work: framing the whole path, and drawing the view from the traveller.
- A step that cuts to its shot has no lead: the camera is on the shot from the step's first frame, and the step's actions start at 0.
- A camera move within a step runs over its own span, after the lead. In the maths profile no other action of the step moves during it and no wait for the voice falls inside it; where the profile takes the motion rules as advice, each is a warning (EXP-11). Two moves that start together or overlap, and a move that starts before a following shot's change ends, are errors in every profile. The step's still, and the start of the next step, are framed on the last shot it moved to.
- A shot with no region is framed round the drawing's extent grown by the shot's margin, and so is a step that has neither a shot nor an `opening` to hold, with the style's camera margin, so that no instance lies on the picture's edge.
- A document is warned (`camera`) of an instance the camera does not dim that lies within 1 percent of the picture's shorter side of an edge of the picture, or is cut by it by 2 to 50 percent of its size along that axis, at a step's still, at a checked value of a change and at a moment at which the camera has landed and no action of the step is moving the instance; a shot seen in space is not judged. A tool that reports a picture gives the instances at its edges and how far the camera slid the view off the middle of the shot's region.
- A shot of the whole drawing dims nothing. An element whose bounds contain the shot's region is not dimmed. The problem is never dimmed.
- Touches are read through the camera, in the drawing's units, on the flat drawing: a step whose shot is tilted or on a plane has no `act`.
- Where the learner marks a piece, the piece and its margin are a target at least 44 points across at the moment of asking.
- The reader warns (`touch`) of a target of a tap or a stroke whose size with its `pad`, as the camera draws it where the learner marks, is under 44 points at the narrowest shape the document is made for, and of tap targets that overlap.
- No mark is read until the camera has landed. A touch on the drawing holds any camera move until it lifts.
- With Reduce Motion on, the camera cuts to each shot.
- A plane is placed by the ground point its drawing's origin stands at, its height, the direction it faces, its tilt from lying flat to upright, and its scale. An element without `plane` lies on the ground, which is the drawing as it is without the capability. A document without the capability is drawn exactly as it was.
- A shot's `tilt` is from 0, looking down, to 90, looking level along `up`, and the camera does not roll. A shot frames the parts of one plane, which it names in `plane`, and may show others. The region of a tilted shot, as the picture shows it, fits the picture.
- Where a shot differs from the one before in tilt or plane, the camera's eye moves in a straight line; otherwise the move is as above.
- A tilted shot's `from` names the ground point its camera stands above. The eye is at the height from which its line of sight, at the shot's tilt and facing `up`, passes as far ahead as the middle of what the shot frames and at that middle's height, and the zoom fits the region from there. A shot with `from` that looks straight down, or whose framed middle is not ahead of it, is refused with the direction that faces it. A shot without `from` stands where the lens puts it.
- A shot's `backdrop` is a colour role that fills the whole drawing area behind every plane while the camera holds the shot, bands beside or above and below the picture included, in the appearance shown, and fades over the whole area with the camera's move into and out of the shot. While a backdrop is drawn, the planes are drawn into those bands as well, so a plane that runs past the picture's edge is not cut along it; the band kept at the top of the layout for fixed elements keeps its edge. A colour drawn only as a backdrop is not held to the sheet. A document without one draws as before.
- Text and tags are drawn level, facing the picture, at the size the picture shows their plane at their anchor. A stroke is painted on its plane, so it narrows as the plane recedes.
- One plane is drawn before another when every corner of the other's drawn extent is on the eye's side of it. Two planes whose drawings cross, a group whose members are on different planes, a shot whose parts are on several planes or not on its plane, and a step with `act` or a shot with `follow` that is tilted or on a plane are refused, with a message that says what to change.
- What is out of shot is dimmed as the picture shows it, on every plane.

*In the package:* `Camera` and `CameraPlan`; a `Scene` carries its camera, and `ExplainerStage` draws through it and, for a document with planes, its `PlaneSpace`, with which `PlaneStage` draws in space. Subtraction has five shots in `subtraction-motion.json`, which is a resource of the `ChalkScriptExplainers` target. Its smallest target on an iPad mini is about 45 points, which a test checks.

## EXP-10. Every step has one spoken line, shown as it is spoken

status: draft
governs: Sources/ChalkScript/NumberWords.swift, Sources/ChalkScriptExplainers/Subtraction/SubtractionWording.swift, Sources/ChalkScriptExplainers/PlaceValue/TensOnesWording.swift

Each step has one line, which is spoken and shown as text. A template is given its lines from outside the Swift source, and the package fills in the numbers and their spoken forms.

**Why:** a learner who is still learning to read can follow a spoken line. Speech and picture are understood better together (Mayer and Anderson 1991; Ginns 2006).

**Acceptance:**
- Spoken numbers are generated for every value a template accepts.
- With narration muted, the shown line and the pacing still carry the explainer.
- A step that counts aloud says its line first and then moves, so that each number goes with the piece it counts. Other steps move while the line is said.
- A step's line is ready before the step starts. The control that starts a part waits until the part's first line can be said at once.
- Every line of a part is heard to its end.
- One voice reads every line of an explainer.
- An action may wait for a marked point in a line, so that it starts as the voice reaches the words and not at a time chosen by eye. The point is marked in the line's own wording, so that each wording and each translation places it. A voice that does not report where it is in a line releases the wait at the line's end, and a wording or translation that lacks the mark is reported, and its action waits for the whole line.

*In the package:* `ExplainerVoice` is the protocol an app's voice meets, and reports each mark of a line as it is reached; `SilentVoice` is the muted case; `EstimatedVoice` says nothing and takes the time a line would take to say, estimated by `ReadingTime.seconds`, and reaches a mark after the estimate of the words before it, so that a wait for the voice or for a mark holds (the studio plays with it); `NumberWords` gives the spoken form of a number.

## EXP-8. The learner sets the pace, step by step

status: draft
governs: Sources/ChalkScript/Player/Player.swift, Sources/ChalkScript/Player/ExplainerView.swift

In the watched part, each step plays its motion and speaks its line. It then stops on its finished picture and waits. Next plays the following step. Again replays the current step, or goes back one step when pressed while a step plays. Dots show progress.

The learner's version runs in parts: watch (this requirement), do it with me (EXP-14), an optional What if? (EXP-15), and try one.

**Why:** nothing runs ahead of the learner.

**Acceptance:**
- In the watched part, no step starts until the learner asks for it.
- Next is hidden while a step plays.
- The controls are large enough for touch and are labelled for VoiceOver.
- The dots, the drawing, the line and the controls fit on one screen without scrolling (EXP-17).

## EXP-14. The learner makes the key marks, with help on request

status: draft

After watching, the learner carries out the method on a second problem of the same kind. Each step's line says what to do, and the learner makes that step's marks on the drawing. Show me plays the step instead. The part runs on without a Next control. Which steps the learner does is the app's choice from those the document allows, and without a choice the learner does every step that can be done. Backward fading is one policy an app may choose: the app counts the times the learner has done the explainer, at first the learner makes only the last step's marks, and on each return makes one step more.

**Why:** manipulatives help when the activity is guided (Carbonneau, Marley and Selig 2013). The ground for backward fading is that worked examples that fade backward improve near transfer (Renkl, Atkinson and colleagues 2000 to 2003). It is a policy and not a rule of the player because it supposes an app whose learners return to the same explainer and that counts those returns, which holds for some apps and not for others.

**Acceptance:**
- A step the learner does waits for the learner's marks, or for Show me.
- The instruction is heard before the learner can act. Marks made while it is being said are ignored, except that a document may free a drag from this rule step by step: with `early` the learner may take hold of the handle and move it while the instruction is said, nothing is judged and no line is said until the instruction ends, and then the value the handle rests at is judged once, as a release there would be. A right value set early is therefore acknowledged only when the instruction ends. Taking hold of the handle while a miss's line or a hint is said silences that line. With a screen reader on, `early` changes nothing, so that the handle's announcements do not talk over the instruction. A miss's line and a hint are announced to a screen reader as they appear, unless the voice says them. So are the lines said once a step is done right: the lines a right mark, a right drag or a graced stroke (its `slip` line) plays, a step's `then` and `done` lines among them, and the lines of the steps that follow it, up to the next step the learner does. A screen reader is told each of them once, and only when one is on and the voice does not say it.
- A mark is read against the drawing: a stroke across a piece crosses it out, and a touch counts it. No handwriting is recognised.
- A wrong mark is met with a kind line and a count together. There is no mark or sound of failure. After a second miss, Show me is offered in the line.
- A mark that is not an answer is not a miss: a stroke that takes more pieces than the step still needs, and, where a tap is asked for, a stroke or a tap on nothing. The document's line for it is shown and not said, it does not count toward Show me, and without a line the mark is ignored and the instruction is not repeated.
- A stroke that slips a little way into one piece more than it needs is read as the right number, and the line the document gives for it says the number taken. A stroke that goes right through one piece too many, or through two or more, is not.
- The learner does the steps the app chooses from those the document allows. An app that makes no choice has the learner do every step that can be done.
- With Reduce Motion on, Show me shows the finished picture.
- An agent that writes a step the learner does can make a tap, a stroke or a drag in it, on a chosen problem and with a chosen policy for the steps the learner does, and is told what the step made of it: the target taken, the kind of miss, or that the mark was a hint or ignored and why, with the nearest target and what the mark lacked, the line said, what plays, the tally and whether the step is done. It can also make the marks while the instruction is said, and is told, for a drag on a step with `early`, that the drag was held unjudged and what was judged when the line ended with the line said, and for a step without it, that the mark was ignored because the line was being said.

*In the package:* `GuidedPlayer` and `GuidedView` run the parts for any explainer that conforms to `GuidedExplainer`, and the app passes its choice as a `LearnerSteps`: `.every`, the default, or `.fading(visit:)` for backward fading at a visit the app has counted. `GuidedDocument` conforms an explainer document to it: do it with me plays the steps that have `act` from the learner's strokes, taps and drags, as section 15 of the format's reference states, on the problem of the same kind that its `kind` picks (EXP-3). `GuidedStep.early` carries the key to the player, which frees the handle of such a step while the instruction is said, once the camera of the step's approach has landed (EXP-18), and which asks the app, through `screenReaderOn`, whether a screen reader is on. `GuidedTrial` opens one such step and reads marks made without a view, for the studio's `mark` tool, while the instruction is said or after it, and the reader reports what can be known of a tap or a stroke act before any mark (section 15.11 of the format's reference).

## EXP-15. What if?: the learner changes the picture toward a few goals

status: draft

An explainer about a relationship between quantities may add a What if? part. The learner changes one quantity in the picture, and everything that depends on it follows at once. The part sets two or three goals in turn.

**Why:** linking a picture and its numbers so that they change together supports learning (Moyer-Packenham and Westenskow 2013, 2016). Varying one aspect while the rest holds still makes that aspect noticeable (Marton and Booth 1997). Guided discovery helps and unguided discovery does not (Alfieri et al. 2011), which is the reason for goals.

**Acceptance:**
- Every number shown follows the quantity the learner changes, within the template's range.
- A goal is checked when the learner lets go, not while dragging. A release that meets no goal says nothing and counts as nothing. There is no failure message.
- A goal that asks for an exact quantity may take a release within a stated distance of it to the quantity.
- A goal has a line that asks for it and a line that says it is met.
- Taking hold of the handle does not move it: the point the learner takes stays where the finger holds it as the finger moves.
- Show me moves the picture to the goal, and the goal then counts as met.
- Once a goal is met, the picture holds still while the line about it is said.
- The line that says a goal is met (a goal's `done`, and for the last goal the part's `done` after it) is announced to a screen reader as it appears, unless the voice says it, as a miss's line is in do it with me (EXP-14).

*In the package:* the comparison explainers, in which the learner drags the end of a bar, and a document's `whatIf` (section 15.6 of the format's reference). The package reads and checks a document's `whatIf` and plays it in the guided player; the Studio's Part control does not yet offer it. A release made while a goal's line is said is judged when the line ends, so that no line is cut short (EXP-14), and the handle is offered to a screen reader. The handle is read from the drawing as a drag in do it with me is (section 15.9): a goal's `say` asks for it and its `done` says it is met, `near` takes a release near it to it, `was` is the value the goal opened with, and a player that does not offer `input.drag` leaves the part out. The reader opens the part for each sample and meets each goal by Show me, and reports a goal that Show me does not meet, a handle that a drag cannot move and a number that cannot be shown between two places of rest (section 15.12). `WhatIfTrial` opens a goal of the part and reads drags, adjustments, checks and Show me made without a view, for the studio's `mark` tool, and the studio's `show` tool gives the picture and the text it shows with the bound value held at a value, so that an author's tool can check each goal and each number without a person dragging.

## EXP-16. A step may offer an optional Why?

status: draft

A step of the watched part may offer a short explanation of why it is done. It plays over the drawing with its own pictures and lines, and returns to the step exactly as it was. It is not a step, and the dots do not change.

**Why:** guidance that helps a novice slows a learner who already understands (Kalyuga et al. 2003). Prompts to explain improve transfer from worked examples (Atkinson, Renkl and Merrill 2003). Help on demand is used when it is near and specific (Aleven et al. 2003).

**Acceptance:**
- Why? is offered only on steps that declare one, and only while the step is paused.
- Closing it restores the step's picture and line.
- A Why? meets the same requirements as a step.

## EXP-9. A second audience gets the same steps with its own wording and controls

status: draft

An explainer may have a version for a person helping the learner. It uses the same steps with wording for that reader, and may name the method by its formal term. This reader can skip: Next finishes a playing step at once, and the dots jump to any step. A count is shown and not spoken, and runs faster.

**Why:** a helper needs the method and its vocabulary, and does not need the pacing.

**Acceptance:**
- In this version the dots are controls. In the learner's version they are not.
- Next is available while a step plays and finishes it on its final picture.
- This version has no do it with me and no What if?.

*In the package:* the `parent` case of `ExplainerVersion`. Subtraction and tens and ones have this version; the other explainers do not yet. Its count runs at 0.4 of the learner's durations.

## EXP-17. The screen adapts to its space and to the writing hand

status: draft
governs: Sources/ChalkScript/Player/ScreenLayout.swift, Sources/ChalkScript/Player/GuidedView.swift

The arrangement of the question, line and controls round the drawing is the app's choice, not the document's. There are three. With the caption below, the question is at the top, the drawing in the middle, and the line and controls at the bottom. With the caption beside, one column holds the question, line and controls, on the side that the writing hand covers; a space too narrow for that column, under 448 points wide, takes the caption below. Automatic, the default, is chosen by the space given, not by the device: the caption below in a tall space and beside in a wide one that is wide enough for the column. The same width decides for both, so the caption beside is beside wherever Automatic puts it there. The learner's screen (EXP-14), which shows the parts' names, a hint and a tally besides, is held to the same rules and to one more: its column, where it is narrower than 340 points, needs 451 points of height, and a shorter space takes the caption below, in Automatic and in the caption beside alike. The drawing takes the remaining space, and its size is given to the explainer.

**Why:** the drawing is where the learner works, so it gets the space. A resting palm must not press a control. How the screen sits among an app's own controls is for the app to decide, and a document cannot know it.

**Acceptance:**
- Automatic is chosen from the space given. Each arrangement fits without scrolling unless the space is too short for the drawing, and then scrolls.
- The drawing area the screen gives for a space and an arrangement can be known before the screen is laid out, for the watched steps and for the learner's screen.
- The learner's screen fits without scrolling wherever the watched steps' screen does. With the caption below its drawing is 20 points shorter than theirs, and 38 more where the question is shown apart from the drawing.
- Nothing is cut short to make a screen fit. Where the parts' names have no room beside the dots, the name of the part playing stands alone. Progress dots share the room their row has. Again is drawn as its arrow alone before a control's label is set smaller.
- A drawing not laid out for its area is scaled to fit and centred. It is never cropped or stretched.
- A document may declare the shapes of area it is made for; in another area it is laid out for the nearest declared shape, and drawn within that shape, scaled and centred.
- Handedness is right or left, and right by default.
- While a touch is on the drawing, and for one second after, the column's controls ignore presses.
- The screen round the drawing, its caption, the progress dots and the controls, is drawn in the appearance the drawing is drawn in (EXP-20), which for a document made for one appearance is that one whatever the device's setting.

*In the package:* `ExplainerView` draws the whole screen in the appearance it finds from the colour scheme asked and the explainer's `appearances`, and tells its host through `onAppearance`. `ScreenLayout`, `ScreenArrangement` (`automatic`, `captionBelow`, `captionBeside`), `ScreenContent` (`watched`, `guided`), `ExplainerScreen.drawingArea` and `captionIsBeside`, `WritingHand` and `PalmGuard`. Subtraction is laid out again for a tall area; the other explainers are scaled to fit.

## EXP-12. Explainers are drawn at run time from the template's model

status: draft

An explainer is a vector drawing, rendered and animated on the device from the template's model. It is not a recording. It plays with the network off.

**Why:** the values change with each problem (EXP-2), which a fixed recording cannot follow.

**Acceptance:**
- An explainer plays with no network.
- One template renders every version, on iOS and macOS.

An explainer can be recorded to a video file in the studio (EXP-21). The recording is of one problem.

## EXP-21. The studio exports an explainer's watched steps to a video

status: draft
governs: Sources/ChalkScriptStudioCore/VideoExport.swift

The studio writes an mp4 of a document's watched steps for one problem, played straight through: the intro, then each step as the player plays it, with a chosen pause between steps and none by default, then the last picture held. The drawing is laid out at a shape the document is made for (EXP-17) and drawn in an appearance it is made for (EXP-20), inside a frame of a video shape, 16:9, 4:3 or one entered, with a margin and the sheet colour round it. The lines are shown in the picture, as subtitles the viewer turns on, both or neither. The video has no narration.

**Why:** a person can then send an explainer to someone who has no player, such as a teacher. A video is a recording of one problem (EXP-12), so it is made for the problem chosen when it is exported.

**Acceptance:**
- Each step lasts in the video what it lasts in the studio's window with the stand-in voice, within a frame.
- The drawing is never cropped and never touches the frame's edge.
- Each line shown is shown from the moment the player shows it, in the picture and in the subtitles.
- A video's shorter side is 1080 pixels, and a shape wider than 3 to 1 or taller than 1 to 3 is refused with a sentence that says so.
- A pause lengthens the video by its length for each change of step, and nothing follows the last step but its hold.
- The export uses no network, and no voice that is not fit to send to others.
- A cancelled export leaves no file.

*In the package:* `VideoExport` in `ChalkScriptStudioCore` writes H.264 at 30 frames a second, with no audio track. It plays the document with a player of its own and the stand-in voice, holds the intro for its line's estimated time and at least 2 seconds, and holds the last picture for 2 seconds. `VideoExportSettings` holds the choices and `VideoExportPlan` what they give: the frame, the drawing's shape, which starts at the one nearest the frame's among those the document is made for, the appearance, which starts at the one the studio's window shows, and the length. The subtitles are a track of 3GPP timed text inside the mp4, in the language the document is played in, off until the viewer turns it on; it does not carry the colour of a line's emphasis. Narration, a video of every sample at once, and a subtitle file beside the video are not built. An agent has no tool for export.

## EXP-19. An explainer is a document in one documented format

status: draft
governs: docs/format/explainer-1.0.md, docs/format/explainer-1.0.schema.json, Sources/ChalkScript/Style/ExplainerStyle.swift, Sources/ChalkScript/Style/ExplainerMotion.swift, Sources/ChalkScript/Style/FormatReading.swift, Sources/ChalkScriptExplainers/Resources/subtraction-motion.json

An explainer is a document in one documented format, the explainer document format. A document is one JSON file, ending `.explainer`, that holds everything needed to play the explainer: the problem's values and what is computed from them, what is drawn, the colours it names for itself, the profile and the appearances it is made for, the steps and their timing and easing, the camera's shots, the narration in each of its wordings and languages, what the viewer may do on a step, and overrides of the standard style. Its reference is [docs/format/explainer-1.0.md](../format/explainer-1.0.md), with a JSON Schema and four example documents beside it. Version 1.0 of the format is a draft.

**Why:** a person or a tool can then write or change an explainer without changing code, and another app can play it from the reference alone. A wrong value is reported and does not fail silently.

A document is read strictly. An unknown key is listed with its path and ignored. A missing required key, a value of the wrong type, an unknown verb or kind, and a reference to nothing are errors, listed with their paths, and a document with an error is not played. A player refuses a document that requires a capability it does not implement, and names the capability.

A refusal of what the player does not draw names every place it finds, not the first. What the document alone shows, such as a role the player has no ink for, is a finding of the reader and is listed with the others; what only a problem's values show is listed together for that problem, and the studio's check lists it for each sample.

The package reads a document, resolves it for a problem's values, applies a patch to it, plays its watched steps, and plays do it with me and try one in the child version's player; it reads a document's `whatIf` and plays it in the child version's player, and does not yet play `why`. It also reads two kinds of JSON file that predate documents: the style file, which is also the format's standard style, and a motion file for one explainer. In these two files every value is optional. A missing value takes its default, an unknown key is ignored, and an unreadable value takes its default. Each such case is listed with its path, and none stops the file from being read.

The style file (`style.json`):

| Key | Holds |
|---|---|
| `format`, `version` | `"explainer-style"`, `1`. |
| `palette.light`, `palette.dark` | The roles of EXP-6 as `#RRGGBB`: `paper`, `sheet`, `text`, `muted`, `line`, `pencil`, `onResult`, and for each operation (`subtract`, `trade`, `result`, `add`, `multiply`, `divide`) its `fill`, `ink` and `soft`; and in a profile, `suggested` colours (EXP-20). |
| `profile` | In a profile's file only (EXP-20): its `id` and `title`, the roles it `fixed`, whether a change of an operation's colour in one document is explained to the person who asks and recorded with the request (`overrides`: `explained`) or made with neither (`free`), and whether the motion rules about what a learner can follow are rules (`motion`: `rules`, which a file that does not say takes) or advice (`advice`). |
| `easings` | Named curves, each a cubic bezier `[x1, y1, x2, y2]`. `linear` always exists. |
| `motion.durations` | Default seconds for each kind of motion: `appear`, `draw`, `fade`, `travel`, `lag`, `hold`. |
| `motion.easings` | The default curve, by name, for `appear`, `draw`, `fade` and `travel`. |
| `motion.camera` | Camera defaults (EXP-18): `at`, `duration`, `easing`, `margin`, `dim`. |

A motion file (`<explainer>-motion.json`):

| Key | Holds |
|---|---|
| `format`, `version`, `explainer` | `"explainer-motion"`, `1`, and the explainer's name. |
| `shots.<name>` | A shot: `frame` (the named parts of the drawing it shows), `region` (`[x, y, width, height]` in the drawing's units) and `margin`. |
| `opening` | The shot before the first step. |
| `steps.<step>` | `shot`; `doShot`, the shot the learner acts in where it differs; `camera` (`at`, `duration`, `easing`); `durations`; `easings`. |

A document holds what a motion file holds, so motion files are not part of the format.

**Acceptance:**
- The JSON Schema accepts the example documents and refuses a document with an unknown verb, a missing required key, a value of the wrong type or an `appearances` other than a list of `light` and `dark` (`docs/format/check-schema.py`).
- A style with other values changes every colour drawn, with no change to code.
- A value left out of a motion file falls back to the style, and a value left out of a style to the bundled style.
- A missing, unknown or unreadable value is listed with its path.
- The bundled files name nothing unknown and nothing unreadable.

*In the package:* `ExplainerStyle`, `ExplainerMotion`, `FormatReader` and `FormatIssue` read the style and motion files. `ExplainerMotion.bundled` reads a motion file from the bundle of the target that holds the explainer. `ChalkScript` bundles `style.json`, and `ChalkScriptExplainers` bundles `subtraction-motion.json`, the only motion file; the other explainers hold their timings in code. `ExplainerDocument` reads and resolves a document and applies a patch to it, `DocumentExplainer` plays its watched steps in the existing players, `GuidedDocument` plays its child version in `GuidedPlayer`, and `chalkscript-render` writes a document's still pictures to PNG files.

## EXP-1. An explainer has a revision, which changes when what it shows changes

status: draft
governs: Sources/ChalkScript/Revision/ExplainerFingerprint.swift, Sources/ChalkScriptExplainers/Revision/ExplainerRevisions.swift

An explainer has a revision: a fingerprint computed from what it shows and says over sample values of its problem. A change to what it shows or says changes the revision. The package records no approval. A project that reviews explainers, such as a content repository or an app, ties its decision to a revision and decides who reviews and what a review checks.

**Why:** a decision tied to a revision cannot outlive a change to what was decided on, and nobody has to remember to change a number.

**Acceptance:**
- The revision is computed, never typed.
- A change to an explainer's steps, timing, lines or camera changes its revision.
- The sample values include the edges of the template's range and every shape of step list.

*In the package:* `ExplainerFingerprint` computes it. Subtraction and the two tens-and-ones explainers have a revision function; the other five do not yet. The revision covers the paced steps' lines and timings and, for subtraction, its motion file; it does not yet cover the pictures, the style or the guided parts.

## EXP-4. Withdrawn: asking for help from an explainer

status: withdrawn

This requirement described how an app passes a learner's problem to another person. It concerns the app and not the package. The id is kept so that it is not reused.

## Explainers in the package

- Two-digit subtraction, with and without trading.
- Tens and ones: reading a number into tens and ones, and writing the number that tens and ones make.
- Two-digit addition.
- Comparing two amounts on a tape diagram, and on a bar graph.
- Making a ten to add within 20.
- Choosing the three cards closest to a target.

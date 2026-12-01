# Authoring guide

How an agent writes and edits explainer documents through ChalkScript Studio's tools. An
explainer shows a method one step at a time, with a drawing, motion and one line per step, for a
problem whose values it is given. The full definition is the format reference,
`docs/format/explainer-1.0.md`; this guide is the part an agent needs. Read `editing` before the
first edit, and other topics when a change needs them. A document that does not exist yet is made
with `create`; read `new` before building one.

## editing: the tools, and how to make a change

The person watches the studio window. It shows one document, plays it for one problem, and
redraws as soon as an edit is saved, so an image is rarely needed.

- `list`: each document's name, hash, counts of errors and warnings, and title.
- `read {doc, pointer}`: the value at a JSON Pointer, such as `/steps/trade` or
  `/wording/en-US/everyday/make`. The first line is the document's hash. Read the part you will
  change, not the whole document.
- `edit {doc, base, ops}`: a JSON Patch (RFC 6902: `add`, `remove`, `replace`, `move`, `copy`,
  `test`) made against `base`, the hash you read. Every operation applies or none does. A patch
  is refused when the base is stale (read again), when a path is `""`, `/format` or `/version`,
  when an operation fails, or when the reader finds an error in the result (`json`, `format`,
  `version`, `capability`, `schema`, `ref`, `expr`, `wording`, `range` or `areas`); the refusal
  lists why, one finding per line. Warnings do not refuse a patch. An accepted edit returns the
  new hash: use it as the next base without reading again.

  A result that reads can still fail when the studio plays a sample: an `eval` error, a `motion`
  error (in `maths`), or an error in drawing what the document describes (a `capability` or
  `ref` it does not draw). The studio does not refuse such a patch, so that a document that does
  not play can be repaired in steps, and the edit is applied. The reply counts the errors, says
  that the document does not play and gives the first finding that stops it. Tell the person
  that the document does not play and why; the change is made, but it is not done until `check`
  lists no error.
- `check {doc, pointer?}`: the findings, one per line. Counts include problems found by playing
  each sample, so an edit can be accepted and still report an error for some sample.
- `create {title, name?, from?}`: makes a new document in the project and shows it in the window
  (topic `new`). The result gives the document, so it need not be read.
- `show {doc, step?, problem?, ratio?, appearance?, at?, image?, bounds?, reduceMotion?}`: plays a step in the window and
  returns the step's timeline (below). `problem` is an object of parameter values, such as
  `{"a": 54, "b": 26}`; without it the window's current problem is played. Ask for `image` only
  when the person cannot see the window. `ratio`, the drawing area's width over its height, is the shape the
  picture is laid out for, with a longer side of 480 points; without it, the window's shape.
  `appearance` is `light` or `dark`; without it, the appearance the window is previewing. A
  document that is not made for the appearance asked for is drawn in the one it is made for, and
  the result says so.
  `at` is a moment of the step in the timeline's seconds, or an array of up to nine; with `image`, the picture is of that
  moment and not of the step's end, or one picture of all of them. `bounds` is `true`, or names of parts, elements and
  instances, for the boxes they are drawn in.
  `reduceMotion: true` returns the timeline, and with `image` the picture, as a learner with
  Reduce Motion on gets the step (below); the window is not changed by it. `part: "whatIf"` with `value`, in place of
  `step`, returns What if?'s picture and the text of each text drawn with its bound value held at `value` (topic `whatIf`).
- `mark {doc, step, marks, problem?, fading?, early?, header?}`: makes taps, strokes and drags in a step that has an `act`, as a
  viewer would, and says what the step did with each (topics `acts` and `drag`). It plays nothing in the window. A call
  on the same document hash, step, problem and visit as the last `mark` call prints one line for the opening lines that
  it printed then; `header: true` prints them in full. `part: "whatIf"` and `goal`, in place of `step`, make drags, adjustments,
  checks and Show me on a goal of What if? (topic `whatIf`).
- `guide {topic?}`: this guide.

The timeline is the text that comes after `show`'s first line, for the step and problem shown. Its
header gives the step's place among the problem's steps, the problem, and the step's length as
the studio plays it, with the length on the step's own clock when that differs. A row gives a
span in seconds from the step's start, then what happens: each line said, with its spoken form;
each time the clock holds for the voice; each action, with its verb, its targets as runs such as
`nums[0-11]`, and the text a `tag`, `set` or `appear` shows; a `set` of a number (topic `steps`) has
the row `0.3-3.3 sweep set p 3 to 4, easeInOut; follows: viewLit, ring`, which gives the number's
range and curve and the elements that follow it. A step whose camera moves before it has a row
`0-0.9 camera moves to close` for the lead, which says why every action starts at 0.9, and a shot that
follows a number has a row after the `set`'s, `0.9-5.9 camera follows g in close: view 125 by 78 to 490
by 306 at the end, zooming out 3.9 times` (topic `camera`). An `each` has a row, then one
indented row for each iteration, and consecutive iterations that do nothing are one row that says
so. The times use the studio's stand-in voice, so the end of a line is an estimate. Read it
instead of asking for an `image` when the question is when something happens, how long a step
lasts, or whether anything is left at its end.

When the question is how something looks part-way through a step, such as where a number is
while it grows, take a moment from the timeline and ask for one picture at it: `show` with
`image` and `at`. A moment while the clock is held for the voice shows the picture as it stands
before the wait, and a moment past the step's length is refused with the length. One picture at a
chosen moment answers more than several taken blind. When the document changes a number during the
step, the result also gives `values`, each such number as the picture draws it: to check that a
sweep is half done at its middle, ask for the moment half way along the row's span and read the
number there (`{"p": 3.5}`) beside the picture, in place of judging it from the picture alone. The result
also gives `camera`: the `shot` the step plays in, `follows` when the camera follows a number, the `view`
as `[x, y, width, height]`, the region of the drawing in the picture, the `scale` of the drawing in it, and
`fills`, the share of the area the layout's picture covers. To answer whether the whole plant is in the
picture half way through its growth, ask for that moment and compare the `view` with the plant's bounds at
the `values` it gives, in place of judging it from the picture alone.

To check something through a change, as that a plant stays in the picture while it grows, ask for several moments in
one call: `at` an array of up to nine, such as `[0, 1, 2, 3, 4]`, spread across the span of the change in the timeline.
The result has `moments`, an entry for each in the order given, `{at, values, camera, edges}` as one moment alone
gives them, and with `image` one picture of all of them, in a grid with each moment written under it, which costs
about what one moment's does and shows each at a third of the width at nine: look at it for where things are, and ask for one
moment when small text matters. `edges` says whether anything lies at the picture's edge at each (topic `camera`). `bounds`
(`true`, or a list such as `["plant", "leaf[3]"]` of parts, elements and instances) gives each drawn instance's box in the
drawing's units, `{"id": "leaf[3]", "box": [x, y, width, height]}`, whole units, with or without `image`, for where a thing
is or whether two overlap, in place of judging them from the picture; it costs about forty characters for each instance, so
name what is asked about.

When the question is what a learner with Reduce Motion on gets, ask `show` with `reduceMotion: true`.
That learner sees each step's finished picture from its start, with the camera already on the view the
step ends on, and only the lines take time. The timeline then has a header that begins
`with Reduce Motion`, the lines one after another, a row `0 shown finished: soil, seed` for the actions
whose end is shown, a row `0 grow set g at 1, the end of its change; follows: stem, leaf` for each number
the step changes, and `0 camera is on close, framed at g 1: view 490 by 306, with no move` for the view.
With `image` the picture, its `values` and its `camera` are that finished picture's at any `at`. Check
there that the step still makes sense without its motion: that nothing the line speaks of has been and
gone, and that the last view holds what the line is about. The person can see the same in the window by
ticking Reduce Motion beside Playback; `show` does not tick it.

An `at`, a `dur`, `hold` or `duration` in a document is on the step's own clock, which stops
while the clock is held for the voice. The timeline's times are the played ones, so a second read
from it is not an `at`: where the two differ, the header gives the own length, and an action that
should follow a line takes `wait: "voice"`, or a mark in the line to follow a point in it, instead of a number of seconds.

Practice:

1. `list`, then `read` the steps or entries the request is about.
2. Make the smallest patch that does what was asked. Several operations may go in one patch.
3. `show` the step you changed, so the person sees it, and say in a sentence what you did.
4. When the person asks for an explainer that is not in the project, make it with `create`; do
   not rebuild another document into it, which destroys that document.
5. Keep ids stable. Renaming an element, step or entry is allowed, but every reference to the
   old name must be changed in the same patch.
6. In a `maths` document the colour of an operation (`subtract`, `trade`, `result`, `add`,
   `multiply`, `divide`) is fixed. When the person asks to change one, read topic `colour` first:
   say why it is fixed and ask before the edit. In an `open` document, change it under
   `style.overrides` as asked, with no explanation.

Editing outside the studio is picked up too: the person may change a file in an editor, and the
hash changes. A stale base means someone else edited; read again before retrying.

## new: making an explainer from nothing

`create {title}` writes a small document that already checks with no findings, so every patch
after it starts from a document that plays. It holds `params` of `{}` with one sample `{}`, one
`text` element `note`, one step `start` with its line, the wording `placeholder` (shown) and
`start` (said) in `en-US`, and one layout, `stage`, of 880 by 800, declared in `areas` for the
Square range, 0.9 to 1.35. It declares both appearances (topic `colour`). The studio names the file and the document's `id` from the title
("Reading the clock" is `reading-the-clock`, and `-2` is added when that is taken), shows it in
the window and returns it. With `from` the document is a copy of that one, with its own `id`
and `title`; use it when the person wants to start from an example. `name` sets the name when
the person has asked for one; a name that is taken or is not lower case letters, digits and
hyphens is refused, and nothing is made.

The person has three commands on a document in the sidebar of the studio's window, and you have
no tool for any of them. Rename takes a new title and changes the file's name and the `id` to
the name made from it, so "Telling the time" becomes `telling-the-time`. Duplicate makes a copy
titled with "copy" added, under its own name and `id`. Move to Trash removes the document from
the project. When the person asks you for another title, replace `/title` by a patch, which
leaves the name and the `id` as they were, and tell the person that Rename in the sidebar
changes the name as well. After a rename or a removal the old name answers "No document named";
`list` gives the names there are now. For a copy, use `create` with `from`.

Work in this order, one patch for each point or a few:

1. The problem. Agree with the person, in a sentence, what varies. Give `params`, `let`,
   `samples` (one for each case a step depends on) and, if a capability is used, `requires`.
2. The layout. Keep the Square stage of 880 by 800 and plan the drawing inside it. Do not add a
   layout or change `areas` yet.
3. Elements, steps and wording together. Replace `elements`, `sequence`, `steps` and the
   `en-US` wording in one patch, so that the starter's `note`, `start`, `placeholder` and
   `start` line go and nothing refers to them. Afterwards add or change one step at a time, each
   with its line.
4. Wording. Write every line in the `everyday` wording; add another wording only when asked.
5. Check. `check` once the steps are complete.
6. Show. `show` each step for the person; if you need to see it, ask for `image` with `ratio`
   1.1, and look at the narrowest and widest shape the person cares about before suggesting
   that they tick Tall or Wide.

A patch is refused when the reader finds an error in its result (topic `editing`), so a document
cannot pass through a broken state of that kind. Put together in one patch a step and the entries it names, an element and the `let` value
it uses, and a parameter and every expression that uses it. An accepted patch can still leave an
error for one sample, with a reply that says the document does not play; `check` lists it.

A first patch against the starter, for dots numbered one up to a number the problem gives:

```json
[
  {"op": "replace", "path": "/params", "value": {"howMany": {"type": "int", "min": 2, "max": 8}}},
  {"op": "replace", "path": "/samples", "value": [{"howMany": 3}, {"howMany": 8}]},
  {"op": "replace", "path": "/elements", "value": {
    "dots": {"kind": "shape", "repeat": "howMany", "ellipse": ["440 - 50 * howMany + 100 * i", 340, 60, 60],
             "fill": "pencil", "start": {"opacity": 0}},
    "nums": {"kind": "text", "repeat": "howMany", "let": {"k": "i + 1"}, "style": "label", "anchor": "middle",
             "at": ["470 - 50 * howMany + 100 * i", 450], "text": "numEntry", "start": {"opacity": 0}},
    "total": {"kind": "text", "style": "total", "anchor": "middle", "at": [440, 600],
              "text": "totalText", "ink": "result", "start": {"opacity": 0}}
  }},
  {"op": "replace", "path": "/sequence", "value": ["dots", "count", "total"]},
  {"op": "replace", "path": "/steps", "value": {
    "dots": {"say": "dots", "actions": {"put": {"do": "appear", "target": "dots", "each": 0.2, "rise": 20}}},
    "count": {"say": "count", "actions": {"num": {"do": "appear", "target": "nums", "each": 0.2}}},
    "total": {"say": "total", "actions": {"show": {"do": "appear", "target": "total"}}}
  }},
  {"op": "replace", "path": "/wording", "value": {"en-US": {
    "shared": {"numEntry": {"text": "{k}", "visual": true},
               "totalText": {"text": "{howMany} in all", "visual": true}},
    "everyday": {"dots": "Put down {howMany} dots, one at a time.", "count": "Count them, one for each dot.",
                 "total": "There are {howMany} dots."}
  }}}
]
```

There is no tool to rename or remove a document. To retitle one, patch `/title`; its file's name
and `id` stay as they are, so that the name you are using does not change under you.

## document: the top-level keys and names

A document is one JSON object in a `.explainer` file. Eleven keys are required, marked below;
the others are optional, and a document without them is complete.

| Key | Holds |
|---|---|
| `format`, `version` | Required. `"chalkscript-explainer"`, `"1.0"`. Never edited. |
| `requires` | Capabilities used: `components.arithmetic` for tens, ones and counters, and `drawing.turn` to turn a line, arrow, shape or group (topic `elements`), and `drawing.follow` for a `set` with `value`, which changes a number during a step (topic `steps`). |
| `profile` | `open` when absent, or `maths`. Colours of the document's own go under `colours` (topic `colour`). The profile also decides whether a motion a learner may not follow, such as a camera move while a drawing turns, refuses the document (`maths`) or only warns (`open`); write `maths` for arithmetic. |
| `id`, `title` | Required. Identity. `id` is the document's name as the studio made it, the same as its file's name; leave it alone in a patch. The `title` is the document's name for people choosing it and is not drawn; to put a heading in the picture, add a `text` element. |
| `about` | Information that changes nothing seen or heard. |
| `sourceLocale` | Required. The locale written in, such as `en-US`. |
| `params`, `samples` | Required. The problem (topic `problem`). |
| `let`, `vars`, `kind` | Optional parts of the problem. |
| `appearances` | `["light"]`, `["dark"]` or both; both when absent (topic `colour`). |
| `areas` | The shapes of drawing area the document is made for (topic `camera`). |
| `layouts`, `parts`, `shots`, `opening` | The drawing and camera (topics `elements`, `camera`). |
| `elements` | Required. What is drawn (topic `elements`). |
| `intro` | The lines before the first step. |
| `sequence`, `steps` | Required. The step names in order, and the steps (topic `steps`). |
| `try` | A later part; not played (below). |
| `whatIf` | The part after do it with me, in which the learner drags a handle and sets goals (topic `whatIf`). |
| `colours` | Colours the document names for itself (topic `colour`). |
| `style` | Overrides of the standard style: `easings`, `motion`; and `overrides`, an operation's colour changed at a person's request (topic `colour`). |
| `plays` | The wording suggested for `paced` and `skippable` playback. |
| `wording` | Required. Every line, by locale and wording (topic `wording`). |
| `extensions` | Keys named `vendor.feature`; keep any you do not understand. |

Names of elements, steps, actions, parts, shots, layouts, parameters, `let` and `vars` match
`^[a-z][A-Za-z0-9]{0,47}$`; entry names may have dots, as `do.trade`. Parameters, `let`, `vars`
and elements share one namespace. Reserved: `and`, `or`, `not`, `true`, `false`, function names,
and `i`, `index`, `n`, `x0`, `y0`, `left`, `taken`, `was`, `areaW`, `areaH`. Steps and elements are maps; order comes from
`sequence` and from `z`. Colour values are written only under `colours` (topic `colour`); elsewhere name a role (topic `elements`).

The studio plays the watched part of a document, the steps of `sequence`, and, for a document
with an `act`, do it with me and try one, which the person chooses with the Part control and plays
with the mouse. A step's `why` is kept but not played. Write `try` and `why` only when the person asks, and a
`whatIf` when the topic `whatIf` says the explainer suits one; `mark` and `show` play What if? without the window.

## problem: parameters, computed values and samples

- `params`: each name to `{type, ...}`. `int` and `number` need `min` and `max` (numbers, or
  expressions of other parameters, as `"max": "a"`); `bool`; `choice` with `values`.
- `let`: names to expressions of parameters and other `let` names, such as `"d": "a - b"`. No
  cycles; no elements or locals. A `let` may also name a `vars` value that a `set` changes (topic `steps`), and then follows it; list `drawing.follow` in `requires`. A `let` that follows is refused where a `vars` value is: `repeat`, `when`, a group's `members`, an outline's `around`, a part, a shot, a layout, a `vars` start value and `kind` (topic `elements`).
- `vars`: starting values that a viewer's action may change. In the watched part a `vars` value is fixed unless a `set` with `value` changes it during a step (topic `steps`); one that is changed starts as a number. A value computed from one goes in the document's `let` when more than one element names it, and in an element's `let` when one does (topic `elements`).
- `samples`: a non-empty array of problems, each giving every parameter. The studio plays the
  first by default and checks every sample after an edit, so add a sample for each case a change
  affects (a trade and no trade; a zero digit).
- `kind`: how other problems of the same kind are chosen (`search`, `same`, `differ`, `near`).

Every number drawn, shown or said is computed from these values. Never type a numeral into a line.

## expressions: values, operators, functions and selections

Wherever a number, truth value, selection or time is expected, a string is an expression. A
literal string inside one is in single quotes: `"bT > 0 ? str(bT) : ''"`.

- Operators, loosest first: `c ? x : y`, `or`, `and`, `not`, a comparison (`==` `!=` `<` `<=`
  `>` `>=`, not chained), `+ -`, `* /`, unary `-`, then `s[k]` and `s.m`. `and`, `or` and `?:`
  evaluate only what they need.
- Functions: `div(a, b)` (floor), `mod(a, b)` (sign of `b`), `min`, `max`, `abs`, `floor`,
  `round` (half away from zero), `str(a)`; selections `first(n, s)`, `last(n, s)`,
  `slice(s, start, n)`, `whole(s)`; times `start(action)`, `end(action)`; `split(s)` as an
  `appear`'s `place`; `sin(a)` and `cos(a)` with *a* in degrees, exact at 0, ±0.5 and ±1, so that
  `sin(30)` is 0.5 and `cos(90)` is 0; `sqrt(a)` (an error below 0); and the inverse functions,
  also in degrees: `asin(a)` and `acos(a)` (an error outside -1 to 1) and `atan2(x, y)`, the
  angle clockwise from twelve of the direction with *x* to the right and *y* **upward**, so
  `atan2(1, 1)` is 45 and `atan2(0, -1)` is 180 (an error for 0, 0). `sqrt`, `atan2`, `asin` and
  `acos` are reserved as names, as `abs` is.
- To point from `[x1, y1]` at `[x2, y2]` on a drawing whose *y* is down, the angle is
  `atan2(x2 - x1, y1 - y2)` and the distance `sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))`;
  write each in a `let`, with the two places themselves named there (topic `steps`, for places that
  move), and the end of an arrow is `[x1 + d * sin(a), y1 - d * cos(a)]`.
- A point at angle *a* clockwise from twelve o'clock and distance *r* from `[cx, cy]` is
  `[cx + r * sin(a), cy - r * cos(a)]` (*y* is down). Mark *i* of sixty round a clock is at
  `a = 6 * i`, and numeral *i* + 1 of twelve at `a = 30 * i + 30`. Write no approximation of a sine.
- At most 256 nodes and 24 levels. Division by zero, an index outside a family, or a selection
  function asked for more than there is, is an error for that problem.
- A `let` of the document cannot name an element's value: `s.m`, the value `m` of the `let` of an
  element `s`, is refused there (`'s' is an element, which a let must not name`). Write the
  computation in the `let` of the element that needs it (topic `elements`), or write it again
  in the document's `let` from the parameters and `vars` values it is made of.
- Selections: `ten` is every instance of `ten`; `ten[k]` one instance; `equation.ans` a run of
  a text element; `ten[k].cross` a piece's cross-out; `orbDark[k].mx` is not a selection but the
  value of the name `mx` in the `let` of that one instance (topic `elements`); `s + t` joins without repeats; `whole(s)`
  drops what is crossed out or ghosted. A step's selections are evaluated as it begins, so
  `last(bT, whole(ten))` names the tens still standing.

## elements: what is drawn, and where

The drawing's units start at the top left, *y* down. The layout `stage` is `[1000, 540]` unless
`layouts.stage.size` says otherwise. The core kinds are `text`, `line`, `arrow`, `outline`, `shape` and
`group`. There are three capabilities: `components.arithmetic`, whose pieces are the last row of
the table, `drawing.turn` (below) and `drawing.follow` (topic `steps`); draw anything else from the core kinds. Every element has `kind`, and may have `repeat` (count of
instances; `i` is the index in other keys), `let` (below), `when`, `z`, `fixed` (outside the
camera, never dimmed, and drawn above every other element whatever its `z`), `start` (`opacity`, and `progress` for a stroked kind) and, with `drawing.follow`, `opacity` (below).

| Kind | Keys |
|---|---|
| `text` | `at` (baseline point), `text` (an entry), `runs`, `style` (`equation` 44, `total` 54, `label` 18, `note` 22, `body` 26), `ink`, `size`, `anchor` (`start`, `middle` or `end`: which point of the baseline `at` is), `vanchor` (`baseline`, or `middle` to put the vertical middle of the text at `at`, as for a number centred on a point). |
| `line` | `from`, `to`; `style` `rule` or `divider`; `ink`; `width`. |
| `arrow` | `from`, `to` (points, or a selection of one instance); `y` to run over the top; `ink` (required); `width`. |
| `outline` | `rect` `[x, y, w, h]` or `around` (a selection); `pad`; `style` `box`, `ring`, `hint` or `target`; `ink` for `box` and `ring`; `width`. |
| `shape` | `rect` (with `corner`), `ellipse` (the rectangle `[x, y, w, h]` it fills) or `points` (with `closed`); `fill` and/or `ink`; `width`. |
| `group` | `members` (a selection of whole instances of other elements; required), `pivot`, `turn`; `start` has `opacity` only. Below. |
| `ten`, `one`, `stick`, `circle` | Pieces of `components.arithmetic`: `rect`, and `look` `pencil`, `traded` or `counted`. Each has a cross-out, `.cross`. |

An outline's `around` fits text as drawn, so a single digit gets a tall, narrow box, and `pad` is one number for every side. To make boxes round one- and two-digit numbers alike, give each outline a `rect` of one size, centred on the numeral.

`width` is the stroke's width in drawing units, a number above 0 or an expression, and is scaled with the drawing; without it a stroke keeps the renderer's, 2.4 for most. A clock's hour hand is a `line` or `arrow` of `"width": 14` and its minute hand one of `"width": 5`, not a filled shape. An arrow's head grows with a width above 2.4.

A shape's `points` may hold arcs among its points: `{"arc": [cx, cy, r], "from": a, "to": b}` (or `[cx, cy, rx, ry]`) draws the curve of the angles `a` to `b`, in degrees clockwise from twelve, in the direction the numbers go. An arc is joined to the entry before it by a straight line, a negative radius mirrors it and the sweep is at most 360. A circle drawn from elsewhere than three o'clock, where an `ellipse`'s stroke starts, is an arc. The orbit of a moon, drawn anticlockwise from nine o'clock, with no list of points:

```json
"orbit": {"kind": "shape", "ink": "line", "points": [{"arc": [440, 270, 170], "from": 270, "to": -90}]}
```

Roles. Without a capability: `paper`, `sheet`, `text`, `muted`, `line`, `pencil`, `onResult` and
`result`. With `components.arithmetic` in `requires`, in any form (a bare `add` too): `subtract`,
`trade`, `add`, `multiply`, `divide`. An operation role is bare (`add`) or has `.fill`, `.ink` or
`.soft`; the others have no suffix. Each operation keeps its role in every explainer; do not use
`subtract` for adding. A key takes these forms, and anything else is an error:

| Key | Accepts |
|---|---|
| `ink` of `text`, `line` and `shape`; `fill` of `shape` | `text`, `muted`, `line`, `pencil`, `sheet`, or an operation role or a colour of the document's own, bare or with a suffix (bare is the ink, or the fill for `fill`) |
| `ink` of `arrow`, of `outline` (`box` and `ring`; the others take none), of `tint` and of `tag` | an operation role or a colour of the document's own, bare: `add`, not `add.ink` |
| `ink` of a run | `result`, `text` or a colour of the document's own, in an `equation` text only |

No key draws `paper` or `onResult`, and a document with `style.palette` is refused with a `schema` error. A `total` text
is centred in `result`, and an `equation` text centred in `text`; leave `ink` and `anchor` out of
both. `label`, `note` and `body` take any `ink` of the first row.

An element's `let` names values computed for each instance, with `i` in scope. The names may be
used in the element's other keys, except `repeat` and `when`, and as placeholders in its entry;
they must not be a parameter, `let`, `vars` value, element or reserved name, and a name of
another element's `let` is unknown. Twelve numerals round a clock, and sixty marks with every
fifth longer, need no approximation and no `each`:

```json
"nums": {"kind": "text", "repeat": 12, "let": {"k": "i + 1"}, "text": "numEntry",
         "at": ["440 + 318 * sin(30 * i + 30)", "388 - 318 * cos(30 * i + 30)"]},
"ticks": {"kind": "line", "repeat": 60, "let": {"r": "mod(i, 5) == 0 ? 254 : 268"},
          "from": ["440 + r * sin(6 * i)", "380 - r * cos(6 * i)"],
          "to": ["440 + 280 * sin(6 * i)", "380 - 280 * cos(6 * i)"]}
```

with the entry `"numEntry": {"text": "{k}", "visual": true}`; `{i}` is also shown, from 0.

A line, arrow, shape or group may have a `pivot`, a point `[x, y]` that it grows and pulses about (and turns about), so a bar that grows up from its base has a `pivot` at the base. A `pivot` needs no capability. To make a hand come out from a hub and turn to an angle, draw
the hand pointing at twelve with no trigonometry, give it a `pivot` at the hub, list `drawing.turn` in `requires` (the key `turn` and the verb need it), and turn it in a
step. The angle is in degrees clockwise from twelve, and the hand turns the way the numbers go: from
0, `to: 150` is clockwise, and `to: -30` is anticlockwise. `grow: 0` on `appear` brings it out of the
`pivot`. A `line`, `arrow`, `shape` or `group` turns; text and pieces do not, and a group turns only if all its members do. A `turn` on the element draws
it at that angle with no motion.

```json
"hand": {"kind": "shape", "closed": true, "fill": "muted", "pivot": [440, 380], "start": {"opacity": 0},
         "points": [[448, 380], [440, 155], [432, 380], [440, 405]]},
"out":  {"do": "appear", "target": "hand", "grow": 0},
"turn": {"do": "turn", "target": "hand", "to": "6 * minute", "at": "end(out)"}
```

A `group` draws the instances its `members` selects as one layer: they appear, fade, move, grow, pulse and turn as one thing, about the middle of their bounds or the group's `pivot`, and none shows through another while the group fades. An instance is in one group at most, groups do not nest and members are not `fixed`. Hide the group, not its members, when they appear together: a member's opacity is multiplied by the group's. A group is drawn as one layer at its own `z`, and its members' `z` only order them within the group. A group that gives no `z` is drawn at the highest of its members', so a stem at `z` 1 outside a group whose seed is at 2 and soil at 3 is drawn behind both. A group that gives a `z` is drawn at it, even 0, whatever its members' are; to draw an instance between two members of one group, take one of them out of the group, because one layer is wholly above or wholly below it. When an instance outside a group overlaps, as drawn, a member that its own `z` would put on the other side, `check` gives an `order` warning that names both: change their `z`, or take one of them out of the group. A ring drawn round a member that touches nothing of it is not warned. A label does not go in a group that travels. A shot dims a group by its members: as little as its least dimmed visible member, so a grid with a line in the shot is not dimmed though its middle lies outside, and a group wholly out of shot is dimmed by its nearest member. A moon of a dark disc, a lit part and a facing arc:

```json
"moon": {"kind": "group", "repeat": 8, "members": "moonDark[i] + moonLit[i] + faceArc[i]", "start": {"opacity": 0}},
"in":   {"do": "appear", "target": "moon[phase]", "from": "moonDark[phase]", "grow": 0.25, "dur": 1.1}
```

An element's keys may name a `vars` value that a `set` with `value` changes (topic `steps`), and then the element follows it: it is drawn at each moment with the value then. These keys follow: `at`, `from`, `to`, `y`, `rect`, `ellipse`, `corner`, `points` (and the numbers of an arc), `pad`, `width`, a text's `size`, `turn`, `pivot`, `z`, the element's `let` and the entry a text shows. A value computed from the changing number goes in a `let`: the element's own, or the document's when more than one element names it (below); a text shows `round(...)` or `floor(...)` of it, because a number is shown only as an integer. These keys must not name one, directly or through a `let` of the document or of the element: `repeat`, `when`, a group's `members`, an outline's `around`, an arrow's end given as a selection, a part, a shot, a layout. `start` is read once, with the starting value. Colour does not follow a number. A group with a member that follows, and an arrow or an outline that selects one, follow too. An element that follows by its reference point (a text's `at`, the `from` of a line or arrow, a shape's first point, a `rect`) is not the target of `move`, `gather` or `turn`; put it in a group and move the group.

A `z` that names a changing value is drawn in the order it gives at each moment, which is how one thing passes in front of another and then behind it: a Moon on an orbit tilted toward the viewer, beside an Earth at `z` 2, has `"z": "cos(a) > 0 ? 1 : 3"`, behind the Earth while it is on the far side of the orbit and in front of it on the near side. List `drawing.follow` in `requires`; without it, `check` returns a `capability` error at the `z`. A group that gives no `z` takes the highest of its members' at each moment. `z` stays draw order and is never a height: with planes it orders the elements of one plane, and planes are drawn from farthest to nearest. Where two instances that overlap as drawn change places between two checked values of the change, `check` gives an `order` warning, because the picture jumps; make the order change where they do not overlap, as the Moon does at the side of the orbit.

An element's `opacity`, a number from 0 to 1 (by default 1) or an expression, is the strength it is drawn at, and it may name a changing value: that is how a thing is hidden while it is somewhere it should not be seen. It multiplies what `start`, `appear`, `fade` and `cross` give, so an element at `"start": {"opacity": 0}` still waits for its `appear`, and a group's multiplies all its members. The key needs `drawing.follow` in `requires`, even as a plain number. A value outside 0 to 1 is refused, at the value of the change where it happens, so clamp a formula with `min` and `max`; a piece is never below 0.28. A Sun swinging round a viewer who faces 225, hidden while behind them and fading over the last 20 degrees before it goes:

```json
"skySun": {"kind": "shape", "plane": "sky", "fill": "sunlight", "ellipse": ["skX + 400 * sin(s - 225) - 20", "skY - 20", 40, 40],
           "opacity": "min(1, max(0, 3 * cos(s - 225)))"}
```

While its opacity is 0 an instance draws nothing, so it is not named in an edge warning or an `order` warning at that moment; a part or shot still frames it.

Name a centre, a radius or an offset once, in the document's `let`, and write it by name in every key that needs it: `"let": {"orbX": 790, "orbY": 260, "orbR": 150}`, then `"ellipse": ["orbX - 24", "orbY - 24", 48, 48]` and a `shape`'s arc `["orbX", "orbY", "orbR"]`. A change to the centre is then one patch to `/let/orbX`, and an element that is drawn from it cannot disagree with another. The same holds for a place computed from a changing number: a document `let` may name it (topic `steps`), so the Moon's place is written once and its lit half, its dark disc and its facing arc each name it.

Where each instance has its own value, as eight Moons each have a place and a size, write it once in one element's `let` and take it from there with `s.m`: in an expression, `orbDark[i].mx` is the value `mx` of the `let` of instance `i` of `orbDark`, whose `s` must select one instance (`orbDark[8]` of eight Moons is an `eval` error). The lit half and the arc then name the dark disc, and a change to the disc's radius is one patch:

```json
"orbDark": {"kind": "shape", "repeat": 8, "ellipse": ["mx - r", "my - r", "2 * r", "2 * r"], "fill": "muted", "ink": "line",
  "let": {"r": 24, "mx": "orbX + orbR * sin(270 - 45 * i)", "my": "orbY - orbR * cos(270 - 45 * i)"}},
"orbLit":  {"kind": "shape", "repeat": 8, "closed": true, "fill": "sunlit",
  "points": [{"arc": ["orbDark[i].mx", "orbDark[i].my", "orbDark[i].r"], "from": 180, "to": 360}]}
```

A name of an element's `let` that is also a run of a text element (a placeholder of its entry) is an `expr` error when taken as `s.m`, and values that name one another through `s.m` form a cycle, which is an `expr` error. An instance whose `let` value follows a changing number (topic `steps`), and one that names it as `s.m`, follow it too.

A text element's runs are its entry's placeholders: in `"{a} − {b} = {ans}"` the runs are `a`,
`b` and `ans`, and `runs.ans.text` fills `ans` from an entry until a verb sets it. A piece is a
quantity: it is never faded below a ghost (0.28), and nothing removes an element.

## colour: profiles, the colours a document names, and changing an operation's colour

A document is made for a profile. With no `profile` it is `open`, which fixes no colour's meaning. Write `"profile": "maths"` for an explainer on arithmetic that draws the operation roles (`components.arithmetic`), whose colours then mean what the profile fixes. An operation role stays drawable in either profile, and an operation's colour is not used for anything else in `maths`. A profile the studio does not have is a `ref` error. A profile also says whether the motion rules about what a learner can follow are rules or advice: in `maths` a document that breaks one is refused with a `motion` error, and in `open` it plays and reads with a `motion` warning that gives the reason (topic `findings`). Write `maths` for arithmetic, so that a learner of it sees one change at a time.

For a colour that is not an operation's, give the document its own, under `colours`, one entry for each, and name it wherever a role is taken (topic `elements`):

```json
"colours": {
  "hour": {"light": "#CF6900", "dark": "#FCA200", "cue": "the short, wide hand, and the hours on the left"},
  "minute": {"suggested": "purple", "cue": "the long, thin hand, and the minutes on the right"}
}
```

A colour has a value under `light` and under `dark` for each appearance the document is made for (below), or `suggested` with `orange`, `green` or `purple` (the `open` profile's own values, which differ a little from the table's), and a `cue`: what tells its marks apart without colour, such as length, width or place. A `tag` beside a colour of the document's takes that colour as its `ink`, since `result`, its default, may be too near it. `colour` warnings follow (topic `findings`). What a colour is held to depends on how it is drawn: as a stroke or text (a line, a text element or a run, an outline, a shape's `ink`, a `tag`) it keeps 3:1 with the sheet, and named in a `tint` it keeps 3:1 on its own soft form as well; drawn only as a fill (a shape's `fill`) it is held instead to 20 apart from the sheet, with normal vision and each simulated deficiency, since a large pale fill is seen without the contrast a thin line needs, and the warning then says it is drawn only as a fill. Two names for one colour are not wanted: if the person means the same thing by both, use one name, and the warning says which of the two the format also draws.

Colours that keep 3:1 contrast with each sheet and with their own tint, and are 20 apart from `text`, `pencil` and `line`:

| Colour | Light | Dark |
|---|---|---|
| orange | `#CF6900` | `#FCA200` |
| teal | `#1B8A8A` | `#4EBABA` |
| green | `#189042` | `#5AC672` |
| purple | `#995DE1` | `#C67EFF` |
| pink | `#D54290` | `#FF6CB7` |
| blue | `#247BEA` | `#6390FF` |

- A colour the person names in words: use its row of the table. `muted` is within 20 of teal and of pink in some conditions; if the document draws `muted`, `check` says so.
- Values the person gives: use them, and report each `colour` warning in plain words. When a colour is hard to see, say on which background and offer the nearest value that shows, which the warning names. A person's choice stands.
- The person wants different colours and names none: offer orange and purple, and say that they stay apart for colour-blind viewers and on both backgrounds.

### Changing an operation's colour

In `maths` the six operation colours are fixed. Change one only when the person asks for it, never on your own, and never to colour something that is not an operation (that is a colour under `colours`). Before the edit, say why the colour is fixed, in your own words and in a few lines, then ask:

> The colour for taking away is the same in every ChalkScript explainer, so that a child who has learned what it means can rely on it. The colours were chosen with research on colour vision in mind, and they are checked so that colour-blind children can still tell them apart. I can change it for this explainer. The studio will check the new colour against the others, and an app that plays the explainer may show the standard colour instead. Shall I change it?

Name the operation by what it means: taking away (`subtract`), trading or regrouping (`trade`), the answer (`result`), adding or joining (`add`), groups of (`multiply`), sharing (`divide`). Make the edit only after the person says yes:

```json
"style": {
  "overrides": {
    "subtract": {"light": "#995DE1", "dark": "#C67EFF", "asked": "Make taking away purple, like our worksheets."}
  }
}
```

`asked` is required in `maths` and holds the person's request, in their words. Give a value for each appearance the document is made for: the table's row for a colour named in words, or the person's own values. Every `check` and `edit` then returns an `override` warning for the operation, which is expected and stays; do not try to clear it. Report any `colour` warning on the new colour in plain words, as for a colour of the document's own, and offer the nearest colour that shows or a colour that stays apart; the person's choice stands. The studio's window shows a notice with a button, "Use the Standard Colour", which removes the override. To restore the colour yourself, remove the operation's entry, and `overrides` when it is left empty. In `open` nothing is fixed: when the person asks for an operation's colour to change, write the same `style.overrides` entry with `light` and `dark` and no `asked`, make the edit without explaining or asking, and expect no `override` warning and no notice. It changes that operation's colour wherever it is drawn, the components' crosses, tallies and boxes included, and `colour` warnings apply as usual. A colour for anything else is still under `colours`. Change an operation's colour with `style.overrides`, not by giving the digits or marks that mean the operation a colour of your own: the cross-outs, tallies and boxes that the format draws by default keep the operation's colour, so a step that names your colour and also crosses out gets a `colour` warning saying that your colour is named beside the operation's standard one. Name the operation (`"ink": "subtract"`) after the override instead, so that every mark of the operation has one colour.

### Appearances

A document is made for both appearances, light and dark, unless `appearances` says otherwise. Keep both unless the person says that the explainer is only for one, or has chosen colours by looking at one and does not want to tune the other; then write `"appearances": ["dark"]` (or `["light"]`) and give each colour only that value. A value given for the other appearance is kept and not checked. Do not drop an appearance to silence a warning: offer the nearest colour first, and drop the appearance only if the person prefers. Tell a person who asks that a player whose screen is in the other appearance still draws the explainer in the one it is made for, with its caption and controls. Look at a colour in each appearance the document is made for with `show`, `image` and `appearance`. The person can also tick Light or Dark in the studio; ticking one writes a value for each colour that has none there, which `check` then measures like any other.

## steps: steps, actions, timing and the verbs

A step is one change to the picture with one line. Keys: `say` (the step's line, an entry name),
`actions` (name to action), `when`, `shot`, `camera` (`"cut"`, topic `camera`), `duration` (replaces the end of the last action),
`hold` (seconds after), `counts` (the step counts aloud), `like` (copy another step's keys,
replacing those given), `act` (do it with me, which the studio plays when the person chooses it) and `why` (not played; see `document`).

An action has `do` (the verb), `target`, `at` (start, seconds or an expression such as
`"end(arrow) + 0.2"`), `dur` (per instance), `each` (stagger between instances), `reverse`,
`ease` (a curve name), `when`, `wait` (`"voice"`, or a mark such as `"@earth"`) and `mark: true` (undone when the next step
begins, as a tinted digit). An action ends at `at + (n − 1) · each + dur`; the step's timeline
is the latest end, plus `hold`. An action with no `at` starts at 0, with the step's line: chain it
with `"at": "end(name)"`. Default durations: appear 0.3, draw 0.4, fade 0.35, travel 1.2
seconds. `wait: "voice"` holds the step's clock at that action's start until the lines said before
it have been heard (on an `each`, at each instance): use it on an action that should follow the
line, not seconds guessed for it. The studio plays with a stand-in voice that says nothing and takes the time a line would take to say: 0.3 seconds and a third of a second for each word of its spoken form, at the player's pace. `wait: "voice"` therefore holds in the studio for about as long as it would with a spoken line, which is an estimate and not the time of any particular voice. Every action that starts at or after a wait is delayed by its hold; to keep an action with the line, start it before the wait. `show` lists such an action's row with the time it was written for and the action whose wait moved it (`written for 0.5 s, after the hold at turn`), and the hold's row names the action.

To start an action at a point inside a line, mark the point in the line and wait for the mark, with no time guessed: `{@earth}` in the entry, and `"wait": "@earth"` on the action. The mark is neither shown nor said. The action starts when the voice reaches the mark in a line begun at or before the action; the studio's stand-in voice reaches it 0.3 seconds and a third of a second for each word before it after the line begins, and a voice that does not report its place releases the wait at the line's end. A wait for a mark holds the step's clock as `"voice"` does, so it holds a changing value and a camera that follows one, and every action that starts at or after it is delayed by its hold. Actions that start at one moment and wait for different marks hold one after the other, and all start at the later mark, so give actions that wait for different marks different `at`, each after the one before it (`check` gives an `eval` warning for the form that does not, topic `findings`):

```json
"meet": "Here is the Sun. {@earth}Here is our Earth. And {@moon}here is the Moon.",
"sunIn": {"do": "appear", "target": "sun", "dur": 0.6},
"earthIn": {"do": "appear", "target": "earth", "at": "end(sunIn)", "wait": "@earth"},
"moonIn": {"do": "appear", "target": "moon", "at": "end(earthIn)", "wait": "@moon"}
```

The mark is in one line of the step, the step's own or a `say`'s, in every wording of the source locale, or the wait is a `ref` error. A translation puts the mark at the phrase that corresponds, and one that lacks it is a `wording` warning, where the action waits for the whole line. A `frame` is not stopped part way by a wait (topic `camera`); wait before it or after it. `show` gives each mark a row at its estimated time and each hold the mark it waits for. The row of an action or a `frame` that waits for a mark ends `, waits for @first`, and, where it starts a tenth of a second or more after the voice reaches the mark, `, 1.7 s after it`: a wait for a mark does not shorten what the action is chained after (`at`), so an action at `end(zoom)` that waits for `@look` starts when `zoom` has ended or the voice reaches `@look`, whichever is later, and a gap in the row is the time before it, the chain, takes beyond the mark. To have the action start as the voice reaches the mark, give it no `at` that chains it after a longer action, or shorten what it is chained after.

| Verb | Kind | Does |
|---|---|---|
| `appear` | appear | From opacity 0; `rise` (a distance: it starts this far below its place, so a negative number drops in), `grow` (a scale from 0 to 1 that it grows from, about its `pivot` if it has one, and else about its middle: a text's, of the text as drawn, so it needs no `rise`), `from` (a point `[x, y]`, or one instance such as `moonDark[phase]`: it starts with its middle, or `pivot`, there and travels to its place as it grows; not with `rise`), `place` (`split(ten[k])`), `text`. The target may be a group. |
| `fade` | fade | To `to`, 0 to 1 or `"ghost"`. A crossfade from one arrangement to another is two groups, one faded to 0 and the other appeared in the same action time. |
| `draw` | draw | Draws the stroke of a `line`, `arrow`, `outline` or `shape` with `ink` from progress 0 to 1. A `shape` with only `fill` is whole from the start: use `appear`, `fade` or `move`. A `width` thickens the stroke (topic `elements`); do not draw a thick line as a filled `shape`. |
| `cross` | draw | Draws a piece's cross-out; `fade` seconds then ghost it. |
| `tint` | draw | A pale `ink` role behind a run of an `equation` text; with `mark`, marks a digit. The studio refuses `tint` on an element, or on a run of a text in another style, as `capability`: to mark a numeral or a word, draw an `outline` round it. |
| `move` | travel | To `to`, or back to its place. `to` places the instance's reference point (a text's `at`, the `from` of a line or arrow, a shape's first point, a group's middle, else the top-left corner of its bounds) and the geometry goes with it, so elements moved to one point each go by their own point and do not keep their places relative to each other. `via` keyframes `[offset, x, y]` with `x0`, `y0`. |
| `gather` | travel | From the positions of `from` to their places. |
| `turn` | travel | Needs `drawing.turn`. Turns a `line`, `arrow`, `shape` or group of them about its `pivot` to `to`, an angle in degrees, by the difference from its angle now; from 150, `to: 360` carries on round to twelve. Without `to`, back to its place's angle. |
| `look` | instant | Sets a piece's `value` look. |
| `set` | instant, or timed | With `text`: sets a text or run to the entry. With `value` (needs `drawing.follow`): changes a `vars` value to `to` over `dur` seconds, by `ease` (the `travel` curve by default); it has no `target` or `text`. See below. |
| `tag` | appear | A small card with the entry `text` over each target, as wide as its text; its `dur` is how long it is shown, at full strength for the middle half (0.3 by default, so give `dur: 2` for a card to be read); its `ink` is `result` unless given. |
| `pulse` | appear | Grows to 1.15 and back, about its `pivot` if it has one, and else its middle; a group pulses as one. |
| `say` | instant | Queues the entry `line`; `count: true` for a count; `caption`. |
| `each` | none | For each instance of `target`, runs `then` every `gap` seconds, with `i`, `index` and its `let`. |
| `frame` | camera | Moves the camera to the shot `shot` at `at`, over the camera's move (0.9 s) unless `dur` is given; `dur: 0` cuts. No `target` and no `mark`; only among a step's own actions. See topic `camera`. |

`each` counts instances, or sets a number that changes within the step. It names a `target`, a
`gap` in seconds, optional `let` locals evaluated with `i`, the instance's position from 0, in
scope, and `then`, the actions run for each instance; an action in `then` without a `target` acts
on the current instance. `index` is the current instance's own index in its element, as in `ring[index]`:
name what belongs to the instance with it, such as its dots, `"slice(dot, index * b, b)"`, and count
with `i`. The two agree in the watched part, but in do it with me the learner may take the instances
in any order (topic `acts`), and only `index` follows the one taken. Count over `first(n, s)`, not over every instance with a `when` in `then`: an iteration it skips still takes
its `gap`. Numerals that do not change are not set by a verb: number repeated text
elements with the element's own `let` (topic `elements`) and bring them in with `appear` and
`each: 0.24`, a stagger. A step whose `when` is false for the problem is not among that problem's
steps, so `show` of it names the steps the problem has.

A quantity the explainer is about (a phase, a time, a level, a length) that changes during a step is a `vars` value, changed by a `set` with `value`, with the shapes that show it written as formulas of it. The Moon's lit part is one shape of two arcs whose radius is a formula of `p`, so that one sweep moves it, the ring and the line of sight together:

```json
"requires": ["drawing.follow"], "vars": {"p": "phase"},
"viewLit": {"kind": "shape", "closed": true, "fill": "sunlit", "let": {"side": "mod(p, 8) <= 4 ? 1 : -1"},
  "points": [{"arc": [440, 625, "105 * side", 105], "from": 0, "to": 180},
             {"arc": [440, 625, "105 * side * cos(45 * p)", 105], "from": 180, "to": 0}]},
"sweep": {"do": "set", "value": "p", "to": "phase + 1", "dur": 3}
```

If you would compute the shape from a number, change the number; if you would move the shape, move it. A thing that moves, turns, grows, fades or pulses as a whole takes its verb; a thing going round a centre takes a `vars` value for the angle, its place written once in the document's `let` with the point formula of topic `expressions`, and one `set` of the angle for each stage of the journey (below); several things that follow one quantity take one `set`; a count with a piece or a word each is an `each`; a value fixed for the problem is a `let`. A value holds between steps: the next step starts from where the last `set` left it, and a `set` with `mark: true` is undone as the next step begins. Two `set`s of one value must not overlap, and the value must start as a number. The step's still has each value at the step's end. `ease: "linear"` suits a steady cycle such as a month. The reader checks every following instance at 33 values of each change and refuses a problem where one fails (an `eval` finding that names the value); a failure at another value draws the instance as it last was.

A thing going round a centre is a place computed from an angle, not a `move`: a `move` goes in a straight line, which cuts inside the circle, and a `turn` carries a thing about its own pivot and does not carry it round another point. Write the angle as a `vars` value, the place as a formula of it in the document's `let` (the point formula of topic `expressions`), and name that place in each part of the thing. A Moon one eighth of an orbit further on each time, whose blue arc keeps facing the Earth, is one number whose steps are the eighths:

```json
"requires": ["drawing.follow"], "vars": {"p": 0},
"let": {"mx": "520 + 150 * sin(270 - 45 * p)", "my": "260 - 150 * cos(270 - 45 * p)"},
"moonDark": {"kind": "shape", "ellipse": ["mx - 24", "my - 24", 48, 48], "fill": "muted", "ink": "line", "z": 1},
"faceArc": {"kind": "shape", "ink": "earth", "width": 6, "z": 3, "let": {"b": "450 - 45 * p"},
  "points": [{"arc": ["mx", "my", 31], "from": "b - 55", "to": "b + 55"}]},
"moon": {"kind": "group", "members": "moonDark + faceArc"},
"next": {"do": "set", "value": "p", "to": 1, "dur": 1}
```

The Moon travels along the orbit at each moment, and the arc, whose angle `b` follows the same `p`, turns with it. A clock's hands are a `turn` of each, or a `vars` value of minutes that their `turn` names; things on a turntable are a `turn` of their group.

A duration a person asks for ("slower", "hold longer") is usually `dur`, `each`, `gap` or `hold`.

State a time once and derive the times that depend on it, so that a change is one patch. A
`let` value (`"ringTime": 0.3`) may be named in a `dur`, `at`, `each` or `gap`; `end(action)`
does the same for an action's `at` outside an `each`. In the equal-groups example the ring's
`dur` is `"ringTime"`, the dots' `at` is `"ringTime"` and the `each` gap is
`"ringTime + b * dotGap"`, so slowing the ring is
`{"op": "replace", "path": "/let/ringTime", "value": 0.5}`.

## wording: lines, placeholders and languages

`wording` maps a locale to sections: `shared`, and wordings named by the author (the examples
have `everyday` and `formal`). An entry is a string or an object with exactly one of `text`,
`forms` (plural categories, `other` required, chosen by `n`) and `select` with `cases`; and may
have `spoken`, `visual: true` (shown, never said), `emphasis` (a placeholder set in the result
colour), `pronunciation`, `notes` and `maxLength`.

- `select` and `cases` choose a text by an expression; a case's key is `true`, `false`, an
  integer's digits or a string, and `*` matches the rest (no match is an error):
  `{"select": "minute == 0", "cases": {"true": "The long hand points straight up.",
  "false": "Move the long hand to {minute} minutes."}}`.
- `{name}` inserts a value; `{groups:a}` fills the entry `groups` with `n` set to `a`.
- `{@name}` is a mark: a point in the line that an action can wait for with `"wait": "@name"` (topic `steps`). It is not shown or said and takes no space. Put it in the text that is said (`spoken` when the entry has one; the shown `text` has the same marks or none), once in a text, not in a `visual` entry or a phrase, and in each `forms` or `select` case that is played. Each wording and each translation places it at its own phrase.
- The text outside placeholders must contain no digit.
- A caption that differs from the speech is a phrase entry, which is a text entry and may have `spoken`.
  With the `let` values `"tens": "div(minute, 10)"` and `"ones": "mod(minute, 10)"`, `{tens}{ones}` pads a
  number (05, 00), and is said "seven:zerofive" without `spoken`. These show "Make the clock say 7:05."
  and say "seven oh five":

  ```json
  "clockOh": {"text": "{hour}:{tens}{ones}", "spoken": "{hour} oh {n}"},
  "goal": "Make the clock say {clockOh:minute}."
  ```
- In an entry that is said, a number placeholder must not touch a letter: "Count by {b}s" is an
  error, since its spoken form cannot be derived.
- An entry name is in `shared` or in a wording, never both. Each wording must provide every entry
  its watched part uses: step lines, the entries of `say`, `set`, `tag` and `appear`, runs, and
  `intro.watch`.
- A translation is another locale with the same sections and names; each entry is an object with
  `of`, the first 8 digits of the source entry's hash. Edit a translation only when asked.

To change what a step says, edit its entry in the wording being played: for example
`{"op": "replace", "path": "/wording/en-US/everyday/make", "value": "Make {groups:a} of {b}."}`.

## camera: parts, shots and layouts

`parts` names selections (`"tens": "ten"`). A shot frames parts and an optional `region`, with a
`margin`: `"trade": {"frame": ["tradedTen", "arrow", "ones"]}`. A shot names parts and never
elements: an element's name in `frame` is not a part unless a part has that name. To frame an element,
give it a part, which may have the element's own name, `"parts": {"stem": "stem", "plant": "seed + stem
+ leaf"}`, and name that. A `region` is a rectangle
`[x, y, width, height]` in the drawing's units, with `x` and `y` its top left corner and *y* down:
`"sky": {"region": [0, 0, 1000, 200], "margin": 20}` frames the top fifth of the stage. A step's `shot` is used only in a
layout with `camera: true`. A step with no `shot` keeps the shot of the step before it, the first
the `opening` shot, and with neither frames the whole drawing, grown by the style's margin (12 units) as a shot's region is, so nothing lies on the picture's edge. When a step's shot frames
differently from the one before, the camera moves first (0.9 seconds in the standard style) and the
step's actions start after the move, so an action at 0 starts at 0.9, as `show` lists it; the
step's line still begins at 0. To go to a different view at once, as from a diagram to what is
seen standing on a planet, give the step `"camera": "cut"`: the camera is on the step's shot from its
first frame, there is no lead, and its actions start at their own times; only a step whose shot
differs from the one before it changes. Cut when the new shot is a different place, not a nearer or
farther look at the same one; a cover faded over the drawing to hide a move is not needed. In a step where a `set` changes a value, the shot is framed round what its parts cover at
every value of the change, and the camera holds that frame throughout: a plant that grows during the step is
inside the picture from the start, and the seed it grows from is drawn small. Write the shot to frame the
plant as it will be; the step that follows is framed at the value the change left. To have the camera in close
on the seed and widen as the plant grows, give the shot `follow` naming the value, as in
`"close": {"frame": ["plant"], "margin": 30, "follow": "g"}`: in a step that plays in `close` and changes `g`, the
camera moves in to the shot framed with `g` at its starting value, then widens at each moment to frame the shot with
`g` as it is then, holds when `g` holds (as at a wait for the voice or a mark), and ends framed with `g` at its end, which is the
step's still and what Reduce Motion shows. Follow only something that grows or shrinks by at least a quarter, steadily,
over at least the camera's move (0.9 s), with a margin and with nothing else running during the change, though a `say`
may. A region that falls back by less than 2 percent of the largest size it has reached still counts as steady, as a stem's
hook straightening does. A shot that follows a thing that travels, such as a ring that marks the Moon round its orbit, is
refused in `maths` and plays with a warning in `open` (and with no profile), because the camera would hold the ring still and move
everything else past it, and a young learner may read the rest of the picture as what moves. Two forms work. One is to frame
the whole path, with no `follow`; the thing is then smaller. The other is to draw the view from the traveller: a picture in which it stays
still and what it travels past turns round it, as `phases-of-the-moon-2` draws the sky seen from the Earth, with the Moon fixed
in it and the Sun going round. Offer both to the person.
A shot that follows a value does not follow it in a step that does not change it. The finding says which of
these it found: the region it frames keeps its size over the whole change; it grows and then falls back, with the sizes and the
values it names (frame the whole path, or only parts that grow throughout); or it grows too
little, and, if it keeps its larger side over a stretch of the change, the stretch, by the value's range. A region
wider than tall whose stem rises from its middle keeps its width until the height overtakes it, so the camera
does not move at first: give the shot a part that grows from the first value of the change, such as a root
that grows down as the stem grows up, or remove `follow`.

To move the camera more than once in a step, as in "zoom into the Earth, then look up", give the step one
line and a `frame` action for each move after the first: `"zoom": {"do": "frame", "shot": "earth"}`,
`"town": {"do": "appear", "target": "town", "at": "end(zoom)"}`, `"up": {"do": "frame", "shot": "sky",
"at": "end(town) + 0.3"}`. The step's own `shot` still gives the move before its actions; each `frame` then
moves from the shot the camera holds to its own, over 0.9 s by default, or at once with `"dur": 0`. In `maths`
nothing else may run while a `frame` moves, though a `say` may; start the next action at `end(...)` of the
`frame`. In `open`, or with no profile, an action that does, such as gears turning while the camera goes round them,
plays and reads with one warning at the `frame` that names each action. A wait for the voice or a mark may be at a `frame`'s start
but not inside its move (a `motion` finding, as above). Two `frame`s may not start together or overlap in any profile. The step's still, and the start of the next step, are on the last `frame`'s shot, and a next step
with no `shot` stays there. Reduce Motion shows a step as its one still, on that last view, so
the views a step's camera passes through before it are not seen: split the step, one view to each, where each must be seen. A step that cuts with `"camera": "cut"` cuts only its first move. In a step
whose shot follows a value, a `frame` comes after the change. `show` lists each `frame` as `1-1.9 camera
moves to earth (zoom)`. To see where the camera

is at a moment without watching, ask `show` for `image` and `at`: its `camera` gives the `view` in the
drawing's units and the `follows` value, with `values` giving the number then.

To find out whether anything touches the edge of the picture, read `show`'s `edges`, which it gives with or
without `image`: the instances the camera does not dim that lie within 1 percent of the picture's shorter side
of an edge, or that the edge cuts by a sliver (2 to 50 percent of the instance), each with its `side` and its
`distance` inside that edge in the drawing's units, negative where it is cut. An empty list says nothing is at
an edge; a step that is judged at its still has the same instances as the `camera` warning of `check` (topic
`findings`). A shot with a `region` and a `margin` of 0 has the region's edge on the picture's edge, so an
instance at the region's edge is at the picture's; give the shot the margin, widen the region, or move the
instance. A shot with no `region` frames the whole drawing with the margin, so it has none of these. `camera.slid`
is how far the camera moved the view off the middle of the shot's region, in the drawing's units, where it did: a
close shot near the edge of the drawing is moved to keep the picture full of drawing, and a `region` widened on the
side it moved from centres it. A shot that is tilted or on a plane has no `edges`; its `camera` lists what it hides.

### Planes and a tilted shot

To look up from a diagram to what is seen from the ground, as from the Earth toward the Moon, without
a fade or a drop-in to hide the move, list `drawing.planes` in `requires`, place the drawing that is seen
standing on a plane, and give a shot a `tilt`. The diagram lies on the ground as it is now. An element
without `plane` is on the ground; `"plane": "sky"` puts it on the plane `sky`, whose drawing is
in the same coordinates as everything else, so an element keeps the numbers it had. A plane is placed by
the point of its own drawing that stands on the ground, `origin`, the ground point it stands at, `at`,
the direction it faces, `toward` (compass degrees, as `up`), and `tilt`, 0 lying flat and 90 upright:

```json
"requires": ["drawing.planes"],
"planes": { "sky": { "origin": [815, 815], "at": [295, 260], "toward": 270, "tilt": 90 } },
"elements": { "seeDark": { "kind": "shape", "plane": "sky", "ellipse": [615, 530, 190, 190], "fill": "muted" } },
"shots": {
  "sky":      { "frame": ["sky"], "plane": "sky", "up": 270, "tilt": 90 },
  "overview": { "frame": ["top"], "margin": 20, "up": 270, "tilt": 55 }
}
```

The plane `sky` stands on the ground west of the Earth, with its foot at `[815, 815]` of its own drawing,
and someone looking west (`up` 270) reads it the right way up. A shot's `tilt` is how far the camera
is raised from looking straight down: 0 is the flat camera, and 90 looks level along `up`. The
camera does not roll, so the horizon stays level. A shot with `plane` frames parts that lie on that
plane; a shot over parts on two planes is refused, so give each plane its own shot. A shot shows every
plane in view, so the overview shows the panel standing beyond the diagram, dimmed. To go round a
machine, change `up` between two shots of one `tilt`.

Without more, the camera looks at the middle of what a shot frames from the distance at which a lens
of 40 degrees shows the shot's height, so where it stands depends on the shot's size and margin. To put
it somewhere, give the tilted shot `from`, the ground point it stands above, as numbers or the values
the drawing already uses: `"sky": {"frame": ["panel"], "plane": "sky", "up": 270, "tilt": 90, "from":
["earthX", "earthY"]}` stands the viewer on the Earth. Its height is the one from which, at the shot's
`tilt`, it looks through the middle of what the shot frames: level with that middle at `tilt` 90, higher at
less. The picture is zoomed until the region fits, so the panel may stand at any distance along the
direction the shot faces (here west of the Earth: `at` with the Earth's `y` and a smaller `x`); farther
away it is seen with less perspective, not smaller. `from` needs a `tilt` above 0, and what the shot
frames must lie ahead along `up`; the finding gives the `up` that faces it.

To fill the picture behind the panel, as a night sky round the Moon, give the shot `"backdrop": "night"`,
a colour role as `fill` takes. While the camera holds the shot the whole drawing area behind every plane is
that colour, in the appearance shown, including the bands of the sheet that a player leaves beside or above and
below the picture when its area has a shape other than the layout's; it fades in during the move to the shot, as the camera tilts up,
and out during the move away, and the top-down view keeps the sheet. Give the panel's card the same
role, and its edge disappears into the sky. Do not make the card larger instead: a larger card stands
on the ground and is seen as a wall during the tilt. A flat shot needs no backdrop, since a rectangle
that covers its view serves.

When a step moves between two shots whose tilt or plane differ, the camera's eye moves in a straight
line, so a tilt from looking down to looking level turns the camera where it stands. It is a camera
move like any other: it takes 0.9 s, and nothing else in the step runs during it. A `frame` can do it
within a step. A flat shot on the ground moves as before.

Things to give each plane: elements that lie on a plane stay on it, so a group's members are all on the
group's plane, and an arrow or an outline reaches only instances on its own plane. Text stays level
and facing the picture, at the size the picture shows its plane at that point, so a label on a
receding plane is smaller than one nearby. Strokes narrow as a plane recedes. Two planes whose
drawings cross are refused; a panel standing on the ground touches it along an edge, which is
allowed, but a panel whose drawing reaches below its foot would pass through the ground. Give a panel
a backdrop element, such as a card the size of its drawing, so that it hides the ground behind it, and
give the ground something to recede, such as a faint grid, since a tilt on an empty ground reads as
a zoom. A step with `act`, and a shot with `follow`, are not tilted and not on a plane. A step whose
camera moves while a machine turns, as in gears turning on the ground while the camera tilts and goes round them, breaks the rule
that a camera move and a step's own motion do not run at once: in `maths` it is refused with a `motion` error, so turn the machine,
then move the camera; in `open` it plays and reads with one `motion` warning at the `frame`.

Check a tilted shot without watching it. `show` with `image` returns the `camera` of a shot seen in space with `tilt`,
`plane`, `eye` and `looksAt` (each `[x, y, height]`), `lens`, `from` and `backdrop` (where the shot gives them), `texts` (each text's id and the size it is drawn at) and
`hidden` (the number of instances that cannot be seen, which of them are hidden behind a plane or the camera and which are out of shot, as
`behind` and `outOfShot`, 0 where none is, and a few of them by name with what covers each or whether it
is outside the picture or behind the camera, with `dimmed` where it is out of shot and meant to be dim; the instances of one
element that share a reason, such as the lines of a grid behind the camera, are one entry with their `count`). The timeline's row for the move says where the camera
stands at each end: `0-0.9 camera tilts to sky (tilt 0 to 90, facing 270); stands at 790, 260, 120.9 high to 837.6,
260, 182.5 high`. A shot with `from` stands where it says, `eye` confirms it, and its row ends `, above its from 837.6, 260`. The
text of `show` always has the line `not seen: 0 hidden behind a plane or the camera, 3 out of shot` for a tilted shot, so read it as the answer to
what the camera cannot see, whether or not it is 0. The
player also warns, for each problem, of an element in shot that a plane hides and is not dimmed (move it or put it
on that plane), of text drawn below two thirds of the body size, of a region foreshortened to under a third of the
picture (lower the tilt), and of the back of a plane in a still (give it the `toward` the camera faces); and it
refuses a region partly behind the camera, an eye below the ground, and an eye behind the plane its shot frames,
with the `toward` to give it.

The camera's picture has the shape of the layout's `size`, whatever the shots frame. In a drawing area of
another shape the player scales that picture to fit inside, with margins, and never crops or stretches it.
`show` says how much of the area the picture covers as `fills` in its `camera`, which is the layout's
ratio over the area's, or the area's over the layout's, whichever is smaller: an 880 by 800 layout shown
in the Wide preview, at ratio 1.78, fills 0.62 of the area, so it is shown with wide margins at the
sides. To fill a Wide area, give a layout whose `size` is that shape (this topic, below). What lies outside the shot is dimmed, not hidden; a group is dimmed by its members (topic `elements`). An element whose bounds
contain the shot's region, such as a backdrop, a sky or a cover that spans it, is not dimmed, wherever its middle
lies; one that does not reach the whole region is dimmed by its middle as any other. `fixed: true` also stops the
dimming, but draws the element outside the camera, above everything. A shot's `up`
turns the picture so that a direction in the drawing, in degrees clockwise from twelve, points to
the top, with text kept level: to look along a sight line drawn at angle `a`, write
`"fromEarth": {"frame": ["home", "chosen"], "up": "a"}`. The camera turns the shorter way during its
move, and the next shot without `up` turns it back. Another layout has `suits` (an expression of `areaW` and
`areaH`), `size`, `camera`, `band` (the height at the top of the drawing kept for `fixed`
elements when the camera is on; 0 by default) and `let` replacements; the first that suits the
window, by name, is used, and otherwise `stage`. The studio's window chooses the layout from the area the
pane gives the drawing, or from the shape chosen in its Preview control.

The document holds the drawing and its words only. The question, the line and the controls round
the drawing are arranged by the app that plays the document, which a document cannot know; the
studio's Arrangement menu only previews what an app might do. Arrange a drawing within the area
it is laid out for, and assume nothing about what lies outside it.

The studio names three ranges of shape, its presets, each with the ratio it previews and that you
arrange for: **Tall**, 0.6 to 0.9, previewed at 0.75; **Square**, 0.9 to 1.35, at 1.1; **Wide**,
1.35 to 2.2, at 1.78. Square is the common case, since an app that puts the caption beside or
below the drawing leaves an area about as wide as it is high. A player never crops or stretches:
inside a range the drawing is scaled and centred with margins, so a layout made at the nominal
ratio is seen with margins at the range's ends. When the person is previewing a preset, arrange
within the frame the window shows, and check the shape with `show` and `ratio` set to the
preset's nominal ratio. The format has no presets; `areas` stores them as ranges.

Make an explainer for Square first (topic `new`), in one layout, and let the camera do the framing: a shot
that frames what a step is about serves most shapes. Add a layout for another shape only when
the person asks for a different arrangement there, or when the drawing sets two things side by
side or one above the other and one shape cannot hold both, as the subtraction example's `tall`
layout does. When a person asks whether an explainer works on a phone held upright or on a wide
screen, look at it with `show`, `ratio` and `image` at that preset's nominal ratio and say what
you see. If it reads well, tell them to tick that shape under "Explainer is made for" in the
studio's window, which saves it in the document. For a shape the document is not made for, the
picture is of the shape asked and the document is drawn in it at the nearest declared shape,
framed; to see the shape itself, the document needs a layout and a range for it (`areas`, below).
If it does not, say what is wrong and offer the smaller change first: a shot, a size or a place,
before a layout of its own. Tell a person who asks that Preview and App arrangement in the
studio change only what they see there, and that the app which plays the explainer decides where
the caption and the controls go.

`areas` declares the shapes of drawing area the document is made for: a list of entries, each a
`layout` (a layout's name, or `stage`) and a `ratio` `[min, max]`, the least and greatest ratio of
the area's width to its height, as plain numbers with 0 < min <= max. Ranges may meet at an end,
as the subtraction example's do at 1.35, and may leave gaps. The layout is still chosen by `suits`;
`areas` says which layout the author expects at each shape. Give each layout's `suits` the same
boundary as its range, and declare `stage` for the shapes it is scaled to fit. A document without
`areas` declares nothing. Change the declaration with an ordinary patch on `/areas`:

```json
{"op": "add", "path": "/areas", "value": [{"layout": "stage", "ratio": [0.9, 2.2]}]}
{"op": "add", "path": "/areas/-", "value": {"layout": "tall", "ratio": [0.6, 1.35]}}
{"op": "replace", "path": "/areas/1/ratio/1", "value": 2.4}
{"op": "remove", "path": "/areas/0"}
{"op": "remove", "path": "/areas"}
```

The first declares for the first time, the second adds a range, the third widens one, the fourth
removes one and the fifth removes the declaration. Removing the last entry with `remove /areas/0`
leaves an empty `areas`, which is a `schema` error; remove `/areas` instead. A range that
disagrees with the layouts is accepted with an `areas` warning, which means a declared range and
a layout's `suits` disagree; when you change a range, change the `suits` of the layouts on each
side of it in the same patch. A range that does not contain the shape of its layout's `size` (the
width over the height) has an `areas` warning too, which says that the layout is shown with margins in
that range: the picture keeps the layout's shape, so give the layout a `size` of the range's shape, or
declare the shape the `size` has.

The rule for `areas`: the person ticks a shape that an existing layout serves, which writes
`areas` only. When you add a layout for a shape, because the person asked for a different
arrangement there, add its range to `areas` in the same patch and say so. Otherwise do not
change `areas` unasked. A layout of its own is usually a copy of the layout it was drawn in.

A layout changes the drawing only through `size`, `camera`, `band` and its `let`. A place or
size that differs between layouts is therefore a `let` value that the elements name, replaced
in the layout. With the document's `"let": {"rowY": 120}` and an element at `[100, "rowY"]`:

```json
{"op": "add", "path": "/layouts/tall/let", "value": {"rowY": 300}}
```

puts the element at 300 in `tall`. An element given a literal place stays where it is in every
layout.

The window shows an area of a shape the document is not made for at the nearest declared shape.
To see a shape, `show` with `ratio` and `image`.

## acts: a step the learner does, and checking it

A step with an `act` is one the learner does in do it with me: the learner taps or draws a line on
the drawing, and the step reads the mark against what is drawn. The keys are in the format
reference, section 15.2; the ones an act needs are these. For a drag, read the topic `drag` too.

```json
"act": {
  "input": "stroke",
  "targets": "whole(ten)",
  "need": "bT",
  "many": true,
  "tally": "subtract",
  "then": {"do": "cross", "dur": 0, "fade": 0.35},
  "done": "do.crossedTens",
  "misses": {"tap": "do.crossTapped", "tooMany": "do.crossedTooMany",
             "whole(one + boxed)": "do.crossedOne", "nothing": "do.crossMissed"}
}
```

- `input` is `tap` or `stroke`; for a handle that the learner moves, `drag` (topic `drag`). `targets` is a selection of the instances a right mark may take, and
  `need` how many of them complete the step (every target for a tap, one for a stroke, and never
  more than there are targets). `many` lets one stroke take several. `order` lists selections that
  are taken in turn. An instruction that names what `order` selects (tens, ones) is wrong for a
  problem where a selection is empty: give the entry `select` and `cases`, as the subtraction example's
  `do.count` does, so that it names only what is there.
- `then` is what a right mark plays, and `done` what the step says or plays once `need` is reached.
  Each line is an entry of the wording, with the `do.` entries in every wording that plays do it with
  me. A `then` that names an `each` runs its next iteration on the instance taken, with `i` the number
  taken before and `index` the taken instance's index, so the learner may take the targets in any
  order and what the iteration draws for its instance is still that instance's.
- `misses` has a line for each wrong mark the learner is likely to make: a `tap` where a stroke is
  asked for, a `stroke` where a tap is asked for, `nothing` for a mark that takes no target, `tooMany`
  for a stroke that takes more than the step needs (`left` is how many it still needs), `order`, and
  a selection for a mark on the instances it holds, such as a one where a ten is asked for. A selection
  must not hold a target. A miss with no line repeats the instruction.
- Some of these are hints and not misses: `tooMany`, and on a tap act `stroke` and `nothing`. A hint's
  line is shown and not said, it does not count toward offering Show me, and with no line the mark is
  ignored and the instruction is not repeated. Write a hint's line as a pointer to what to do ("Touch a
  group to count it."), not as a correction; leave it out where nothing should be shown.
- A stroke that runs through the pieces it needs and slips a little way into one more is read as right: the
  extra piece is not taken, and the kept stroke stops short of it (format reference, section 15.3). One that
  goes right through one piece too many, or through two more, is still `tooMany`. `slip` is the line said
  then, filled with `taken`, the number of pieces taken ("It looks like you meant to cross out {taken}.
  Good."); without it nothing is said for the slip. The `mark` account says when a stroke is read as a slip,
  and when it is not, with the lengths that decided it.
- A target, with its `pad` for a tap, is at least 44 points across (topic `taps`), and the targets of
  a tap do not overlap. The reader says when they are not (topic `findings`, code `touch`).

Check an act with `mark` before telling the person it is done; no one can make the mark for you.
`mark {doc, step, marks}` opens the step as the learner meets it, makes each mark of `marks` in order,
and answers in text:

- The first lines are the step as the learner meets it: the problem, the steps the learner does, the
  instruction, `need`, each target with its box (`x y width height` in the drawing's units, the same
  units as `show`'s `bounds`), and each `misses` key.
- For each mark: `took` the targets it names, or `missed as '<kind>'` with the line the note says, or
  `a hint '<kind>'` with the line the note shows unsaid, or `ignored as '<kind>'` for a hint whose line
  the act does not give, or `ignored` for a mark on a target already taken; a hint and an ignored mark
  say why they are not counted as misses. A mark that took nothing says which target is nearest
  and why it was not taken: how far outside `pad` a tap was, or that a stroke ran too short inside the
  target or did not reach far enough across. A mark that took a target says how long what it plays
  lasts, the lines it says, the elements the picture then draws differently, the tally and whether the
  step is done.

The learner meets an act once its instruction has been said, so `mark` makes its marks then, and a mark made
while the instruction is said is ignored (a drag act with `early` is the exception, topic `drag`).

A mark is `{"tap": [x, y]}` or `{"tap": "ten[0]"}` (the middle of an instance), or
`{"stroke": [[x, y], ...]}`, `{"stroke": "ten[0]"}` (a line along the instance's longer side) or
`{"stroke": ["one[1]", "one[2]"]}` (a line through the middles). Name an instance only if it is a
target or one a `misses` selection holds; otherwise give a point, taken from `show` with `bounds`.

To check an act: make the right marks until `done` is true, and look at the lines it says and plays;
make a mark for each key of `misses` and read the line it says; make a mark on nothing and read the
nearest target it names; make a mark of the wrong input; and, for a stroke that takes several, one
that takes too many. A wrong answer in the account means the act or the mark is wrong: change the
act (the targets, `need`, `pad`, `order` or `misses`) or the mark, and ask again. `problem` is the
problem do it with me is played on. Which steps the learner does is the playing app's choice: without
`fading` the learner does every step with an act, and the steps before the one marked are done right
first. `fading` is for a player that fades support backward over a learner's returns: it is the visit,
from 1, and at visit n the learner does the last n steps with an act and watches the rest.

A step with `act` has `check` findings too: a `touch` warning for a target too small to take or two
tap targets that overlap, and an `eval` warning for a `need` the targets cannot meet and a `misses`
selection that holds a target. The reader measures them before any mark is made. A `wording` warning
names an act whose `order` has a selection that is empty for one sample, where the instruction reads the same
as for a sample where it is not: the instruction probably names pieces that are not there, so give the
entry a `case` for the problem where the selection is empty. The reader compares the first, the last and the
middle sample, so put such a problem first or last among the samples.

## drag: a handle the learner moves, and checking it

An act with `"input": "drag"` asks the learner to move one drawn thing, the *handle*, until a `vars` value
is right: a hand turned to a number on a clock, or the end of a bar slid along a line. It needs
`input.drag` and `drawing.follow` in `requires`, a value in `vars` that starts as a number, and one
`set` of that value in the step, whose `to` is the right value. Everything that follows the value moves
with the handle, as it does in the watched part. The act below is the short hand of the clock fixture;
the hand turns by `t / 2` degrees and the long hand by `6 * t`, so one value moves both and they cannot
disagree.

```json
"hour": {
  "say": "hourLine",
  "actions": {"turn": {"do": "set", "value": "t", "to": "hourT", "dur": 2}},
  "act": {
    "input": "drag", "say": "do.hour",
    "handle": "hourHand", "value": "t", "range": [0, 720], "wrap": true, "snap": 60,
    "then": "watch",
    "label": "do.shortHandName", "reads": "do.shortHandReads",
    "misses": {"place": "do.hourPlace", "short": "do.keepGoing", "tap": "do.holdIt", "nothing": "do.onTheShortHand"}
  }
}
```

- `handle` selects what may be taken hold of, `value` is the `vars` name it changes and `range` the values it
  may take. The document does not say along what: the player reads the path from how the handle is drawn,
  so write the dependence once in the drawing (`turn`, an end's `x`, a point's `at`) and not again in the act.
  A handle that does not follow `value` is a `ref` error.
- `snap` rounds the value when the learner lets go, and `right` is checked then, once. By default the value is
  right when it equals the `to` of the step's `set`; give `right`, a truth value of the `vars`, to accept others.
  `wrap: true` makes the range a cycle, which needs the drawing to be the same at both ends (`eval` error where
  it is not).
- `label` and `reads` are entries: the handle's name and its value as read aloud ("pointing to the 8"), for a
  person who uses VoiceOver. Both are required. `reads` should say something different at each place of rest.
- `pad` (24 by default) is how far round the drawn handle a touch still takes hold of it. A thin hand needs it;
  check the size with the `touch` warnings (topic `findings`).
- `early: true` lets the learner take hold of the handle and move it while the instruction is said; by default marks
  made then are ignored. Set it where the learner would hold the handle while being told, such as a clock's hand or a
  marker on a number line, where the instruction names the place to go. Do not set it where the line gives the method to
  follow before acting, since a learner who moves the handle first has not heard it. Nothing is judged while the line is
  said and no line is said for the move; when the line ends, a handle moved from where the step began and not held is
  judged once as letting go there would be, so a right value is not acknowledged before then, and a touch still holding
  the handle is judged when it is let go. Taking hold of the handle while a miss's line or a hint is said silences it. With
  VoiceOver on the instruction is said first, as without the key. It is a key of a drag alone. How to check it is
  under "While the line is said", below.
- `misses` has a line for each of: a selection of another instance, `tap` (a touch that did not move), `nothing`
  (a touch that took hold of nothing and moved), `short` (let go well short of the right value, in the
  direction of increasing value, said as a hint and not counted as a miss) and `place` (any other value, which can
  say where the handle points). `stroke`, `tooMany`, `order` and `slip` are not misses of a drag.
- Turn one hand at a time. Where one value moves two hands, give the learner the one that moves the other alone:
  the short hand while the long hand is not drawn, then the long hand while the short hand follows. A long hand
  is drawn the same at every multiple of 60 of `t`, so the places of rest of such a step that are 60 apart look
  and read alike; start it from a whole hour and ask for a part of the hour.

Check a drag with `mark` before telling the person it is done. The marks of a drag are these, and may follow
one another in one call (at most 24):

- `{"map": true}` first. It lists each place of rest of the handle (up to 24, evenly spread; the right value and
  the value now are always among them), the value there, where the grabbed point is, and what `reads` says. The
  grabbed point is the handle's point farthest from its pivot. `{"map": [60, 480]}` asks for those values only,
  and `{"map": {"on": "hourHand", "at": [60]}}` for another handle. The places that `reads` says alike are
  places a learner cannot tell apart by ear.
- `{"drag": {"on": "hourHand", "to": 480}}` takes hold of the handle at the grabbed point and turns it to the value
  by the way the drawing goes there, in moves of about 6 units, the way of increasing value. `"back": true` goes
  round the other way (only with `wrap`). `on` may be left out when the step has one handle.
- `{"drag": {"from": [x, y], "to": [x, y]}}` goes in a straight line, and `{"drag": [[x, y], ...]}` through the
  points; the points given are filled in so that no move is longer than 6 units. Use them to try a touch off the
  handle (`nothing`), on another instance (a selection), or across the pivot.
- Add `"hold": true` to leave the finger down; the next drag goes on from where it is, and `{"release": true}` lets
  go. Add `"lift": 0.5` to let go half way and take hold again where the handle then is, as a child does who lifts
  a finger part way.
- `{"adjust": 2}` moves the handle two places of rest on (negative is back) as a screen reader's swipe does, and
  `{"activate": true}` checks it where it is, as a double tap does. Adjusting checks nothing, so the places
  passed on the way are not misses.

The account says, for each drag, what it took hold of (the instance and the grabbed point, or for nothing the
nearest handle, how far it was from the touch and how far outside `pad`), the value at eight of the moves, the most
the grabbed point was from where the finger holds the handle, the moves that the dead radius held (a finger within 40 units of the
pivot does not turn the hand), the value let go at and the place it snapped to, whether it was right, a `short`
hint or a miss of which kind and the line said, what plays when it is right and which elements the picture then draws
differently, and whether the step is done.

A `tap` on a drag step is refused; to reach the `tap` miss make a drag that does not move, `{"drag": [[x, y], [x, y]]}` with both points on the
handle (`map` gives where the handle is).

To check an act: turn the handle to the right value and read what plays; for each key of `misses` make the touch
that is that miss and read the line it says (a `place` miss at a place next to the right one, a `short` hint
part way, a touch on another instance, a tap, a touch beside the handle); adjust and activate the handle and see
that `reads` is said for each place and `done` is true at the right one; and check a later step too, since it
starts from the value the learner left (with `fading`, a step can be opened with the steps before it watched). A
line that names the wrong place, a `short` that never appears, or a `nothing` that says "took" means the act or
the drag is wrong: change `snap`, `pad`, `right` or the `misses` lines, or the drag, and ask again.

### While the line is said

`early: true` frees the handle only once the camera of the step's approach has landed, since no mark is read before
then. A step that moves the camera as it opens keeps its handle unfree for the length of that move, though the
instruction is being said. `show` plays the watched step, in which the learner does nothing, so it looks the same
with and without `early`; check the key with `mark`.

To check `early`, add `"early": true` to the call: the marks are then made while the instruction is said, and the
account says, for a drag, that it was held unjudged and where the handle rests, and, when the line ends after the last
mark, what was judged once and the line said (a hint or a miss, or that the step is done), or that the handle is where
the step began and nothing is judged. A `{"lineEnds": true}` mark ends the line part way, so that `{"drag": {"to": 480,
"hold": true}}`, `{"lineEnds": true}` and `{"release": true}` check a handle still held when the line ends. On an act
without `early` the same call says the drag was ignored because the line was being said.

## whatIf: a part where the learner changes one quantity, and checking its goals

What if? follows do it with me. The learner drags a handle that changes one number, everything drawn from that number follows,
and goals are set in turn. A release that meets no goal says nothing and counts nothing. It needs `input.drag` and
`drawing.follow` in `requires`, and `whatIf` at the top level (the keys are section 15.6 of the format reference).

Give an explainer a What if? when its idea is a relationship between quantities that the picture draws, so that changing one
quantity changes others the learner is reasoning about. Write one when all of these hold:

1. One quantity can be changed by a drag, through a range in which the problem still makes sense, and every other quantity shown
   is either held still or computed from it.
2. What follows is something the explainer taught: the difference, the question's word, the product, which part is larger. A
   goal can then be met only by using that relationship.
3. Two or three goals can be stated as truth values of the quantity, each with a place Show me can go to. Good goals make the
   relationship's boundary visible: equal, a stated difference, the question turning over.
4. The structure of the picture does not change in the range: no element's `repeat` or `when` depends on the quantity.

Do not write one when what changes is only a reading of a display, when the explainer's point is a sequence of steps (regrouping,
counting on) rather than a relationship, or when the change would need pieces to appear or disappear. A comparison tape or a bar
graph suits one; a part-whole bar for addition suits one if written; subtraction with regrouping, tens and ones, and a clock
face do not. Write one only when the person asks for it or the explainer suits it, and say which.

How to write one, on the comparison tape:

- Bind one `vars` value that starts as a number (`"vars": {"m": "a"}`) and write every element in terms of it: a bar's width is
  `m * u`, the other bar's is `b * u`, and the handle's position is the end of the bar. The handle is drawn from `m` itself, not
  from a rounded value, which a drag could not move. A text that shows the value, or a `let` that follows it, shows `round(m)`.
  A text must not name the parameter the value starts from (`a`), since it would show the start while the value changes.
- `bind` is that value; `handle` selects what the learner takes hold of (a grip drawn on the bar's end, at least 44 points
  across with its `pad`); `range` and `snap` give the values and the places of rest; `label` and `reads` are entries that name the
  handle and say its value, and `reads` should say something different at each place of rest.
- `actions` play as the part opens, on the picture do it with me ends on: set a scale value, show the handle, put away what does
  not follow. They must not `set` the bound value. `say` is the line said before the first goal's.
- Each goal has `say` (asks for it, said as the goal opens), `when` (a truth value of the `vars`, checked when the learner lets
  go, with the value rounded to `snap`), `show` (where Show me goes: a place of rest in `range` that meets `when`) and `done`
  (said when it is met). Add `near`, a number of units above 0, to take a release close to `show` there: a learner who lets go
  one place short should not be told the goal is open. A goal that depends on which way the learner came, such as the other
  side of a value, is written against `was`, the bound value as the goal opened.
- Do not write a goal that is already met as it opens (`when` true at the value it opens at): it is not met until a release
  that began elsewhere meets it, so the learner hears an ask and nothing happens. The goal after one met by Show me opens at
  Show me's value.
- A release made while a goal's line is said is judged when the line ends, so write a line that can be heard through.

Check it with the tools before telling the person it is done, as for a drag:

- `show {doc, part: "whatIf", value: 30}` returns the picture with the bound value held at 30, with `values m 30` and the text
  of each text drawn, by id. Check that every number follows the value: ask for the start, an end of `range`, a value that
  makes the bars equal, and a value halfway between two places of rest (39.5), where a text that shows the value must still be
  a whole number. `image: false` leaves the picture out. Without `value` it is the value What if? opens at. `problem` is as for
  `mark`.
- `mark {doc, part: "whatIf", goal: n, marks}` opens goal `n` after the goals before it are met by Show me, and makes the marks
  of a drag (below) on it. The account says how the part opens (what the actions draw differently, the handle, the range, `snap`,
  `pad`, where a touch takes hold), each goal before it, and the goal as it opens: its line filled, `was`, `near`, where Show me
  goes and whether `when` holds there, and whether the goal is met already.
- `{"map": true}` lists the places of rest, where the grabbed point is at each and what `reads` says. Places that `reads` says
  alike cannot be told apart by ear.
- `{"drag": {"to": 39}}` takes hold of the handle and drags it to the value; it is let go there. The account says the value let
  go and where it snapped, and then whether the goal is met, whether `near` took it on to `show`, or that it stays open with
  nothing said. A goal met says its `done` line, how long the picture takes, which elements changed, and the line of the goal that
  opens after the beat (or that it was the last). Try a value one place past `show`, a value `near` away and one beyond it, and a
  drag that passes a value without stopping (`when` is checked once, where the learner lets go).
- `{"showMe": true}` glides to `show` and meets the goal; the account says whether `when` holds there. If it does not, the goal
  cannot be met by hand: change `show` or `when`. Check every goal: `goal: 0`, `1`, `2`. A call with a goal that is met stops
  reading marks; the next goal is the next call.
- `{"adjust": 2}` and `{"activate": true}` move the handle and check it as VoiceOver does; an adjustment checks nothing, so the
  places passed on the way are not answers.
- `"early": true` makes the marks while the goal's line is said: a release is held unjudged and judged once when the line ends,
  at `{"lineEnds": true}` or after the last mark; `{"drag": {"to": 39, "hold": true}}`, `{"lineEnds": true}` and
  `{"release": true}` check a touch still held when it ends. Taps and strokes are ignored.

## taps: the size of what a learner marks

For a step the learner taps, check at the narrowest shape the document is made for that each
target, with its `pad`, is large enough to tap. In an area *w* points wide and *h* high, the
drawing is scaled by the smaller of *w* / *W* and *h* / *H*, where *W* and *H* are the layout's
`size`, so a target *d* drawing units across is *d* times that scale in points. With `show`, *w*
is 480 times the ratio when the ratio is below 1, and 480 otherwise. A shot that frames less of
the drawing enlarges it further. EXP-18 requires a piece and its margin to be at least 44
points across where the learner marks a piece. The reader makes this measurement for each act, at 800
points on the longer side of the narrowest shape and with the camera of the shot the learner acts in, and
gives a `touch` warning, with the `pad` that would be enough for a tap, when a target is under 44 points.
A stroke reaches a target grown by 4, which has no `pad` to give.

## findings: what the codes mean

One finding is one line: severity, code, JSON Pointer, `@offset` inside an expression or text,
the problem's values, a time, then the message.

| Code | Fix |
|---|---|
| `json`, `format`, `version` | The file itself; the person fixes a file that is not JSON in an editor. |
| `schema` | A missing key, wrong type, unknown verb or kind, or a bad name. |
| `unknown` | A key the format does not define (a warning); often a misspelling. |
| `ref` | A name that does not exist: a step, action, element, run, part, shot, entry, role or `vars` value (a shot's `follow`), or a mark that an action waits for and no line of its step has in a wording (the message names the wording), or that two lines have. A shot's `follow` of a value that no step playing in the shot changes is a warning: the camera follows nothing. |
| `expr` | A syntax error, unknown name or function, or a cycle; `@` gives the offset. |
| `wording` | A placeholder that cannot be filled, a typed numeral, or an unsayable number; a mark that is malformed, twice in a text, in a `visual` entry or a phrase, or in the shown text and not the spoken. A warning that a translation, form or case lacks a mark that an action waits for: the action waits for the line's end, so put the mark at the corresponding phrase. A warning that names an act's step and an `order` selection says that the selection is empty for the sample in braces, where the instruction is the same text as for a sample where it is not: give the instruction entry a case for that problem (topic `acts`). |
| `eval` | An expression failed for the problem in braces; try that problem with `show`. A warning that names two actions that wait for different marks at the same moment says that both start when the voice reaches the later mark: give the second an `at` of `end(...)` of the first. One that names a value of a number that a `set` changes (`with p at 3.5`) failed at that value during the change: make the formula sound there. One that names a step and a shot that follows a value says that the value is changed twice in the step or that the shot frames no part or region (give it a part, or remove `follow`). One that names an act says that its `need` is more than its targets, or that a `misses` selection holds a target (topic `acts`). One that names a `frame` says that two `frame`s start together or overlap, that a `frame` comes before a change the camera follows, or that a `frame` runs while the camera follows. The motion a learner may not follow is the code `motion`. One that names a plane, a group, a shot or a step of a document with `drawing.planes` (topic `camera`) says that two planes cross, that a group's members are on different planes, that a shot frames parts on several planes or on a plane other than its own, that a region lies partly behind the camera or the eye is below the ground or behind the plane the shot frames (the message says the `toward` to give it), and, as a warning, that an element in shot is behind a plane, that a text is drawn too small, that a region is foreshortened to a sliver, or that a still shows the back of a plane. |
| `camera` | A warning that an instance the camera does not dim is at the edge of the picture, or is cut by it by a sliver, in the step it names: the message gives the instance, the edge, how far it is from the edge or cut in the drawing's units, and the moment (the still, or seconds into the step). The usual causes are a shot with a `margin` of 0, a `region` that ends at the instance, or an instance placed at the edge of the drawing; give the shot a margin or a `region` that leaves room, or move the instance. An instance dimmed by the shot, or being moved by an action, is not named. |
| `touch` | A warning that a target the learner marks is too small to take, that two targets of a tap overlap, or, for a drag, that a handle is too narrow or its places of rest are too close (topic `acts`). The message gives the size in points and, for a tap, the `pad` that is enough: raise the `pad`, draw the target larger or choose a shot that frames less. Check the act with `mark` afterwards. |
| `range` | A problem outside the parameters. |
| `areas` | A warning that a declared range and a layout's `suits` disagree, that no entry names a layout, that a layout's `size` has a shape outside the range declared for it (the picture is then shown with margins there; topic `camera`), or that `suits` depends on the area's size; change the range, the layout's `suits` or its `size`, or add the missing entry. |
| `patch` | A refused patch: stale base, protected path, or an operation that failed. |
| `colour` | A warning, made in each appearance the document is made for: a colour that is hard to see (a stroke or text on the light or dark background, text on its own tint, or a colour drawn only as a fill and close to the background), two colours drawn together that may look alike to some colour-blind viewers, two names for one colour (use one), a colour of your own named in a step that also draws an operation's standard colour (topic `colour`), in `maths` a colour near an operation's, or a colour with no `cue`. The message gives the measurement and, for contrast, the nearest colour that shows. |
| `motion` | A motion a learner may not follow (topic `camera`). An error in `maths`, a warning in `open` and with no profile, where the document plays; the message says why and that `maths` refuses it. Of a `frame`: another action runs while the camera moves (the finding names each: start it at `end(...)` of the `frame`), or a wait for the voice or a mark would stop the camera part way. Of a shot that follows a value: the change is shorter than the camera's move, 0.9 s in the standard style; another action runs while it changes (named, with the `set`); the region does not grow or shrink steadily by a quarter, so frame the whole path by removing `follow`, or draw the view from the traveller (the message says whether the region keeps its size, grows and then falls back, with the values, or grows too little, with the stretch where it keeps its size); or the share of the picture does not change, so give the shot a margin (not reported where the region's size already is). A warning stays while the motion does, as an `override` warning stays while the override does. Explain it to the person once, when it first appears, with its reason and that `maths` refuses it, and do not raise it again on later edits unless the person asks or the warning changes. To record why, write it in `about`. |
| `order` | A warning that an instance outside a group overlaps, as drawn, a member of it that its own `z` would put on the other side, which the group's one layer cannot do (topic `elements`): take one of them out of the group, or change their `z`. |
| `override` | A warning that the document changes an operation's colour in `maths` (topic `colour`). It stays while the override does; it is the person's choice, made after the explanation. `open` has none. |
| `capability` | A kind, verb or key used without its capability in `requires` (`components.arithmetic`, `drawing.turn`, `drawing.follow` or `drawing.planes`), or one this studio does not draw. A step with `act`, or a shot with `follow`, whose shot is tilted or on a plane is one this studio does not draw. |

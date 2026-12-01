# The explainer document format, version 1.0

**Version 1.0 is a draft.** It will change while a player and an authoring app are built against
it. A document's meaning is fixed only from the release of this reference that declares the format
stable. Until then, a revision of this reference may change the meaning of a 1.0 document, and the
versioning rules of section 2.2 apply from that release on.

An *explainer* shows a method or an idea one step at a time, with a drawing, motion and a spoken
line, on one problem whose values it is given. This reference defines the document that holds one
explainer: what is drawn, the steps, their timing and easing, the camera, the narration in every
wording and language the document carries, and what a viewer may do on a step. It is written so
that a reader (which parses and checks a document) and a player (which plays it) can be built from
it alone.

The JSON Schema for this version is [explainer-1.0.schema.json](explainer-1.0.schema.json). Four
complete documents are in [examples/](examples/): `subtraction.explainer` (two-digit subtraction,
with a trade of a ten where one is needed), `equal-groups.explainer` (multiplication as equal
groups), `oclock-and-half-past.explainer` (setting a clock by dragging its hands) and
`compare-tape.explainer` (comparing two amounts with bars, with a What if?). Section 22 describes
these files and the script that checks them.

## Contents

1. Conventions
2. The file: identification, versioning and capabilities
3. Names
4. The top-level keys
5. The problem: `params`, `let`, `vars`, `samples` and `kind`
6. Expressions
7. Selections
8. Layouts and coordinates
9. Elements
10. Parts, shots and the camera
11. Steps
12. Actions and timing
13. The verbs
14. Narration and wording
15. Interaction
16. Style
17. Playback options
18. State, stills and what a player is given
19. The canonical form, the hash and the revision
20. Patches
21. Findings
22. Conformance, and the files beside this reference
23. Prior art

## 1. Conventions

"Must" and "must not" state requirements on a document, a reader or a player; "should" states a
recommendation. A *document* is one explainer in this format. A *reader* parses a document and
reports findings (section 21). A *player* plays a document for one problem. A *validator* is a
reader that also evaluates the document over many problems; its further checks are outside this
reference except where they are named. A *viewer* is whoever watches or acts on the explainer.

A path such as `/steps/trade/actions/travel/dur` is a JSON Pointer (RFC 6901). Times are in seconds.
Lengths are in the drawing's units (section 8).

## 2. The file: identification, versioning and capabilities

### 2.1 The file

A document is a JSON text (RFC 8259) encoded in UTF-8 without a byte order mark, whose value is an
object. Its file name ends in `.explainer`. A reader identifies a document by its content, not its
name: the object has `"format": "chalkscript-explainer"` and a `version`.

Duplicate keys in one object make the document unreadable. A reader must refuse such a document,
since JSON parsers disagree about which value wins.

### 2.2 Versioning

`version` is a string `"MAJOR.MINOR"`, such as `"1.0"`.

- A minor version adds and never changes. It may add verbs, element kinds, inputs, functions and
  optional keys. An optional key added in a minor version is one whose absence keeps the earlier
  meaning, so a player that ignores it plays the document as the earlier version defines. It may
  also add a new form of a value, which a reader that lacks it reports as the wrong type and so
  refuses the document. A key whose effect must not be lost is added with a capability instead (section 2.3). A function added
  in a minor version is not reserved as a name (section 3), so that no earlier document gains an
  error; a reader that lacks it reports an `expr` error for a call and refuses the document.
- A major version may change meaning. It comes with a converter from the previous major version.
- A reader refuses a document whose major version it does not implement.
- A reader that meets a document with a higher minor version than its own reads it, lists the
  version as a warning, and refuses only what it cannot play: a verb, element kind or input it does
  not know is an error (section 2.4).

### 2.3 Capabilities and `requires`

A *capability* is a named set of element kinds, verbs, keys and functions beyond the core.
`requires` lists the capabilities a document uses, as an array of unique names; it may be absent
or empty. A capability name is two or more lowercase dot-separated words, such as
`components.arithmetic`.

A player that does not implement every capability in `requires` must refuse the document and name
each missing capability. It must not draw an approximation. A document that uses a kind, verb, key
or function of a capability it does not list is in error.

What a player does not draw of a capability it does implement is refused in the same way, with a
`capability` finding, and a document that conforms may still ask for it. The player in this
repository reports such a refusal as a finding of the reader when the document alone shows it,
such as a role it has no ink for, so that one reading lists every one of them with the other
findings. A refusal that needs a problem's values, such as a tint of an element that repeats, is
made when the document is resolved for that problem, and lists each place that fails, not the
first only. A fault in the instances an element draws is listed before faults in the camera and
the actions, which depend on the instances.

This version defines five capabilities: `components.arithmetic` (section 9.4), `drawing.turn`
(section 9.5), which holds the key `turn` and the verb `turn`, `drawing.follow` (section 9.7),
which holds the form of `set` that changes a `vars` value, the following of it and an element's
`opacity`,
`drawing.planes` (section 9.8), which holds `planes`, an element's `plane` and a shot's `tilt`,
`plane`, `from` and `backdrop`, and `input.drag` (section 15.9), which holds the input `drag` of an
`act` and What if?'s reading of a drag from the drawing (section 15.6). A player that lacks `drawing.planes` refuses the document and does not draw its planes flat,
which would put each plane's drawing on the ground, a different drawing and not a plainer one.

*A capability that adds only an input.* `input.drag` changes what a viewer may do and nothing that is
drawn: a step with a drag, played without it, is the step as watched, which is what Show me plays
(section 15.3). It is therefore the one kind of capability that a player which reads it need not
offer. A player that reads such a capability (it reads the keys, and the reader reports the findings
of section 21 for them) but does not offer the input plays the document, plays each step that asks for
the input as it is watched, leaves What if? out, which has no watched form (section 15.6), and tells whoever plays it which capability it lacks. A player that does
not read it refuses the document, as for every other capability. A document that uses it lists it in
`requires` with `drawing.follow`, which a drag cannot work without. A player in this repository
reads `ExplainerDocument.capabilities` and, of those, offers the inputs it implements; a document's
`requiredInputs` are those of `ExplainerDocument.inputCapabilities` it lists. Later versions are expected to add capabilities for other kinds of drawing, such as
parts placed in space by their own coordinates for exploded views (the name `drawing.space` is kept for
it), and imported vector artwork with named parts.
Each will be listed in `requires` by the documents that use it, so it cannot change the meaning of
a document that does not.

### 2.4 Unknown keys and extensions

A reader lists every key that this version, the document's required capabilities and the
reader's own minor version do not define, as a warning with its path, and otherwise ignores it.
A value of the wrong type, a missing required key, an unknown verb, an unknown element kind, an
unknown input and a reference to a name that does not exist are errors. A document with an error is
not played. A reader that does not implement `input.drag` therefore reads a document that lists it
as having an error, a `capability` finding at its place in `requires` that names the capability;
what a player that reads it does and does not offer is section 2.3's.

The JSON Schema is stricter than a reader: it refuses unknown keys, so that a misspelt key is
caught when a document is written.

`extensions` holds keys a tool needs that this reference does not define. Each key is named
`vendor.feature` (a lowercase word, a dot, then letters, digits, dots or hyphens), and its value is
any JSON value. A reader does not report what is under `extensions`. A tool that edits a document
must keep every extension it does not understand unchanged. An extension must not change what a
player draws or says; anything that does is a capability.

## 3. Names

Element, step, action, part, shot, layout, parameter, `let`, `vars` and wording-section names
match `^[a-z][A-Za-z0-9]{0,47}$`. Wording entry names match
`^[a-z][A-Za-z0-9]*(\.[a-z][A-Za-z0-9]*)*$` and have at most 64 characters, such as `do.trade`.
Neither pattern contains `/` or `~`, so a JSON Pointer to any named thing needs no escaping.

There are four separate namespaces:

- **Values and elements**: `params`, `let` (including the names a layout adds), `vars` and
  `elements`. These are the names an expression can use, and they must be distinct from one
  another.
- **Parts**, named in shots only.
- **Shots**, **layouts** and **steps**, each its own map.
- **Actions**, one namespace per step (and per `each`, for the actions in its `then`).

The following are reserved and must not name a parameter, a `let`, a `vars` value, an element or a
local: `and`, `or`, `not`, `true`, `false`, the function names of section 6.4 that the first draft
of this version defined (`div`, `mod`, `min`, `max`, `abs`, `floor`, `round`, `str`, `first`,
`last`, `slice`, `whole`, `start`, `end` and `split`) and `sqrt`, `atan2`, `asin` and `acos`, and
the locals `i`, `index`, `x0`, `y0`, `left`, `taken`, `was`, `areaW` and `areaH`. The local `n` is reserved in the first
namespace; an `each` may define it (section 13.13). `sin` and `cos`, which were added after the
first draft, are not reserved: a call always names a function and a bare name never does, so an
element or a value may be named `sin`.

The names of an element's `let` (section 9.1) are locals, and must not be any other name of the
first namespace: a parameter, a `let` of the document, a `vars` value or an element. A reader that
does not know the key then reports every use of one as an unknown name, and never plays the
document with a document value of the same name.

An id is stable for the life of the thing it names. Renaming is an edit like any other; the reader
then reports every reference the rename broke.

## 4. The top-level keys

| Key | Required | Holds |
|---|---|---|
| `format` | yes | `"chalkscript-explainer"`. |
| `version` | yes | `"1.0"` (section 2.2). |
| `requires` | no | Capability names (section 2.3). |
| `profile` | no | The style profile the document is made for, by `id`; `open` when absent (section 16.5). |
| `id` | yes | The explainer's id, matching `^[a-z][a-z0-9-]{0,63}$`. |
| `title` | yes | A title, for people choosing or reviewing explainers. It is not shown by a player. |
| `about` | no | An object of information that changes nothing seen or heard, such as `licence`, `authors` (an array of strings) and `notes`. Any keys are allowed. |
| `sourceLocale` | yes | The locale the document was written in, a BCP 47 tag (section 14.7). |
| `params` | yes | The problem's values (section 5.1). |
| `let` | no | Values computed from the parameters (section 5.2). |
| `vars` | no | Values a viewer's actions may change (section 5.3). |
| `samples` | yes | The problems a reviewer is shown (section 5.4). |
| `kind` | no | Which other problems are of the same kind (section 5.5). |
| `appearances` | no | The appearances the document is made for, `light`, `dark` or both; both when absent (section 16.6). |
| `areas` | no | The shapes of drawing area the document is made for (section 8.2). |
| `layouts` | no | The drawing's size, and alternative layouts (section 8). |
| `planes` | no | Named planes in space that elements and shots may be on (section 9.8); the capability `drawing.planes`. |
| `elements` | yes | What is drawn (section 9). |
| `parts` | no | Named selections, which shots frame (section 10). |
| `shots` | no | The regions the camera frames (section 10). |
| `opening` | no | The shot before the first step. |
| `intro` | no | The lines said before the first step (section 14.8). |
| `sequence` | yes | The step names in order; at least one, each once. |
| `steps` | yes | Each step, by name (section 11). Every name in `sequence` is a step, and every step is in `sequence`. |
| `try` | no | The problem the viewer tries alone (section 15.5). |
| `whatIf` | no | A part in which the viewer drags a value toward goals (section 15.6). |
| `colours` | no | Colours the document names for itself (section 16.5). |
| `style` | no | Overrides of the standard style, and of an operation's colour in the `maths` profile (section 16). |
| `plays` | no | The wording a document suggests for each playback control (section 17). |
| `wording` | yes | Every line, by locale and wording (section 14). |
| `extensions` | no | Section 2.4. |

Steps and elements are maps keyed by name because JSON gives no meaning to the order of an
object's keys. Order, where it matters, is given by an array (`sequence`) or by a stated rule.

## 5. The problem

### 5.1 `params`

`params` maps each parameter's name to its declaration:

| `type` | Further keys | A value is |
|---|---|---|
| `int` | `min`, `max` (required) | An integer from `min` to `max` inclusive. |
| `number` | `min`, `max` (required) | A number from `min` to `max` inclusive. |
| `bool` | none | `true` or `false`. |
| `choice` | `values` (required): a non-empty array of distinct strings or numbers | One of `values`. |

`min` and `max` are numbers or expressions. A bound's expression may name other parameters and
nothing else; the parameters' bounds must not depend on one another in a cycle. A *problem* is an
object giving a value for every parameter. A player given a problem with a missing, extra,
mistyped or out-of-range value refuses it and makes no explainer.

The *problem space* of a document is every problem its parameters allow. It is enumerated in
*parameter order*: parameters sorted so that each comes after every parameter its bounds name, and
otherwise by name in Unicode code point order; each `int` from `min` up to `max`, each `bool` as
`false` then `true`, and each `choice` in the order of `values`. A `number` parameter makes the
space infinite.

### 5.2 `let`

`let` maps names to expressions computed from the parameters, from other `let` names and, with the
capability `drawing.follow`, from `vars` values. It must not be cyclic. A `let` expression must not
name an element or a local. A `let` that names no `vars` value is fixed for a problem and a layout.
One that names a `vars` value, directly or through another `let`, *follows* it (section 9.7): it
has the value its `vars` values have where it is evaluated, which is their starting values unless
a `set` is changing them. A `let` that follows is refused wherever a `vars` value is refused: in
`repeat` and `when`, in a `vars` expression, in `kind`, in a layout's `band` and in a layout's
`let`. A reader evaluates `let` values on demand and keeps each one for the `vars` values it was
evaluated at, so their order in the document does not matter.

### 5.3 `vars`

`vars` maps names to expressions that give their starting values, computed from parameters and
`let` values. A `vars` value changes when a viewer's action binds it (section 15), when a viewer
drags it (sections 15.6 and 15.9), and, with the capability `drawing.follow`, when a `set` with `value`
changes it during a step of the watched part or in What if?'s `actions` (section 9.7). The value that What if?
binds is a changing value (section 9.7), as one that a drag act changes is. Without such a `set`, every `vars`
value keeps its starting value in the watched part. A value that a `set` changes must start as a
number.

`repeat` and `when` on an element must not depend on a `vars` value, directly or through a `let`,
so the instances of every element are fixed for a problem. Other element keys may depend on `vars` values and follow them,
except those that section 9.7 lists as fixed while a value changes: a group's `members`, an
outline's `around`, an arrow's ends given as selections, parts, shots and layouts.

### 5.4 `samples`

`samples` is a non-empty array of distinct problems. They are the problems a reviewer is shown,
and the problems a validator evaluates when the problem space is too large to enumerate. A
validator reports a *step-list shape* (the list of steps a problem has, after `when`) that occurs in
the problem space and in no sample.

### 5.5 `kind`

`kind` defines, for a problem *P*, which other problems are of the same kind, and which two of them
a player uses for do it with me and for try one. It is optional; without it the player uses *P* for
both.

| Key | Holds |
|---|---|
| `search` | Parameter name to `[min, max]`, each a number or an expression of other parameters: a narrower range to search. By default each parameter's own range. |
| `same` | Expressions whose values a candidate must share with *P*. |
| `differ` | Expressions whose values a candidate must not share with *P*. |
| `near` | A parameter or `let` name to a number: the candidate's value is at most that far from *P*'s. |

`kind` may be used only when every parameter is `int`, `bool` or `choice`, and the search space
must have at most 100,000 problems.

The pick is defined so that every player makes the same one:

1. The candidates *C* are the problems of the search space, in parameter order (section 5.1), that
   are within the parameters' own ranges and satisfy `same`, `differ` and `near`.
2. If *C* is empty, both problems are *P* itself. A validator reports this.
3. Let *h* be the sum, over the parameters in parameter order with *j* counting from 0, of the
   parameter's value multiplied by the *j*-th of the weights 31, 17, 13, 11, 7, 5, 3, 2, taken
   cyclically. A `bool` counts as 0 or 1 and a `choice` as the index of its value.
4. Let *pick(k)* be the candidate at index (*h* + 97*k*) mod |*C*|.
5. The do-it-with-me problem is *pick(1)*. The try-one problem is the first *pick(k)*, for *k* from
   2 to 39, whose value for every `differ` expression differs from the do-it-with-me problem's; if
   there is none, it is *pick(1)*.

## 6. Expressions

### 6.1 Where expressions are used

Wherever this reference says a value is a number, a truth value, a selection or a time, a document
may give an *expression* instead: a JSON string in the language of this section. A plain JSON number
or boolean is also accepted where a number or truth value is expected. A JSON string is always read
as an expression in such a place; a literal string inside an expression is written in single quotes.

### 6.2 Grammar

In this grammar, quoted text is literal, `[ ]` is optional, `{ }` repeats zero or more times, and
`|` separates alternatives. Whitespace (space, tab, carriage return, line feed) may appear between
tokens and is otherwise ignored.

```
expression  = conditional ;
conditional = or [ "?" conditional ":" conditional ] ;
or          = and { "or" and } ;
and         = not { "and" not } ;
not         = "not" not | comparison ;
comparison  = sum [ ( "==" | "!=" | "<" | "<=" | ">" | ">=" ) sum ] ;
sum         = product { ( "+" | "-" ) product } ;
product     = unary { ( "*" | "/" ) unary } ;
unary       = "-" unary | postfix ;
postfix     = primary { "[" expression "]" | "." name } ;
primary     = number | string | "true" | "false" | call | name | "(" expression ")" ;
call        = name "(" [ expression { "," expression } ] ")" ;
number      = digit { digit } [ "." digit { digit } ] ;
string      = "'" { any character except "'" } "'" ;
name        = letter { letter | digit } ;
```

`letter` is an ASCII letter and `digit` an ASCII digit. A keyword (`and`, `or`, `not`, `true`,
`false`) is never a name. Precedence therefore runs, from loosest to tightest: the conditional
(which groups to the right), `or`, `and`, `not`, a comparison (which does not chain: `a < b < c` is
a syntax error), `+` and `-`, `*` and `/`, unary minus, then indexing and member access.

An expression has at most 256 nodes and is nested at most 24 deep. A node is a literal, a name, an
operator applied to its operands, a call, an index or a member access; the root is at depth 1.

### 6.3 Values and operators

A value is a number (an IEEE 754 double), a truth value, a string, a selection (section 7) or, in
`components.arithmetic`, a placement (section 9.4). There is no conversion between them.

| Operator | Operands | Result |
|---|---|---|
| `+` `-` `*` | numbers | A number. `+` on two selections is section 7's concatenation. |
| `/` | numbers | A number. Division by zero is an error. |
| unary `-` | a number | A number. |
| `==` `!=` | two values of the same type, not selections | A truth value. Numbers compare exactly. |
| `<` `<=` `>` `>=` | numbers | A truth value. |
| `and` `or` | truth values | A truth value. The right operand is evaluated only when the left does not decide the result. |
| `not` | a truth value | A truth value. |
| `c ? x : y` | `c` a truth value | `x` or `y`; only the chosen one is evaluated. |
| `s[k]` | `s` the name of an element with `repeat`, or a selection of one family; `k` an integer | Section 7. |
| `s.m` | a selection | Section 7: a selection of a run or a cross-out, or, when `s` selects one instance of an element whose `let` has the name `m`, that instance's value of `m`, which has the type that value has. |

The short-circuit rules are part of the language: `dT > 1 ? room / (dT - 1) : 40` is valid when
`dT` is 1.

### 6.4 Functions

| Function | Result |
|---|---|
| `div(a, b)` | ⌊*a* / *b*⌋. Error if *b* is 0. |
| `mod(a, b)` | *a* − *b*·⌊*a* / *b*⌋, which has the sign of *b*. Error if *b* is 0. |
| `min(a, b, ...)`, `max(a, b, ...)` | The least or greatest of two or more numbers. |
| `abs(a)` | The absolute value. |
| `floor(a)` | ⌊*a*⌋. |
| `round(a)` | The nearest integer; a half rounds away from zero. |
| `str(a)` | An integer's decimal digits, with `-` if it is negative; a string unchanged. Error for any other value. |
| `first(n, s)`, `last(n, s)`, `slice(s, start, n)` | Section 7. |
| `whole(s)` | Section 7. |
| `start(a)`, `end(a)` | Times; section 12.3. |
| `split(s)` | A placement, in `components.arithmetic` (section 9.4). |
| `sin(a)`, `cos(a)` | The sine and cosine of the angle *a*, in degrees. The angle is reduced modulo 360 first, and the result is exactly 0, 0.5, −0.5, 1 or −1 at the multiples of 30 and 90 where that is the true value, so that `sin(30) == 0.5` and `floor` and `round` of such a result are never a unit out. Elsewhere a player may use its own library, and two players may differ in the last place. |
| `sqrt(a)` | The square root of *a*. Error if *a* is negative. |
| `atan2(x, y)` | The angle in degrees, clockwise from twelve o'clock, of the direction (*x*, *y*), with *y* increasing upward, as `sin` and `cos` take it: *x* is the part of the direction along `sin` and *y* the part along `cos`, so that `sin(atan2(x, y))` has the sign of *x* and `cos(atan2(x, y))` that of *y*. `atan2(1, 1)` is 45, `atan2(0, 1)` is 0, `atan2(1, 0)` is 90 and `atan2(0, -1)` is 180. The angle is from −180 (exclusive) to 180. Error if *x* and *y* are both 0. It is exact where *x* and *y* are equal in size or one is 0, and elsewhere a player may differ in the last place. |
| `asin(a)`, `acos(a)` | The angle in degrees whose sine, or cosine, is *a*: from −90 to 90 for `asin` and from 0 to 180 for `acos`. Error if *a* is below −1 or above 1. Exactly 0, ±30 and ±90 for `asin` of 0, ±0.5 and ±1, and exactly 90, 60, 120, 0 and 180 for `acos` of 0, 0.5, −0.5, 1 and −1; elsewhere a player may differ in the last place. |

A call with the wrong number or types of arguments is an error.

A point at angle *a*, clockwise from twelve o'clock, and distance *r* from (*cx*, *cy*), with *y*
increasing downward, is `[cx + r * sin(a), cy - r * cos(a)]`.

The angle at which to point from (*x*₁, *y*₁) at (*x*₂, *y*₂), clockwise from twelve o'clock with *y*
increasing downward, is `atan2(x2 - x1, y1 - y2)`: the first argument is the distance to the right
and the second the distance upward, the negative of the drawing's *y*. The distance is
`sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))`.

### 6.5 Names and scope

A name in an expression is resolved, innermost first, in: the locals of where it is evaluated (the
table below); then the parameters, `let` values (with the layout's replacements, section 8),
`vars` values and elements of the document. A name found in none is an error.

| Local | In scope |
|---|---|
| `i` | In the keys of an element with `repeat`, other than `repeat` and `when`, and in the entries its text and runs show (section 14.3): the instance's index, from 0. In an action's per-instance keys, `rise`, `grow`, `to` and `via`: the instance's position in the action's selection, from 0. In an `each`: the position of the current instance in the target; in do it with me, the number of targets taken before it (section 15.3). |
| `index` | In an `each`'s `gap`, `let` and `then` actions and their lines: the index of the current instance in its element (section 7), from 0, as `ring[k]` names it; 0 for an element without `repeat`; for a run or a cross-out, the index of the instance it belongs to. |
| the names of an element's `let`, such as `k` | In that element's keys other than `repeat` and `when`, which fix how many instances there are, and in the entries its text and runs show. Their expressions may name `i`, when the element has `repeat`, and one another. Another element's `let` value is taken as `s.m` (section 7). |
| the names of an `each`'s `let`, such as `n` | In that `each`'s `gap` and in its `then` actions and their lines. |
| `x0`, `y0` | In a `move`'s `via`: the instance's position as the move begins (section 13.6). |
| `n` | In a `forms` entry and in a phrase entry: the value it is filled with (section 14.3). |
| `left` | In a `tooMany` miss line: how many right marks the step still needs. |
| `taken` | In a `slip` line: how many targets the stroke takes, its slip left out (section 15.3). |
| `areaW`, `areaH` | In a layout's `suits` and `size`: the width and height of the area the layout is chosen for (section 8.2). |

### 6.6 Evaluation and errors

Expressions have no side effects and no loops, and a document defines no functions, so every
evaluation ends. A reader parses every expression and reports a syntax error, an unknown name, an
unknown function, a wrong number of arguments and a cycle among `let` values (and among the
values of elements' `let` that name one another, section 7), each with the
character offset at which it was found (section 21).

Evaluation for a problem can fail: division by zero, an index outside a family, a selection
function asked for more instances than there are, an operand of the wrong type, a result that is
not finite, or `start()` or `end()` of an action that does not run. Each is an error naming the
problem's values; a value never silently becomes 0. A document is *sound* for a problem when
nothing evaluated for that problem fails. A player refuses a problem for which the document is not
sound.

Where a `set` changes a `vars` value over a step (section 9.7), the document is sound for a problem
when nothing fails at the values the change is checked at: the starting value and 32 equal
intervals to the end, which is 33 values, with every other value as it is then. A failure at one of
them is an `eval` finding that names the value it happened at. A player that meets a failure at
another value draws the instance as it was at the last value at which it could be evaluated, or as
it is before the first step if there was none. A validator may check more densely and warn.

## 7. Selections

A *selection* is an ordered list of distinct *instances*. An element without `repeat` has one
instance, or none when its `when` is false; an element with `repeat` has as many as its `repeat`
gives, indexed from 0. A selection may also hold *sub-parts*: the runs of a text element and the
cross-out of a piece.

| Written | Selects |
|---|---|
| `ten` | Every instance of the element `ten`, in index order. |
| `ten[k]` | The instance of `ten` with index *k*; an error if there is none. |
| `equation.ans` | The run `ans` of the text element `equation` (section 9.2). |
| `ten[k].cross` | The cross-out of that instance (section 9.4). `ten.cross` selects the cross-out of every instance. |
| `orbDark[k].mx` | Not a selection: the value of the name `mx` of the `let` of that instance of `orbDark` (section 9.1), computed for it. |
| `s + t` | The instances of `s`, then those of `t` that are not already in `s`. |
| `first(n, s)`, `last(n, s)` | The first or last *n* of `s`, in their order in `s`. An error if *n* is negative or more than `s` holds. |
| `slice(s, start, n)` | The *n* instances of `s` from position *start*. An error if they are not all in `s`. |
| `whole(s)` | The instances of `s` that are *whole*: not crossed out by `cross` and not faded to a ghost (section 13.2). |

The name of a group (section 9.6) selects its instances, and not the members they hold.

*A value of another instance.* In an expression, `s.m`, where `s` selects exactly one instance of an
element whose `let` defines `m`, is that instance's value of `m` (section 9.1), and has the type that
value has. It is how elements that are drawn for one thing, such as the three parts of a Moon, name
one value and keep it in one place. The rules are these.

- `s` selecting more than one instance is an `eval` error, and so is an index outside the
  element's instances, as `s[k]` is anywhere (`orbDark[8]` of eight Moons).
- A name that is both a name of the element's `let` and a run of the same text element (a placeholder
  of its entry, section 9.2) is an `expr` error where it is taken as `s.m`, since it could mean either.
- The values of elements' `let` that name one another through `s.m` must not be cyclic, as the
  values of the document's `let` must not (section 5.2). A cycle, including one through a name of an
  element's own `let`, is an `expr` error that names the values in it; an evaluation that meets one reports an `eval` error that names the value, and does not loop.
- An instance whose `let` value names a `vars` value that a `set` changes, directly or through
  another `let`, follows it, and so does an instance whose key names that `let` value as `s.m`
  (section 9.7). Such an `s.m` is refused where a `vars` value that a `set` changes is.

An action's selection is evaluated once, as its step begins, against the state the step begins in
(section 18). This is what lets one step serve both a watched playback and one in which the viewer
chose which piece to act on: `last(bT, whole(ten))` names the tens still standing, whichever were
crossed out before. It sees each `vars` value as it is when the step begins, including one that an earlier step's
`set` changed (section 9.7).

## 8. Layouts and coordinates

### 8.1 Coordinates and layouts

A drawing has its own units. The origin is the top-left corner, *x* increases to the right and *y*
downward. A player scales the drawing to fit the area it is given, keeping its shape, and centres
it; it never crops or stretches it.

With the capability `drawing.planes` (section 9.8) the drawing lies on the *ground* of a space with
the same units: *x* to the right and *y* down the page, and a *height* above the ground toward a
camera that looks straight down. That frame is left-handed as it is seen, so a model in a
right-handed frame must be mapped onto it. No key of an element is a height; `z` is draw order, and
the height of a plane is its own key `height`. Every direction is in degrees clockwise from twelve, as
`up` and `turn` count them, so 0 is toward the top of the drawing and 90 toward its right.

`layouts` maps layout names to layouts. The layout `stage` is the default and has a `size` of
`[1000, 540]` unless it gives another. Each other layout has:

| Key | Holds |
|---|---|
| `suits` | A truth value of `areaW` and `areaH`: whether it suits a drawing area of that size, in points. Required. |
| `size` | `[width, height]`, numbers or expressions of `areaW`, `areaH` and the document's values. Required. |
| `camera` | `true` if the drawing is seen through the camera in this layout (section 10). By default `false`; `stage` may also set it. |
| `band` | The height at the top of the drawing kept for fixed elements when the camera is on (section 10.3). By default 0. |
| `let` | Values that replace, or add to, the document's `let` in this layout. |

Given the area of section 8.2, a player uses the first layout other than `stage`, by name in code point
order, whose `suits` is true, and otherwise `stage`. A name a layout adds to `let` exists only in
that layout, and may be named only by that layout's own `let` values; every other name a layout
gives must already be in `let`.

### 8.2 The areas a document is made for

`areas` lists the shapes of drawing area the document is made for, and the layout it is drawn in
at each. Each entry has `layout`, the name of a layout or `stage`, and `ratio`, `[min, max]`: the
least and greatest ratio of the area's width to its height, numbers with 0 < `min` <= `max`. The
*declared shapes* are the ratios inside any entry's range, ends included. Ranges may meet at an
end and may leave gaps; an entry whose `min` equals its `max` declares one shape. `areas` is
optional; when present it has at least one entry. A document without it declares nothing, and a
player lays it out for the area it is given, as section 8.1 says.

Given a drawing area *w* by *h*, a player finds the area it lays the document out for. Without
`areas`, it is *w* by *h*. With `areas`, if *r* = *w* / *h* is a declared shape, it is *w* by *h*.
Otherwise let *r'* be the declared shape nearest *r*, by |ln *r* - ln *r'*|, taking the greater
when two are equally near; the area is the largest of ratio *r'* inside *w* by *h*, which is
(*h* * *r'*, *h*) when *r'* < *r* and (*w*, *w* / *r'*) otherwise, centred in the area the player
was given. The layout is then chosen for that area as section 8.1 says, and `areaW` and `areaH`
are its width and height. A player that lays the document out for an area other than the one it
was given says so to whoever gave it the area (section 18).

At every declared shape, the layout section 8.1 chooses should be the one the entry names. A
reader checks this (section 21, `areas`).

A layout's `size` is the shape of its picture (section 10.3), which a player scales to fit the
area, with margins where the two shapes differ. Each entry's range should therefore contain the
ratio of its layout's `size`. A reader evaluates the `size` at the two ends of the range and at
seven ratios between them, evenly spaced in the logarithm of the ratio, and accepts a ratio within
one in a hundred of the range, since a `size` worked out from the area is rounded.

## 9. Elements

### 9.1 Keys every element may have

| Key | Holds |
|---|---|
| `kind` | The element kind: a core kind (section 9.2 and 9.3) or one from a required capability. Required. |
| `repeat` | An integer from 0 to 1,000: how many instances. Without it, the element has one instance. |
| `when` | A truth value: whether the element exists for this problem. By default `true`. |
| `z` | Draw order; lower is drawn first. By default 0, except for a group that gives none (section 9.6). Ties are drawn in the order of element names by code point, then by instance index, so every player draws the same. It orders the elements of one plane and is not a height (section 9.8). |
| `fixed` | `true` if the element is drawn outside the camera and never dimmed (section 10.3). By default `false`. |
| `plane` | The name of the plane the element lies on, or `ground` (section 9.8). By default the ground. A fixed element has none. The capability `drawing.planes`. |
| `start` | The starting `opacity` (0 to 1, by default 1) and, for a stroked kind, the starting `progress` (0 to 1, by default 1) of every instance. |
| `opacity` | A number from 0 to 1, by default 1: the strength the element is drawn at. The opacity the verbs give an instance (its `start`, `appear`, `fade` and `cross`) is drawn multiplied by it, and so is its cross-out; a group's multiplies its layer and so every member. A piece's must not be below 0.28, the ghost (section 13.2). A fixed number outside 0 to 1 is a `schema` error and an evaluated one an `eval` error. The capability `drawing.follow` (section 9.7), whether or not it names a changing value. |
| `pivot` | On a line, arrow, shape or group: the point `[x, y]` that each instance grows and pulses about (sections 13.1 and 13.11), and turns about (section 9.5), at its place. By default its reference point; a group's by default is its middle. A `pivot` on any other kind is a `schema` error. It is part of the core: a player that ignored it would grow and pulse about the middle of the bounds, which is the same picture at the end of every step. |
| `let` | An object of names to expressions, evaluated for each instance, each after the values it names, with `i` (when the element has `repeat`) and the document's values in scope. The names are locals of the element's other keys except `repeat` and `when`, and of the entries its text and runs show (section 6.5), and must not be any other name of the first namespace (section 3). For example, `"repeat": 12, "let": {"k": "i + 1"}` with the entry `{k}` shows the numerals 1 to 12. A value computed from a `vars` value that a `set` changes may be given here, when it is for one element, or in the document's `let` (section 5.2), when more than one element names it. A value that other elements of the same thing need is written in one element's `let` and taken by the others as `s.m` (section 7). |

Which keys follow a `vars` value that a `set` changes (section 9.7): the geometry keys (`at`, `from`,
`to`, `y`, `rect`, `ellipse`, `corner`, `points` with the numbers of its arcs, `pad`), `width`, a
text's `size`, `turn`, `pivot`, `z`, `opacity`, the element's `let`, and the entries a text shows. `start`, which is
evaluated once with the starting values, does not follow. `repeat`, `when` and a group's
`members` must not name such a value, or a `let` that follows one. A following instance's place, bounds and reference point are
those its keys give at each moment; what a verb has done to it (an offset, a scale, an opacity) is
kept as an offset from them.

Colours are given only as *roles* (section 16.1) or as the document's own named colours (section 16.5), never as colour values.

Each instance has a *place* (where its geometry puts it) and a *position*, which is its place unless a
verb has moved it. Its position is a reference point: the top-left corner of its `rect`, its `at`,
the `from` of a line or arrow, the first point of a shape's `points`, which for an arc entry that
comes first is the arc's start, or the middle of a group's bounds (section 9.6); moving an instance
moves its whole geometry with that point, and `move`'s `to` (section 13.6) places it.

The *bounds* of an instance, used by `around`, parts, shots, the camera, tags, an arrow to it and
the reading of marks, are: its `rect`; the box round the points of a line, arrow or shape, which for an arc entry is the box round its curve, including the
extreme points it passes and not its ends only; and for
a text element, the box its line of text fills as drawn: the line of the text it shows before the
first step, with its lower edge (for the `vanchor` `baseline`) or its middle (for `middle`) at `at`
and its left edge, middle or right edge there for the `anchor` `start`, `middle` or `end`. A text element that shows nothing before the first step has
bounds of no size at `at`. The box is measured in the player's faces, so two players may differ in
it by a little. The bounds of a line, arrow or shape that is turned (section 9.5) are the box round
its turned geometry, and those of a group are the box round its members' bounds (section 9.6).

### 9.2 Text

| Key | Holds |
|---|---|
| `at` | `[x, y]`: the anchor, on the text's baseline, or at the vertical middle of its box with `vanchor`. Required. |
| `text` | The wording entry shown. Without it the element shows nothing until a verb gives it text. |
| `runs` | Run name to `{ink, text}`: properties of the runs named below. |
| `style` | `equation`, `total`, `label`, `note` or `body`. By default `body`. |
| `ink` | The role the text is drawn in, replacing the style's. |
| `size` | The type size in drawing units, replacing the style's. |
| `anchor` | `start`, `middle` or `end`: which point of the line `at` is, across, replacing the style's. |
| `vanchor` | `baseline` or `middle`: which point of the line `at` is, up and down. `baseline`, by default, puts the lower edge of the text's box at `at`; `middle` puts the middle of that box there, so that `at` is the centre of a numeral set on a point. It applies to every style, with every `anchor`. |

| Style | Size | Anchor | Role |
|---|---|---|---|
| `equation` | 44 | middle | `text` |
| `total` | 54 | middle | `result` |
| `label` | 18 | start | `muted` |
| `note` | 22 | middle | `muted` |
| `body` | 26 | middle | `text` |

**Runs.** Every placeholder in the entry a text element shows (section 14.2) is a *run*, named by
the placeholder's name, or by the phrase entry's name for a phrase placeholder. A run can be the
target of `tint`, `appear`, `set` and `fade`, as `equation.bO`. A run listed in `runs` may give
`ink`, the role its text is drawn in, and `text`, an entry whose text fills the placeholder in place
of a value. Such a placeholder need not be a name in scope: in `"{a} − {b} = {ans}"`, `ans` is
filled from the run's `text`.

### 9.3 Lines, arrows, outlines and shapes

These are the *stroked* kinds: their `progress` is how much of the stroke is drawn, from its start.

| Kind | Keys |
|---|---|
| `line` | `from` and `to`, points (required); `style`: `rule` (solid, by default) or `divider` (dashed); `ink`, by default `pencil` for a rule and `line` for a divider; `width`. |
| `arrow` | `from` and `to`, each a point or a selection of exactly one instance; `y`, a number; `ink`, required; `width`. The head is drawn at `to` once `progress` is 1. |
| `outline` | `rect` (`[x, y, width, height]`) or `around` (a selection), one of them required; `pad`; `style`: `box`, `ring`, `hint` or `target`, required; `ink`; `width`. |
| `shape` | One of `rect` (with `corner`, a radius), `ellipse` (a rectangle it fills) or `points` (an array of points and arcs, with `closed`, by default `false`); `fill`, a role for the inside; `ink`, a role for the stroke. At least one of `fill` and `ink`; `width`. |

An arrow between two points is straight. The head points along the arrow's last segment, in the direction
the arrow travels there; a last segment of no length gives way to the nearest earlier one that has length,
and an arrow with none has a head that points down. An arrow from or to a selection starts or ends 8 units
above the middle of the top edge of the instance's bounds. With `y`, the arrow runs vertically to
height `y`, across, and vertically down to its end, as an arrow over the top of a drawing does.

An outline's `around` is the box round the bounds of the selected instances at their places, grown
by `pad` on every side; `pad` is by default 12 for `hint` and 0 otherwise. A text element is
enclosed as it is drawn, since its bounds are the box of its text (section 9.1). An outline with `around`
selecting nothing has no instance. A repeated outline's `around` is evaluated for each instance with
its `i`, as `"around": "nums[i]"` rings each of `nums` in turn; one of its instances that selects
nothing is not drawn, and the element has no instance when none of them selects anything. The
outline styles are:

| Style | Drawn as | Role |
|---|---|---|
| `box` | A solid rounded rectangle (corner 16). | `ink`, required. |
| `ring` | A solid rounded rectangle (corner 16), round a group. | `ink`, required. |
| `hint` | A dashed loop (corner 18), at 0.8 opacity, pointing at what a step looks at. | `muted`. |
| `target` | A dashed box where an answer is to be written. | `result`. |

**Arcs.** An entry of a shape's `points` may be an arc in place of a point:

```json
{ "arc": [cx, cy, r], "from": a, "to": b }
{ "arc": [cx, cy, rx, ry], "from": a, "to": b }
```

The entry is the curve through the points `[cx + rx * sin t, cy - ry * cos t]` for *t* from `from` to
`to`, in degrees clockwise from twelve as in section 6.4, with `ry` equal to `rx` when only `r` is
given. The direction is given by the numbers, as for `turn`: from 0 to 180 is the right half of a
circle, clockwise, and from 270 to -90 is a whole circle anticlockwise from nine o'clock. The values
are numbers or expressions, with the element's `let` names in scope. An arc entry has no key other
than `arc`, `from` and `to`, and each is required; an entry with another key, or with an `arc` of
other than three or four numbers, is a `schema` error. The sweep, `to` less `from`, is at most 360 in
magnitude; one that is more is an `eval` error. A radius may be any number: a negative one mirrors
the arc on its axis, and 0 flattens it to a straight line, so that one formula can draw the edge of
a lit part of a sphere for every phase.

The entries and points make one outline in order. An arc is joined to the entry before it by a
straight line from that entry's last point to the arc's start; `closed` closes the outline by a
straight line from its last point to its first. `draw` draws the stroke from the start of the
outline along each entry in its direction. A player may draw an arc as Bézier curves, or as lines,
within a tenth of a unit of the curve. With `drawing.turn`, an outline with arcs turns as its
points do (section 9.5).

An `ellipse`'s stroke starts at its rightmost point, three o'clock, and runs clockwise, so a `draw`
of an `ellipse` is drawn from there. To start a circle elsewhere, or to draw it the other way, draw
it as an arc.

**Width.** A line, arrow, outline or shape may have `width`: the width of its stroke, in drawing
units, a number above 0 or an expression that gives one. A `width` that is a number not above 0, or
is not a number or an expression, is a `schema` error; an expression that gives a number not above 0
for a problem is an `eval` error. The stroke is drawn at that width for every `style` of an outline, a
hint and a target included, and for a line of either style, and keeps its dash. The width is in the drawing's
units, so it is scaled with the drawing, as the geometry is, and a `grow` or `pulse` scales it with
the rest. A `width` on a shape with no `ink` has nothing to draw. Without `width` a stroke is
drawn at the renderer's own width.

A stroke with a `width` has round ends and round joins. An arrow's head is stroked at the arrow's width. Above a
width of 2.4, the reference renderer's own, the head is enlarged in proportion to the width: its 16
units across and 10 back from its tip are multiplied by the width over 2.4, and its tip stays at the
end of the arrow. At a width of 2.4 or less, and with no `width`, the head is the renderer's own.

Stroke widths, dash lengths and corner radii other than those stated are the renderer's; the
reference renderer's values are a stroke of 2.4 units, a cross-out of 3, a divider of 2 dashed 4 on
7, and a hint dashed 3 on 6.

### 9.4 The capability `components.arithmetic`

This capability adds four kinds of *piece*, one placement function and the operation roles
`subtract`, `trade`, `add`, `multiply` and `divide` of the standard style (section 16.1). The role
`result` is part of the core, since outlines, tags and text styles use it.

| Kind | Drawn as |
|---|---|
| `ten` | A tall rectangle, as a ten is drawn on a worksheet. |
| `one` | A small square. |
| `stick` | A ten drawn as a stick: a line down the middle of its `rect`, stopping 6 units short of each end. |
| `circle` | A one drawn as a circle inside its `rect`. |

A piece has `rect` (required) and `look`: `pencil` (the default: drawn in `pencil`), `traded` (in
the `trade` role's ink, as a piece that came from a traded ten) or `counted` (in the `result` role,
keeping a pale fill so that what has been counted stays visible).

Every piece instance has a sub-part, its *cross-out* (`.cross`): a line from 8 units left of and
below its `rect`'s lower-left corner to 8 units right of and above its upper-right corner (5 units
for `one` and `circle`), drawn in the `subtract` role. It has its own `progress` (starting at 0) and
`opacity`.

`split(s)` is a *placement*, used only as the value of `appear`'s `place`. `s` must select one
`ten` or `stick`, with `rect` [*x*, *y*, *w*, *h*]; the action's targets must be exactly ten `one`
instances; the *k*-th is placed at (*x* + 1, *y* + *k*·*h*/10 + 1).

A piece must never be faded below a ghost (section 13.2). A piece is a quantity, and a quantity is
never erased.

### 9.5 The capability `drawing.turn`

This capability adds the key `turn` to lines, arrows, shapes and groups, and the verb `turn`
(section 13.14). It is a capability because a player that ignored the key would draw every turned
instance at its unturned angle, which is a different drawing and not a plainer one. Text elements,
outlines and pieces do not turn: a numeral stays upright, and a piece's drawing is fixed (section
9.4). A `turn` or `pivot` on one of them is a `schema` error, and a group with one of them as a
member cannot be turned (section 9.6). The key `pivot` (section 9.1) is part of the core and needs
no capability.

| Key | On | Holds |
|---|---|---|
| `turn` | `line`, `arrow`, `shape`, `group` | The angle, in degrees clockwise, at which each instance is drawn about its pivot, at its place. A number or an expression, with `i` and the element's `let` in scope. By default 0. |

The pivot is the instance's `pivot` (section 9.1). By default it is the instance's reference point:
the `from` of a line or arrow, the first of a shape's `points`, the top-left corner of a shape's
`rect` or `ellipse`, or the middle of a group's bounds.

The geometry is given as it is at an angle of 0, and `turn` carries it to its angle. A hand that
points at twelve is drawn pointing at twelve, and is turned to the time. An arrow's head follows
the turned path: it points along the arrow's last segment as turned. An angle is not limited to one turn: 390
is drawn as 30, and a turn from 0 to 390 makes a whole turn and 30 more (section 13.14).

An instance's pivot moves with it: after `move`, it is turned, grown and pulsed about its moved
pivot. An instance that has a `pivot` grows and pulses about it (sections 13.1 and 13.11), so that
a filled hand comes out of its hub. One without a `pivot` grows and pulses about the middle of its
bounds, as every other instance does.

The *bounds* of a turned instance (section 9.1), which `around`, parts, the camera's extent and
shots use, are the box round its geometry turned about its pivot, at its place: round the turned
points of a line, arrow or shape with `points`, and the turned curve of each arc; round the four turned corners of a `rect`; and
round the turned ellipse of an `ellipse`. The angle is the instance's place's angle (section
13.14): its `turn` until a step has left another. A `turn` or `pivot` that names a `vars` value that a
`set` changes (section 9.7) follows it, and an instance whose angle follows one is not the target of
the verb `turn`.

### 9.6 Groups

The element kind `group` draws other elements' instances as one layer, so that they appear, fade,
move, grow, pulse and (with `drawing.turn`) turn as one thing, and a part that fades does not show
its lower shapes through its upper ones.

| Key | Holds |
|---|---|
| `members` | A selection of whole instances of other elements, which are not groups, runs, cross-outs or `fixed`. Required. It is evaluated once for the problem, as an element's instances are, with `i` and the group's `let` in scope; it must not use `whole`, which depends on the state. A selection that is empty for the problem is an `eval` error. |
| `repeat`, `when`, `z`, `fixed`, `plane`, `let`, `opacity` | As for every element (section 9.1). |
| `start` | The starting `opacity` only. |
| `pivot`, `turn` | As in sections 9.1 and 9.5. |

- **Drawing.** A group instance is drawn as one layer at its own `z`, with its members inside it in
  their own `z` order, and they are not drawn outside it. A group that gives no `z` is drawn at the
  highest `z` of its members, so that an instance outside it whose `z` is below that of a member it
  overlaps is drawn below the group and so below that member, as its `z` asks. A group that gives a
  `z`, including 0, is drawn at that. The layer has the group's opacity (its state's, times its
  `opacity` key) and transform; each member keeps its own state (opacity, progress, position, turn) inside it. A
  member's opacity is multiplied by the group's, so that a member that starts at opacity 0 and that
  no action shows stays hidden when its group is shown: hide the group, not its members, when they
  appear together. Where members overlap and the layer is part-transparent, the picture is the upper
  member's colour at the layer's strength and the lower member does not show through. A group with
  no instance, because its `when` is false, leaves its members to be drawn on their own, each at its own `z`.
- **Order against the instances outside.** One layer is drawn wholly above or wholly below any
  instance outside the group, so no `z` of the group can keep a member's order against an outside
  instance whose own `z` lies between the members'. An instance outside every group, on the group's
  plane, that overlaps a member as drawn, where its own `z` and the group's layer put it on opposite
  sides of that member, is an `order` warning (section 21) that names the instance, the member and the
  group. Overlap is judged on what is drawn and not on the boxes round it: the area a shape fills, the
  stroke of a line, arrow, outline or shape, the rectangle of a piece, and the box a text is set in. It
  is judged at the picture before the first step, at each step's still and at the checked values of
  each change (section 9.7); each combination of group, member element and outside element is reported once. The remedy is to take
  one of the two out of the group, or to change their `z`. Planes are drawn from farthest to nearest
  whatever a group's layer is (section 9.8): the rule is about instances on one plane, and an instance
  on another is ordered by its plane.
- **Reference point and bounds.** A group has no geometry of its own. Its bounds are the box round
  its members' bounds at their places, and its reference point, which `move`'s `to` places, is the
  middle of those bounds. It grows and pulses about that middle, or about its `pivot`. Turned, its
  bounds are the box round its members' bounds turned about its pivot.
- **Membership.** An instance is a member of at most one group; a second is an `eval` error that
  names both groups. Groups do not nest. A group's members lie on the group's plane (section 9.8); a
  member on another plane is an `eval` error that names it and both planes.
- **Verbs.** `appear`, `fade`, `move`, `gather`, `pulse`, `tag` and, with `drawing.turn`, `turn` take
  a group as a target; `draw`, `cross`, `tint`, `look` and `set` do not. A member can still be the
  target of any verb on its own. A group with a text element, an outline or a piece as a member
  cannot be turned, by the key or the verb: an `eval` error that names the member.
- **A tag** over a group is centred on the group's bounds. A label does not belong in a group that
  travels, since a label never travels (EXP-11).
- **Following.** A group with a member that follows a changing value (section 9.7) follows it: its
  bounds and reference point are those of its members at each moment. The way to move or turn such
  an instance is to put it in a group and move or turn the group.

### 9.7 The capability `drawing.follow`

This capability adds the form of `set` that changes a `vars` value over a step (section 13.9), and
the following of that value by the instances whose keys name it, and an element's `opacity`. It is
a capability because a player that ignored it would draw every such value at its starting value
throughout, and every instance with an `opacity` at full strength, which is a different drawing and
not a plainer one.

A document lists `drawing.follow` in `requires` when any of its steps or What if?'s `actions` has a `set` with `value`, when a drag act or `whatIf` binds a value, when a `let` of the document names a `vars` value, or when an element gives `opacity`. The
`vars` value must start as a number. It is changed only in the watched part, in What if?'s `actions`
(section 15.6), and by a drag in do it with me (section 15.9) and in What if? (section 15.6): a `set` with
`value` in `why` or in an `act`'s `then` is a `schema` error. A value that a drag changes, and the value
that What if? binds, are changing values for what follows in this section, as one that a `set` changes is:
the keys that must not name it, the instances that follow it and the `order` warnings, and a text that
names one is filled at each value it takes.

*Which instances follow.* An instance follows a value when any of its keys that section 9.1 lists
as following names it, directly or through a `let` of the document or of its element, or through another instance's `let` value taken as `s.m` (section 7); when it is a group with a member that
follows; and when it is an arrow with an end that selects, or an outline whose `around` selects, an
instance that follows. A player draws a following instance, at each moment of a step, with the
values the step's `set`s give then. A text that shows a following value is filled at each moment
(section 14.3), so it shows `round(...)` or `floor(...)` of a number that is not an integer.

*Which keys must not name a changing value.* `repeat` and `when`; a group's `members`; an
outline's `around`; an arrow's end given as a selection; a part; a shot's keys; and a layout's keys.
The instances that exist and what a selection selects are fixed for a problem,
and the camera moves only between steps, or follows a value by a shot's `follow` (section 10.4); the bounds of what is selected may follow. Naming
one, directly or through a `let` of the document or of an element, or through another instance's `let` value taken as `s.m`, is an `expr` error. A step's own keys and an action's
keys (`when`, `at`, `dur`, `target`, `to` and the rest) may name the value, and are evaluated as the
step begins with the value then. Colour does not follow: it is given by roles.

*Opacity that follows a value.* An element's `opacity` (section 9.1) may name a changing value,
directly or through a `let`, and then follows it: a player draws the instance, at each moment, at the
opacity its state gives times the `opacity` the values give then. The verbs that change opacity
(`appear`, `fade`, `cross`) are not refused on such an instance; they change its state, and the two
are multiplied, so that an instance hidden by `start` still appears, and is then drawn at the
strength its value gives. The camera's dimming is applied after both. An `opacity` outside 0 to 1 at
a checked value is an `eval` error that names the value. An instance drawn at opacity 0 at a moment
draws nothing then: the edge warning, which judges instances at least 5 percent opaque (section
10.3), and the `order` warnings, which judge overlap on what is drawn, do not name it at that moment.
Parts, shots and framing take its bounds whatever its opacity, as for an instance hidden by `start`.
For example, a Sun at angle `s` on a panel that faces 225 is hidden while it is behind the viewer, and
fades over the last 20 degrees before it goes: `"opacity": "min(1, max(0, 3 * cos(s - 225)))"`.

*Draw order that follows a value.* An element's `z`, a group's among them, may name a changing value,
directly or through a `let`, and then follows it. A `z` that names one, in a document whose `requires`
does not list `drawing.follow`, is a `capability` error (section 21). A player finds the draw order at
each moment from the `z` the values give then, by the rule of section 9.1: lower first, ties by element
name and then by index. A group that gives no `z` is drawn at the highest `z` of its members at that
moment (section 9.6), and its members are ordered among themselves by their own. `z` orders what is on
one plane and stays draw order, never a height: it does not order planes, which section 9.8 draws from
farthest to nearest, and it does not move an element from its plane. A document whose `z` are all fixed
is drawn as sections 9.1 and 9.6 give, with no order found at each moment.

An `order` warning (section 21) names two instances that overlap as drawn, at either of two
consecutive checked values of a change, and that change places in the draw order between them, so that
the picture jumps from one order to the other. Overlap is judged on what is drawn, as in section 9.6.
The instances compared are two outside every group, or two members of one group, since a group is
ordered against what lies outside it as one layer. The finding names the step and the values, and its
`time` is that at which the change reaches the second value. It is cleared by making the order change
where the two do not overlap.

*The values over time.* The value a `set` changes is held between steps: a step ends with it at its
last `set`'s `to`, and the next step starts from that. A `set` that is a mark is undone as the next
step begins (section 12.7). A step's still shows each value at the step's end (section 18).

*Followers and verbs.* An instance whose reference point follows a changing value (the `at` of a
text, the `from` of a line or arrow, the first point of a shape's `points`, the `rect` of an
outline, a piece or a shape, or an end that selects an instance that follows) is not the target of
`move` or `gather`, and one whose `turn` or `pivot` follows is not the target of `turn`: it has one
source of motion. Each is an `eval` error that names the element and the action. A group holding such
an instance may be moved, gathered and turned. The player keeps what the verbs do to a following
instance as an offset from the place its keys give at each moment.

### 9.8 The capability `drawing.planes`

A document that places a drawing on a plane, tilts a shot, or gives a shot `from` or `backdrop`, lists
`drawing.planes` in `requires`.
Each plane holds a flat drawing that is exactly the drawing of sections 9.1 to 9.7, in its own
units, and nothing in an element gains a third coordinate. `planes` maps plane names to placements.
Every value is a number, not an expression, and `ground` is not a plane name.

| Key | Holds |
|---|---|
| `origin` | The point `[x, y]` of the plane's own drawing that is placed. By default `[0, 0]`. |
| `at` | The point `[x, y]` of the ground that the origin is placed above. Required. |
| `height` | How far above the ground the origin is. By default 0. |
| `toward` | For a plane lying flat, the direction its drawing's top points to; for one standing, the direction someone faces to read it the right way up. By default 0. |
| `tilt` | How far the plane is raised from lying flat, about the line through `origin` across its drawing, from 0 (flat) to 90 (upright). By default 0. |
| `scale` | Units of the ground that one unit of the plane's drawing spans, above 0. By default 1. |

A point `(x, y)` of a plane's drawing is at the point of space reached from the origin's place by
`scale × (x − origin.x)` to the right and `scale × (origin.y − y)` up the plane, where *right* is the
direction `toward + 90` on the ground and *up the plane* is `toward`, raised by `tilt` toward the
height. For example, with `origin` `[815, 815]`, `at` `[295, 260]`, `toward` 270 and `tilt` 90, the point
`[815, 815]` is at (295, 260) at height 0, and `[915, 715]` is at (295, 160) at height 100: the plane
stands on the ground and faces west.

An element's `plane` puts it on a plane; without it, the element lies on the ground, which is the drawing
as it is without the capability. A group's members lie on the group's plane (section 9.6). An arrow
drawn to an instance, and an outline drawn round instances, name instances on their own plane only,
since the point of one plane's drawing is not a point of another's. A `fixed` element is outside the
camera and takes no plane. An element's bounds, the parts built from them and the extent of a plane are
in that plane's own drawing. The extent of the ground is the box round the bounds of the elements
on it, and that of a plane the box round those on it.

*Drawing.* The camera sees the planes with perspective (section 10.3). Each plane is drawn whole, its
elements in their `z` order as section 9.1 gives. Planes are drawn from farthest to nearest: one plane
is drawn before another when every corner of the other's drawn extent is on the eye's side of it, or
on it. That decides every pair of planes whose extents do not cross, including a panel standing on
the ground, which touches it along an edge. Two planes whose extents cross, so that each is partly
in front of the other, cannot be drawn this way, and the document is refused with an `eval` finding
that names both. What a player may draw in place of this order must give the same picture where the
planes do not cross. Fixed elements are drawn last, as section 10.3 says. Text, tags and numbers are drawn level, facing
the picture, upright, at the place their anchor has in it and at the size the picture shows their
plane at that point, so that a label on a plane seen nearly edge-on stays readable. This holds of
anything drawn in space, not of planes alone. A shape is drawn with its curves divided into short
lines, each point carried onto the picture, and whatever lies behind the camera cut away; a stroke is
painted on its plane, so that it narrows as the plane recedes and its dashes shorten.

*Refusals.* Each is a finding that names the place and says what to change: two planes whose drawings cross,
as above; a group whose members lie on different planes (section 9.6); an arrow or outline that
names an instance on another plane; a shot over parts on more than one plane, or on a plane other
than its own (section 10.1); a step with `act` whose shot is tilted or on a plane (section 15.2); and
a shot with `follow` that is tilted or on a plane (section 10.4); and a shot with `from` that looks
straight down or does not face the middle of what it frames (section 10.3). A document that must be drawn by a player without the
capability is two documents.

*Checks of a tilted shot.* So that a tilted shot can be judged without watching it, a reader that plays a
problem checks every shot seen in space at each step's still and at the start, middle and end of each camera
move. It gives an `eval` error where a shot's region lies partly behind the camera, where the camera's eye
is below the ground, and where the eye is behind the plane the shot frames, so that it would see the plane's
back; the finding gives the `toward` that would turn the plane to face the camera. It gives an `eval`
warning where the region the picture shows covers less than 0.3 of the viewport, because its plane is
foreshortened; where a still shows the back of a plane; where an element in shot, one that is not dimmed
and is not a line, has its middle inside a filled shape of a plane drawn after its own, or outside the
picture, or behind the camera; and where a text is drawn, at its anchor, at less than two thirds of the
body size (section 9.2) in the layout's own units, because its plane recedes. A player reports where the
camera stands and looks, the lens, the size each text is drawn at and what cannot be seen, for a moment
of a step (section 6.6 of the helper protocol).

## 10. Parts, shots and the camera

### 10.1 Parts and shots

`parts` maps part names to selections. A part's *region* is the box round the bounds of its
instances at their places, for the problem, the layout and the current `vars`; a part that selects
nothing has no region. For a step in which a `set` changes a value (section 13.9), the part's region
is the box round its instances' bounds at every checked value of each change (section 6.6), with the
other values as they are then: a part whose instances follow the value (section 9.7) is framed round
what it covers over the whole change, and not round what it covers as the step begins.

`shots` maps shot names to:

| Key | Holds |
|---|---|
| `frame` | Part names. |
| `region` | A rectangle `[x, y, width, height]`. |
| `margin` | Added on every side. By default the style's camera margin (12). |
| `up` | The direction in the drawing shown at the top of the picture, in degrees clockwise from twelve as in section 6.4. By default 0, which shows the drawing unturned. |
| `follow` | The name of a `vars` value (section 9.7). In a step that plays in the shot and changes that value with a `set`, the camera follows it (section 10.4). By default the shot is framed round the whole change (section 10.3). |
| `tilt` | How far the camera is raised from looking straight down, in degrees, from 0 to 90: 0 looks down, as a shot without the key does, and 90 looks level along `up`. A number or an expression, as `up` is. The capability `drawing.planes` (section 9.8). |
| `plane` | The plane the shot's parts lie on, or `ground`. By default the ground. The capability `drawing.planes`. |
| `from` | The point `[x, y]` of the ground that the camera stands above, each a number or an expression of values that do not change, as `region` is. Only with a `tilt` above 0. By default the camera stands where the lens puts it (section 10.3). The capability `drawing.planes`. |
| `backdrop` | A colour role (section 16.1), as an element's `fill` names one, that fills the whole drawing area behind every plane while the camera holds the shot (section 10.3). By default none, and the sheet shows. The capability `drawing.planes`. |

With `tilt` the direction `up` is also the way the camera faces, and the camera does not roll, so the
horizon is level; a camera going round something, as round a machine, is a change of `up` at one
`tilt`. A shot frames parts of one plane, which it names in `plane`: a shot over parts on more than
one plane, or on a plane other than its own, is an `eval` finding that names the parts and planes. It
still shows every other plane that is in view.

A shot's region is the box round its parts' regions and its `region`, grown by its margin. A shot
with no region frames the drawing's extent grown by its margin (section 10.3). A shot with `up` turns the picture so
that the direction `up` points to its top: to look along a line drawn at angle `a`, the shot's
`up` is `a`. A player that ignores `up` shows the view unturned, so `up` needs no capability. `opening` names the shot before the
first step; without it the camera starts on the drawing's extent grown by the style's camera margin.

### 10.2 When the camera is used

Shots take effect only in a layout with `camera: true`. In any other layout the drawing is shown
whole and a step's `shot` changes nothing.

### 10.3 Framing

The camera shows a *view* of the drawing in a *viewport*: the layout's `size` less a band of `band`
at its top. With the camera on, `size` is the shape of the picture shown, and the drawing may reach
past it; the drawing's *extent* is the box round the bounds of every instance that is not fixed, at
its place. To frame a shot, the player grows the shot's region about its middle to the viewport's
shape, then slides it, where it fits, to lie inside the box round the extent and the region, and
centres it on that box where it does not fit. It maps the view uniformly onto the viewport.

A shot with no region is framed round the drawing's extent grown by the shot's margin, and so is the camera where
a step has neither a shot nor an `opening` before it to hold, with the style's camera margin (12), as a shot is
framed round its region grown by its margin, so that no instance lies on the edge of the picture. Such a view is
twice the margin wider and taller than the extent before it is grown to the viewport's shape. A document that wants the extent flush on an edge gives the shot a
`region` round it and a `margin` of 0. A player that framed the extent without the margin would show the same
drawing a few percent larger, so the margin needs no capability.

The slide moves the view's middle off the middle of the shot's region grown by its margin, as a close shot near the
edge of the drawing is kept full of drawing. A region widened on the side the view slid from centres it. A tool
that reports the camera gives the slide as the distance from the middle of that region to the middle of the view.

A step in which a `set` changes a value is framed over the change, unless its shot follows the value
(section 10.4). Its shot's region is the box
round the regions of its parts at every checked value of each change (section 10.1), and the
extent is the box round the extents at those values, so that what grows is inside the picture
throughout the step and the picture does not change while the value does. The camera holds that
frame from the step's lead to its end, and the next step's lead begins from it. A step in which no
value changes is framed at the values it begins with, which are the ones the last `set` of each
value left (section 9.7); the comparison that decides whether a step has a lead (section 10.4)
uses the same frames. A document whose steps change no value is framed as before.

A shot with `up` is framed the same way in the frame of the turned picture. Its region and the
extent are the boxes, in that frame, round the bounds of the instances as the turned picture shows
them: round each instance's geometry turned with the picture, and, for a text element, which the
picture keeps level, round its own box about its turned `at`. A shot's `region` key contributes the
box round that rectangle's turned corners. The view is grown and slid as above, along the turned
picture's edges, and mapped onto the viewport turned about its middle so that the direction `up`
points to the top. In a turned picture each text element is turned back about its `at`, and each
tag about its middle, so that it reads level. A fixed element does not turn.

A group (section 9.6) is one element here: its bounds are the box round its members'. It is dimmed
as one layer, by its members: as little as the least dimmed of its visible members, each judged as an
element is below, so that a group with one member in the shot is not dimmed and a group wholly outside
it is dimmed by its member nearest the shot. A member that is not visible (at opacity 0, or with
nothing drawn) does not count. Elements whose middle lies outside the shot's region are *dimmed*: drawn toward the paper by the
style's camera `dim` (0.45), in proportion to their distance outside, reaching the full amount 24
units out. In a turned picture the distance is measured in the turned picture's frame. A shot whose region contains the extent dims nothing. An element whose bounds contain the shot's
region is not dimmed, wherever its middle lies, so that a backdrop or a cover larger than the shot
stays as drawn; in a turned picture the region is the box in the turned frame, and the bounds
contain it when they contain its four corners as the drawing shows them. A fixed element is drawn
in the drawing's units, outside the camera, after every other element whatever its `z`, and is
never dimmed.

A shot that is tilted or on a plane is seen with perspective through one lens: a vertical angle of view
given by the style's camera `lens` (by default 40 degrees, from 10 to 120), the same for every shot,
so that no shot changes the depth of the picture by itself. It is framed as above on its plane's own
drawing: the region grown by its margin, and grown to the viewport's shape; on a plane other than
the ground the view is not slid, and on the ground a turned shot is framed in the turned frame as
above. The camera looks at the middle of that view from the distance at which the lens shows the view's
height, raised about that point by `tilt` and facing `up`; its eye is that point less the distance
along the direction it faces. At `tilt` 0 on the ground this is the view of an unturned or turned shot
without the capability. Raised, the region recedes, so the camera's zoom is then adjusted until the
box round the region as the picture shows it fits the viewport as a flat shot's region does, and the
picture is moved so that box is centred; that is a shift of the lens, not a turn, so the perspective
does not change. For a
document with the capability where the viewport is 1420 by 800 and the lens 40 degrees, a shot of a
plane standing as in section 9.8 whose region with its margin is 680 by 395, at `tilt` 90 and `up`
270, has its eye at (837.6, 260.0) at height 182.5, 542.6 from the point it looks at, (295, 260, 182.5).

A shot with `from` stands its camera above that point of the ground instead. Let *m* be the point
the camera would look at without it, the middle of the view on the shot's plane, and *d* the distance
from `from` to *m* along the ground in the direction `up`. The eye is above `from` at *m*'s height
plus *d* / tan(`tilt`), so that its line of sight, raised by `tilt` and facing `up`, reaches *m*'s
height *d* ahead; at `tilt` 90 the eye is at *m*'s height. The lens then does not set the distance:
the zoom and the shift of the lens are chosen as above, so that the region fits the viewport, and the
depth of the picture follows from where the eye is. A part of the region that lies to one side of the
line the camera faces is centred by the shift and seen obliquely. A shot with `from` is refused where
its `tilt` is 0, since a camera looking straight down has no line of sight to stand back along (a
`schema` error where `tilt` is absent or the number 0, an `eval` error where an expression gives 0),
and where *d* is not above 0, so that what it frames is not ahead of it (an `eval` error that gives the
`up` facing *m*). In the example above, the shot with `"from": [790, 260]` has its eye at (790, 260)
at height 182.5, wherever the panel stands along the direction 270.

A shot's `backdrop` fills the whole drawing area the player gives the drawing with the colour of its
role, in the appearance shown, behind every plane, the ground included. The area is the player's, not
the picture's: where the picture is fitted into an area of another shape, the backdrop fills the bands
beside or above and below it as well as the picture, and the band at the top of the layout (`band`). It
is not dimmed, and fixed elements are drawn over it. While a backdrop is drawn, the planes are drawn
into the bands beside or above and below the picture as the camera sees them there, so that a plane
that runs past the picture's edge, as a panel may during a tilt, is not cut along that edge in the
middle of the backdrop; the band at the top of the layout keeps its edge. While
the camera moves to a shot with a backdrop, that backdrop is drawn at the move's eased progress over
the backdrop of the shot it leaves, if that has one; while it moves to a shot without one, the
backdrop of the shot it leaves is drawn at what remains of the move; in either case the fade is over the
whole area. Where a shot has no backdrop, the bands show the sheet as before. A flat picture has no need of
the key: a rectangle on the drawing that covers the view serves, since an element whose bounds contain
the shot's region is not dimmed and a flat camera does not show its edges. Seen in perspective, such a
rectangle stands in space and its edges are seen. The colour checks (section 16.5) do not hold a
colour drawn only as a backdrop to the sheet, whose place it takes, and compare it with the other
colours drawn.

Dimming is measured in the picture, on every plane: an element is dimmed by how far its middle, as
the picture shows it, lies outside the box round the shot's region as the picture shows it, against
the feather (24 units) as the picture shows it at the region's middle. In the oblique view of a diagram, the panel
standing beyond it, outside the shot, is dimmed. An element on the shot's plane whose bounds contain the region is not dimmed. A group is dimmed by its members, as above.
During a move the dimming fades between the two shots'. A shot of the whole drawing frames the extent of the ground.

A validator may find an instance at the edge of the picture. An instance the camera does not dim, drawn at least
5 percent opaque, that is smaller than the picture along an axis, *is at an edge* of the picture, in the units of the
picture, when the box it is drawn in (round its outline and half its stroke, its text as set, or its arrow with
its head, carried through the camera) lies within 1 percent of the picture's shorter side of that edge on the
inside, or is cut by that edge by from 2 to 50 percent of the box's size along that axis. A cut of less is a stroke running off the picture, and one of more is an instance entering or leaving it. It is judged at each
step's still, at each checked value of each change (section 10.1) at which the camera is not moving, and at each
tenth of a second of the step's clock at which the camera is not moving, leaving out the instances an action of the
step is acting on at that moment, other than a `set` of a value. The finding is a warning of code `camera`
(section 21) for the step, naming the instances, the edges, the distances in the drawing's units and the moments. A shot seen in space is not
judged here, since what it hides is found by the checks of section 9.8.

### 10.4 The camera's move

When a step's shot frames differently from the shot the camera holds, the step begins with the
camera's move (section 12.5), unless the step cuts (below). Two shots frame differently when their views differ, the regions
outside which they dim differ (section 10.3), or their `up` differ other than by whole turns; shots with different names may frame the same. The view's middle moves in a straight line, its size changes
geometrically, its angle turns from the one shot's `up` to the other's the shorter way round (clockwise
when they are exactly opposite), and the dimming fades between the two shots, all by the eased
progress of the move. The direction of the turn carries no meaning, so the numbers do not choose it,
unlike a `turn` (section 13.14).

Two shots also differ when their `tilt` or `plane` differ, and the move between them is then a move in
space (section 9.8). Two shots differ as well when their `from` or `backdrop` differ; where only the
backdrop differs, the move fades it (section 10.3). The `tilt` changes evenly, and `up` turns as above. When the two shots differ in
`tilt` or in `plane`, the camera's eye moves in a straight line, so that a tilt from looking down to
looking level turns the camera where it stands and does not lift it and swing it forward; the point
looked at moves with it, and the distance changes geometrically as above. Otherwise the point the camera looks at moves in a straight line,
which on the ground is the view's middle moving as above. A cut, and Reduce Motion, go to the tilted
shot at once. A tilt is a camera move: it takes the camera's `duration` and nothing else in the step
runs during it (EXP-11).

*A cut.* A step with `"camera": "cut"` goes to its shot at once instead of moving: it has no lead, its
first frame is framed on its shot as section 10.3 frames it for the step, and its actions start from
0 (section 12.5). The dimming is the shot's from that frame. A cut in a step whose shot frames as the
shot the camera holds does nothing, and a player that cuts for every step, as one does with Reduce
Motion, plays it as it plays the others. The next step's move begins from the shot the cut went to.

*A shot that follows a value.* A shot with `follow` naming a `vars` value, in a step that plays in the
shot and has a `set` of that value, is framed at each moment of the step with the value as it is then:
its region, and so its view, is as section 10.3 frames the shot when the value is what it is at that
moment, with every other value as it is at the change's start (those changed earlier in the step at
their ends). The extent is the box round the extents at every checked value of every change in the
step, so that the view moves with the value and not with the extent. The camera's move before the step
(section 12.5) is to the shot framed with the value as the change begins; the camera then holds that
framing until the value changes, is the shot framed with the value as it is at each moment while it
changes, and holds the shot framed with the value at its end, which is the step's still and the frame
the next step's lead begins from. A wait for the voice or for a mark (section 12.6) holds the value, and so the
camera, as it holds every motion. With Reduce Motion the step shows its still. A step in a shot with
`follow` that changes no value that the shot follows, or whose layout has no camera, is framed as any
other shot is. The camera between two checked values is between the two framings either side of the
value, as it moves between two shots. A step in which a shot follows a value has no other motion
(EXP-11). Five limits keep what the shot follows one change at a time. The first is an `eval` error
that names the step in every profile, and a player has no definition of the camera without it; each
of the others is a `motion` finding (section 21), an error where the document's profile takes the
motion rules as rules, as `maths` does, and a warning where it takes them as advice, as `open` does
and as a document with no profile does (section 16.4). A warning gives the same words as the error,
then why a learner may not follow the motion, and that the `maths` profile refuses it.

1. the step has one `set` of the value (`eval`);
2. that `set` lasts at least the camera's move, the style's camera `duration` (section 12.5);
3. no other action of the step, other than `say`, runs while it does: an action whose span overlaps
   the `set`'s, or one that takes no time and happens from the `set`'s start to before its end, is
   named, with every other that does, in one finding at the `set`. A `frame` that overlaps the `set`
   is an `eval` error in every profile, since the camera would have two sources;
4. the larger side of the region the shot frames, with its margin, changes steadily over the change,
   in one direction, and by at least a quarter of the smaller of its first and last values. It is
   steady if it never turns back by more than 2 percent of the largest size it has reached, so that
   a stem's hook straightening, which shrinks the region by a fraction of a percent, is followed. The
   shot's region does not travel with the value as the ring that marks the Moon does, because a
   camera that followed it would hold it still and move everything else past it, so the change
   would be moved onto what does not change: the finding names the two forms that work, which are
   to frame the whole path instead, by removing `follow`, and to draw the view from the traveller,
   with the thing it travels past turning round it. The finding names the cause it found: that the
   larger side keeps its size over the whole change; that it grows and shrinks, with the sizes and the
   values at which it grows and where it first falls back; or that it grows by less than a quarter,
   with, where it keeps its size over a stretch of the change, the range of the value that stretch
   covers;
5. the larger of the region's sides, without its margin, as a share of the view's matching side,
   changes in the same direction by at least a quarter between the start and the end, so that the
   change stays visible: a shot with no margin that frames a growing region holds it at the full size
   of the picture throughout, and the finding asks for a margin. A step for which limit 4 is found
   gives no finding for this one, since it would describe the same fault twice.

A `follow` that names no `vars` value is a `ref` error. One that no step playing in the shot changes
is a `ref` warning.

*A move within a step.* A `frame` action (section 13.15) moves the camera again, at a time in the
step, from the shot it holds then to the one it names, by the move above, or at once with no duration.
The step's shot gives its lead as before. The step ends in the shot of its last `frame`: its still is
framed on that shot, the next step's move begins from it, and a next step without `shot` plays in it.

## 11. Steps

A step is one change to the picture with one line.

| Key | Holds |
|---|---|
| `when` | A truth value: whether this problem has the step. By default `true`. |
| `shot` | The shot the step plays in. Without it, the camera keeps its shot: the step before's, or the shot of its last `frame` (section 13.15). |
| `camera` | `"cut"`: the camera goes to the step's shot at once, with no lead (section 10.4). By default the camera moves. |
| `doShot` | The shot the viewer acts in, where that differs (section 15). |
| `say` | The step's line: an entry said and shown as the step begins. Required, here or through `like`. |
| `actions` | Action name to action (section 12). |
| `duration` | The length of the step's own timeline, replacing the end of its last action (section 12.4). |
| `hold` | Seconds added after the timeline. By default 0. |
| `counts` | `true` if the step counts aloud (section 17). |
| `like` | Another step's name. This step takes every key of that step except `when`, and replaces any it gives itself; keys are replaced whole, not merged. The named step must not itself have `like`. |
| `act` | What the viewer may do on this step (section 15). |
| `why` | An optional explanation of why the step is done (section 15.7). |

The steps a problem has are those of `sequence` whose `when` is true, in that order.

## 12. Actions and timing

### 12.1 Keys every action may have

| Key | Holds |
|---|---|
| `do` | The verb (section 13). Required. |
| `target` | The selection it acts on, where the verb takes one. |
| `at` | When it starts, in seconds from the start of the step's timeline (or of the iteration, inside an `each`), as a number or an expression. By default 0. Never negative. |
| `dur` | How long it takes on each instance. By default the style's duration for the verb's kind (section 13), and 0 for an instant verb. |
| `each` | The stagger: the seconds between one instance's start and the next. By default 0. |
| `reverse` | `true` to stagger from the last instance of the selection to the first. By default `false`. |
| `ease` | The name of a curve of the style. By default the style's curve for the verb's kind. |
| `when` | A truth value: whether the action runs for this problem. By default `true`. |
| `wait` | `"voice"`: hold the step's clock at the action's start until every line begun has been heard; or `"@name"`: until the voice has reached the mark `{@name}` of a line (section 12.6). |
| `mark` | `true` if the action's effect lasts only while its step is current (section 12.7). |

`dur`, `each`, `reverse` and `ease` do not apply to `say` and `each`, `say` has no `target`, and an
instant verb has no `dur`, `each`, `reverse` or `ease`.

### 12.2 An action's span

The instance at position *k* of an action's selection (or at position *n* − 1 − *k* when `reverse`
is true, with *n* instances) starts at `at` + *k* · `each` and runs for `dur`, then, for `cross`
with `fade`, for `fade` seconds more. Every instance takes its start state (section 13) as the
action starts, and holds it until its own start: a staggered `appear` keeps the instances that
have yet to start at opacity 0. An action's *end* is its start plus (*n* − 1) · `each` +
`dur` + `fade`. An action with a target that selects nothing does nothing, and its end is its
start. An action without a target ends at `at` + `dur`.

Within its `dur`, an instance's motion follows its eased progress *p*: the action's curve applied
to the fraction of `dur` elapsed. *p* is exactly 0 at the instance's start and exactly 1 at its
end, so a motion's end is the step's still picture with no rounding between them.

### 12.3 `start()` and `end()`

In an action's `at`, `start(a)` and `end(a)` are the start and end of the action `a` of the same
step. Their argument is an action's name, not an expression. An action's `at` may depend on other
actions only through these, and the dependencies must not form a cycle. `start()` or `end()` of an
action whose `when` is false is an error when it is evaluated; the conditional operator can avoid
evaluating it, as in `"dT > 0 ? end(pulse) : 0.5"`. These functions are not available inside an
`each`'s `then`.

### 12.4 The length of a step

The step's *timeline* is `duration` when it is given, and otherwise the latest end of its actions
(0 when it has none). Its *own length* is the timeline plus `hold`. An action still in progress
when the own length is reached is finished at once; a validator warns of it.

### 12.5 The camera's lead

When the camera moves on a step (section 10.4), the step's own timeline starts after a *lead* of
the style's camera `at` plus its camera `duration`. The move runs from the camera's `at` for its
`duration`, eased by its `easing`. The step's line is said at time 0, before the lead; every other
time in the step is moved later by the lead. The step's length is the lead plus its own length.
A step that cuts (section 10.4) has no lead: its length is its own length, and every time in it is as
written. The move is to the shot as section 10.3 frames it for the step: over the change where a `set` changes
a value, and, for a shot that follows the value (section 10.4), with the value as the change begins.
A `frame` (section 13.15) is timed as any action is, after the lead.

### 12.6 Waiting for the voice

Lines are queued: each is spoken after the one before it ends. `wait: "voice"` holds the step's
clock at the action's start until every line begun before that moment has been heard. While the
clock is held, the picture is the one just before that moment. On an `each`, the wait applies at the
start of every iteration, so that each number said is heard with the piece it counts. When counts
are shown (section 17), an `each` whose `then` has a `say` with `count: true` does not wait: a
count that is shown is not heard, and a step that does not count aloud moves while its line is
said. A step is finished when its clock reaches its length and every line it said has been heard.

A motion that ends at a wait, a change of a value (section 9.7) among them, is complete while the
clock is held there.

`wait: "@name"` names a *mark*, a point that an entry's text marks with `{@name}` (section 14.2),
and holds the step's clock at the action's start until the voice has reached that point in a line
begun at or before that moment. A line is begun at or before the action when it is the step's line,
or the line of a `say` that starts at or before the action's start. The reader checks that the
action's step has the mark in one line, in every wording of the source locale: otherwise it is a
`ref` error naming the wording. If every line with the mark begins after the action's start, the
step is an `eval` error. A wait for a mark is a key of an action of a step, as a wait for the voice
is, and not of an action in an `each`'s `then` or an `act`'s `then` (section 13.13). An `each` waits
for the voice at each iteration and has no wait for a mark, which is a `schema` error.

- A voice that reports where it is in a line releases the wait at the mark. A voice that does not
  releases it when it finishes the line, and one that says nothing releases it at once, so that an
  action never runs ahead of the words it waits for. The stand-in voice reaches a mark after the
  time its estimate gives for the words before it (section 14.4).
- A line that is filled without the mark, as in a translation or a `forms` or `select` case that
  lacks it (section 14.7), is waited for to its end, as with `wait: "voice"`.
- A wait for a mark holds the clock as a wait for the voice does, at the action's start. The
  picture held is the one just before that moment; a motion that ends there is complete; a value
  that a `set` is changing (section 9.7) holds its value there, and so do the elements that follow
  it, and a camera that follows it (section 10.4) holds its view. Every action that starts at or
  after the moment begins after the hold; to keep an action with the line, start it before the
  wait.
- Two waits at the same moment hold one after the other, and the actions at that moment start
  after the last of them. To time several actions to different points of one line, give them
  different `at`. A reader reports as an `eval` warning, for a problem, two actions at one moment that
  wait for different marks (section 21): both start when the voice reaches the later mark.
- A wait for a mark, like a wait for the voice, is refused inside a `frame`'s span, which it would
  stop part way (section 13.15).

The times this reference gives are those of a silent voice, which never holds the clock. A player
that speaks adds the holds.

### 12.7 Marks

An action with `mark: true` is undone, at once, when the next step begins: a digit tinted while
its step is current, or a loop drawn round pieces being looked at. A still picture of the step
shows it (section 18). A verb that does not erase is still never used to remove a quantity: a mark
is a pointer, not a piece.

## 13. The verbs

Each verb belongs to a *kind*, which gives its default duration and curve from the style (section
16): `appear`, `draw`, `fade` or `travel`, or *instant* (no duration and no curve). The defaults of
the standard style are, in seconds and by curve name: `appear` 0.3 `linear`, `draw` 0.4 `easeOut`,
`fade` 0.35 `linear`, `travel` 1.2 `easeInOut`. The verb `turn` (section 13.14) is part of the
capability `drawing.turn` and is of kind `travel`. The verb `frame` (section 13.15) moves the camera,
and takes the style's camera `duration` and `easing` (0.9 `smooth`).

For each verb, *start* is what an instance is at the action's start and *end* is what it is at the
action's end. Anything not named is unchanged. There is no verb that removes an element.

### 13.1 `appear`

Kind `appear`. Targets: elements (groups included) and runs.

| Parameter | Holds |
|---|---|
| `from` | A point `[x, y]`, or a selection of exactly one instance, whose bounds' middle is taken. The instance starts with its middle, or its `pivot` when it has one, at that point, at the scale `grow` gives (1 without it), and is carried in a straight line to its place as it grows, by the eased progress. Not with `rise`. It is the motion of growing about a fixed point, so that the author names where a thing comes from rather than the point to grow about. A player that ignored it would grow the instance in place. |
| `rise` | A distance: the instance starts this far below its position and rises to it. A negative distance starts it above its position, so that it drops in. |
| `grow` | A scale from 0 to 1: the instance starts at this size about its middle (for a text element, the middle of the box of the text it shows then), or about its `pivot` when it has one (section 9.5), and grows to its own. |
| `place` | A placement (such as `split(...)`, section 9.4): the instance's position becomes the placement's for it as the action starts. |
| `text` | An entry: the instance (a text element or a run) takes this text as the action starts. |

Start: opacity 0, and the starting offset or scale. End: opacity 1, at its position (or the
placement's), at full size, with its new text.

### 13.2 `fade`

Kind `fade`. Targets: elements (groups included), runs and cross-outs. Parameter: `to`, a number from 0 to 1, or
`"ghost"`, which is opacity 0.28 and leaves the instance *ghosted*. In `to`, the string `"ghost"`
is this word and not an expression.

Start: its current opacity. End: opacity `to`. A piece, or anything else a capability names as a
quantity, must not end below 0.28.

### 13.3 `draw`

Kind `draw`. Targets: stroked elements (section 9.3). Start: progress 0. End: progress 1.

### 13.4 `cross`

Kind `draw`. Targets: pieces. Parameter: `fade`, seconds.

Start: the instance's cross-out at progress 0. Over `dur`, the cross-out is drawn. With `fade`,
the piece and its cross-out then fade to 0.28 together over `fade` seconds, by the style's `fade`
curve. End: crossed out, so no longer whole; with `fade`, the piece and its cross-out ghosted.

### 13.5 `tint`

Kind `draw`. Targets: runs and elements. Parameter: `ink`, a role (required).

Start: untinted. Over `dur` a pale tint of the role (its `soft` value) grows in behind the
instance; a run's text takes the role's ink at the start. End: tinted. With `mark: true`, this is
how the digit a step acts on is marked.

The player in this repository draws a tint only behind a run of a text element in the style
`equation`, with `ink` an operation role or one of the document's own colours (section 16.5), named
alone. Any other target, an element or a run of a
text in another style, is refused with a `capability` finding that names it (section 2.3), and
is not drawn as an approximation.

### 13.6 `move`

Kind `travel`. Targets: elements (groups included) and pieces.

| Parameter | Holds |
|---|---|
| `to` | `[x, y]`: a new place for the instance's reference point (section 9.1: the first point of a shape, the `from` of a line or arrow, the top-left corner of a rectangle, the middle of a group). Without it, the instance returns to its place. |
| `via` | Keyframes `[offset, x, y]`, with offsets strictly between 0 and 1 in increasing order, and `x`, `y` positions, which may use `x0`, `y0` and `i`. |

Start: at its position (`x0`, `y0`). The instance's position at eased progress *p* is found by
straight-line interpolation between the keyframes (0, start), the `via` keyframes and (1, end),
with the easing applied to the whole move, not to each segment. End: at `to`, which becomes its
place, or at its place. An instance whose reference point follows a changing value (section 9.7) is
not a target.

### 13.7 `gather`

Kind `travel`. Targets: elements (groups included) and pieces. Parameter: `from`, a selection (required), with as
many instances as the target.

Start: the *k*-th target at the position of the *k*-th instance of `from`, at opacity 1. It travels
in a straight line. End: at its place. The instances of `from` do not change. An instance whose reference point follows
a changing value (section 9.7) is not a target.

### 13.8 `look`

Instant. Targets: pieces. Parameter: `value`, a look (`pencil`, `traded` or `counted`), required.
End: that look.

### 13.9 `set`

`set` has two forms.

*With `text`.* Instant. Targets: text elements and runs. Parameter: `text`, an entry (required).
End: the instance shows that entry, filled at that moment with the names then in scope (section
14.3).

*With `value`.* Part of the capability `drawing.follow` (section 9.7). It changes a `vars` value, has
no `target` and no `text`, and takes time. Kind: its own, with the style's `travel` curve by default.

| Parameter | Holds |
|---|---|
| `value` | The name of a `vars` value. Required in this form. |
| `to` | A number, or an expression evaluated as the step begins. Required. |
| `dur` | Seconds. By default 0, so the value changes at once. |
| `ease` | A curve. By default the style's `travel` curve. |
| `at`, `when`, `wait`, `mark` | As for every action (section 12.1). `each` and `reverse` do not apply. |

Start: the value it holds as the action starts. At eased progress *p* the value is the start plus
*p* times the difference between `to` and the start. End: `to`. Two `set`s of one value whose spans
overlap, or that start together, are an `eval` error that names both. Where a step's `act` is a drag
of the value, Show me plays the `set` from the value the viewer left, so that the value goes on, or
back, from where it is to the `set`'s `to` (section 15.9). Inside an `each`'s `then`, a
`set` with `value` is allowed and gives a value for each iteration.

### 13.10 `tag`

Kind `appear`. Targets: elements (groups included) and pieces. Parameters: `text`, an entry (required); `ink`, a role
named alone (an operation role or one of the document's own colours), by default `result`.

A small card in the `ink` role, showing the entry, appears over each target and goes. It is 34
units high and centred on the target's bounds. It is as wide as its text plus 12 units, and no
narrower than 48 units over a ten or stick and 30 otherwise, so that a number of one or two digits
keeps the width a card has had and a longer text is enclosed. Its `dur` is how long it is shown. Over eased progress *p* its opacity goes from 0 to 1 by *p* = 0.2, holds,
and returns to 0 from *p* = 0.75 to 1, and its scale goes from 0.6 to 1 by *p* = 0.2. Start and
end: no tag.

### 13.11 `pulse`

Kind `appear`. Targets: elements (groups included). The instance grows to 1.15 times its size by *p* = 0.5 and
returns to its size by *p* = 1, about its middle (for a text element, the middle of the box of the text it shows then), or about its `pivot` when it has one (section 9.5).
Start and end: unchanged.

### 13.12 `say`

Instant; no target. Parameters: `line`, an entry (required); `count`, `true` if the line is a count;
`caption`, whether the line is shown as the caption, by default `true` and, for a count, `false`.

The line is queued to be spoken at the action's start (section 12.6). A count is not spoken when
counts are shown (section 17).
The line may carry marks, which an action of the step can wait for (section 12.6).

### 13.13 `each`

No kind. Parameters: `target` (required), `gap` (required), `let`, `then` (required).

For each instance of the target in turn, with `i` its position, `each` runs the actions of `then`,
which are timed from the iteration's start; the next iteration starts `gap` seconds later. `gap` is
evaluated for each `i`. `let` defines locals for the iteration, evaluated in order of dependency
with `i` in scope, such as the number counted: `"n": "(i + 1) * b"`. An action in `then` without a
`target` acts on the current instance; one with a `target` evaluates it with `i` and the locals in
scope. Its `when` is evaluated per iteration.

`index` is the current instance's own index in its element (section 6.5). It names what is drawn for
that instance, as `"slice(dot, index * b, b)"` names the dots of the group `ring[index]`, while `i`
counts the iterations. Where the target is every instance of one element, the two are equal in the
watched part; in do it with me the viewer may take the instances in any order (section 15.3), and
only `index` still names the instance taken.

The actions of `then` must not be `each`, must not have `wait`, and must not use `start()` or
`end()`. An `each`'s end is the later of its start plus the sum of its gaps, and the end of the last
action of any iteration.

### 13.14 `turn`

Part of the capability `drawing.turn` (section 9.5). Kind `travel`. Targets: lines, arrows, shapes
and groups whose members all turn; a text element, an outline or a piece is not a target, nor is a
group with one as a member, nor is an instance whose `turn` or `pivot` follows a changing value
(section 9.7).

| Parameter | Holds |
|---|---|
| `to` | An angle in degrees. Without it, the instance turns back to its place's angle. |

Start: at its current angle. At eased progress *p* its angle is the start angle plus *p* times the
difference between `to` and the start angle, so the direction and the number of turns are given by
the numbers: from 0, `to: 150` turns clockwise and `to: -30` turns anticlockwise, and from 150,
`to: 360` carries on round to twelve. End: at `to`, which becomes its *place's angle*, as `move`'s
`to` becomes its place. An instance's place's angle is its `turn` until a step in which a `turn`
with `to` that is not a mark has run, and then that `to`; it is the angle the instance's place has
as the step begins, so a turn without `to` in the same step returns to the angle before it.

The turn is about the instance's pivot (section 9.5), which stays still while it turns.

### 13.15 `frame`

No target. It moves the camera, within the step, from the shot the camera holds as it starts to
`shot`, by the camera's move (section 10.4), so that a step can look at several things with one line.

| Parameter | Holds |
|---|---|
| `shot` | The name of a shot. Required. |
| `dur` | Seconds. By default the style's camera `duration`. With 0 the camera goes to the shot at once, a cut. |
| `ease` | A curve. By default the style's camera `easing`. |
| `at`, `when`, `wait` | As for every action (section 12.1). `each`, `reverse` and `target` do not apply, and a `frame` is not a `mark`: the camera's move is not undone. |

Its span is `at` to `at` + `dur`, on the step's timeline after the lead (section 12.5). Its shot is framed
as section 10.3 frames the step's own shot for the step: over the checked values of the step's changes
where a `set` changes a value, and at the values the step begins with otherwise; a `frame`'s shot does
not follow a value (section 10.4). A `frame` to the shot the camera holds changes nothing. In a layout
without the camera it changes nothing, and its span still passes.

A camera move and a step's own motion do not run at once (EXP-11). Two of the four refusals below are
`motion` findings (section 21), which are errors in a profile whose `motion` is `rules` and warnings in
one whose `motion` is `advice` (section 16.4); the other two are `eval` errors in every profile, since
without them the camera has no one place to be. Each names the step and the actions:

1. an action other than `say` whose span overlaps a `frame`'s, or one that takes no time and happens
   from the `frame`'s start to before its end, is a `motion` finding at the `frame` (an error naming the
   first such action, in a profile of rules), which names every such action; a `frame` among them is
   an `eval` error, since two moves at once give the camera no one place to be;
2. two `frame`s that start at the same moment are an `eval` error;
3. a `say` with `wait: "voice"` or a wait for a mark strictly inside a `frame`'s span, which would stop
   the camera part way, is a `motion` finding at the wait (a wait at the `frame`'s start, its own
   included, holds before the move);
4. in a step whose shot follows a value the step changes (section 10.4), a `frame` that starts before
   that change ends is an `eval` error.

A `frame` is one of a step's own `actions`: it is a `schema` error in an `each`'s `then`, in an
`act`'s `then` and in `why`, and with a `target` or `mark`. The step's still is framed on the shot of
its last `frame` (section 10.4). With Reduce Motion the camera cuts, as it does to every shot (EXP-18).
A touch on the drawing holds a `frame` as it holds the lead, and no mark is read until it has landed.

### 14.1 Lines

Every step has one line, said and shown as the step begins. Other lines are said by `say` actions,
by an interaction (section 15) and by `intro` and `try`. Each is a *wording entry*, named in the
document by its entry name, never by an expression; a choice between entries is made by an
action's `when` or by `select` in the entry (section 14.4).

### 14.2 Entries

`wording` maps a locale (section 14.7) to its *sections*: `shared`, and one or more *wordings*
named by the author, such as `everyday` and `formal`. A section maps entry names to entries. An
entry is a string, which is its `text`, or an object:

| Key | Holds |
|---|---|
| `text` | The text, with placeholders. |
| `forms` | In place of `text`: the text for each CLDR plural category of the locale (`zero`, `one`, `two`, `few`, `many`, `other`), chosen by `n`. `other` is required. |
| `select`, `cases` | In place of `text`: an expression, and a map from its value to a text. The key for a truth value is `true` or `false`, for an integer its decimal digits, for a string the string; `*` matches any value no other key matches. A value with no case is an error. |
| `spoken` | The spoken form, with the same placeholders, where it differs from the text in more than its numbers. Only with `text`. |
| `visual` | `true` if the entry is shown and never said: a label, an equation. |
| `emphasis` | A placeholder name: its value's last occurrence in the shown line is set in the `result` role. |
| `pronunciation` | Word to respelling: how the voice should say a word it needs help with. It changes nothing shown. |
| `notes` | A note for translators and reviewers. |
| `maxLength` | The length, in characters, a filled line should not exceed; for translators. |
| `of` | In a translation, section 14.7. |

Exactly one of `text`, `forms` and `select` is given.

A placeholder is `{name}`, or `{entry:name}` for a *phrase*. A *mark* is `{@name}`, where `name`
follows the pattern of section 3: a point in the line that an action can wait for (section 12.6).
Braces have no other use in a text.

A mark is neither shown nor said, and takes no space: the text is the text without it. It is in the
text that is said, so in `spoken` when the entry has one, and the shown `text` of such an entry has
the same marks or none. A mark is in no `visual` entry and in no entry used as a phrase; each text,
form or case has a mark at most once; and each `forms` or `select` case has the marks of its own.
A mark in a wording or translation is placed by whoever writes that line, at the phrase the
action's step is meant to wait for.

### 14.3 Filling an entry

A line is filled from the names in scope where it is said or shown: the document's values, the
locals of section 6.5 and, for a text element, its runs. The entries a text element shows are
filled for each instance with that instance's locals: its `i` and the names of its `let`.

- `{name}` takes the value of `name`. An integer is shown in ASCII digits, with `-` if negative and
  no grouping separator. A string is inserted unchanged. Any other value is an error. A text that
  shows a value that a `set` changes (section 9.7) is filled again at each moment, so the name it
  shows is an integer or a string at every moment, as `round(...)` of a changing number is.
- `{entry:name}` fills the entry `entry` (a `text` or `forms` entry, itself without phrases) with
  `n` set to the value of `name`, and inserts the result.
- A `forms` entry chooses its text by the plural category of `n` under the locale's CLDR cardinal
  plural rules. A reader that does not have a locale's rules warns of it, and uses `other`.

The text outside placeholders must not contain a decimal digit. Every number in a line is computed
from the problem.

### 14.4 The spoken form

A line's spoken form is its `spoken` text when the entry gives one and its text otherwise, filled as
in section 14.3 except that each integer placeholder is replaced by the number in words: the
locale's spell-out by CLDR's rule-based number format, rule set `spellout-numbering` (28 is
"twenty-eight" in English). For the spoken form to be derivable, a number placeholder in an entry
that is not `visual` must not be next to a letter, and a string placeholder in such an entry must
not insert a digit; "Count by {b}s" cannot be said correctly for every value of `b`, and is an
error. A `visual` entry has no spoken form.

A mark's place in the spoken form is the number of characters before it once the placeholders are
filled, so that a mark after a number is after its words. The stand-in voice estimates that the
voice reaches a mark 0.3 s after the line begins, and a third of a second more for each word of the
spoken form before the mark, counted as the stand-in counts the words of a line (the same rule as for
the line's end). A voice that speaks reports the mark when it reaches it.

### 14.5 Sections

An entry is looked up in the wording being played, then in `shared`. An entry name must not be in
both `shared` and a wording of the same locale, so that a line can never stand in for a phrase it
uses. The section name `shared` is reserved.

A wording must provide every entry its watched part needs: the steps' lines, the `say`, `set`,
`tag` and `appear` entries of their actions, the runs' entries and `intro.watch`. An entry needed
only by do it with me, What if? or try one may be absent from a wording; a player does not play
those parts with that wording. A reader reports, for each wording, the parts it can play and the
entries each other part lacks; this is not a finding, since a wording may be meant for the watched
part alone.

### 14.6 Wordings and languages

Wordings and languages are independent. A document may carry several wordings (for different
readers, or for different ways of playing it) and several languages. Every locale has the same
section names and, once translated, the same entry names. Rules that apply to one audience are
outside this format, and nothing in a document names an audience.

### 14.7 Locales and translations

A locale is a BCP 47 language tag, such as `en-US` or `es`. `sourceLocale` names the locale the
document was written in, and `wording` must contain it.

A translation is a further locale in `wording`, with the same sections and entry names. Each
translated entry is an object with `of`: the first 8 hexadecimal digits, in lowercase, of the hash
(section 19) of the source entry as it was when translated. A reader warns, for each locale, of the
entries missing, the entries whose source has changed since (*stale*), and the entries that have no
source. A player falls back to the source locale for a missing entry and lists the gap.

A translated entry has the marks an action of the step waits for (section 12.6), placed at the
corresponding phrase. A reader warns, with the code `wording`, of one that lacks a mark that an
action waits for, and a player then holds that action's wait until the line's end. A `forms` or
`select` entry of the source locale with a case that lacks such a mark is warned of in the same way.

### 14.8 `intro`

`intro` has `watch`, the line said before the first step of the watched part (required), and
`guided`, the line said before do it with me (by default `watch`).

## 15. Interaction

### 15.1 Parts

A player plays a document in up to four parts: watch; do it with me, if any step has an `act`; What
if?, if the document has `whatIf`; and try one, if it has `try`. The watched part plays the steps in
order, each waiting for the viewer before the next begins. Do it with me is played on the
do-it-with-me problem of section 5.5, What if? starts from it, and try one uses the try-one problem.
Which steps the viewer does in do it with me is the player's and the consuming app's to decide: the
document declares which steps can be done, and an app may have the viewer do every one of them or
fewer, as one that fades support backward over a learner's returns does. A step
the viewer does not do is played as in the watched part, and so is a step whose act is a drag, in a
player that does not offer the input `drag` (section 2.3). A step the viewer does is played from what
their marks take (section 15.3), and the steps after it select and draw from the state it leaves:
the instances the viewer took, not those the watched part names.

### 15.2 `act`

| Key | Holds |
|---|---|
| `input` | `stroke`, `tap` or `drag` (the capability `input.drag`, section 15.9). Required. |
| `say` | The instruction, said before the viewer can act; marks made while it is said are ignored, except a drag on an act with `early` (section 15.9). By default the step's line. The step's line is not said while the viewer does the step. |
| `targets` | The selection a right mark may take, evaluated as the step opens. Required for `stroke` and `tap`; a drag has none. |
| `need` | How many targets the viewer's right marks take to complete the step. By default 1 for `stroke` and every target for `tap`, and never more than there are targets. A step with no targets is done as it opens. |
| `many` | `true` if one stroke may take several targets. By default `false`. |
| `order` | Selections that must be marked in this order: `["cten", "cone"]` asks for tens first. |
| `bind` | A `vars` name, set to the index of the instance the first right mark takes (0 for an element without `repeat`). The value is taken as the one the name starts with, for the whole of do it with me, so that everything that names it is drawn from the instance the viewer took; what is shown before the mark should not depend on it. |
| `keep` | `true` if the viewer's stroke, when it is a right mark, stays in the drawing for the rest of do it with me, drawn over the picture in the role `ink`; otherwise it fades. |
| `ink` | The role of a kept stroke. By default `pencil`. |
| `tally` | A role: the player shows how many targets have been taken, of `need`, in that role. |
| `pad` | How far round a target's bounds a tap still counts. By default 8. |
| `begin` | An action of the step, played as the step opens, once the instruction has been said, which the viewer's marks wait for. The step's marks (section 12.7) play with it, so that the digit the step acts on is marked while the viewer acts. |
| `then` | What a right mark plays (section 15.3). |
| `done` | When `need` is reached: an entry, said; or an array of action names of the step, played (section 15.3). |
| `interrupts` | `true` if a line said on a mark cuts off the one before, as in counting by touch. |
| `misses` | Lines for marks the step cannot use (section 15.4). |

An act with `input: "drag"` has the keys of section 15.9 in place of `targets`, `need`, `many`, `order`,
`bind`, `keep`, `ink`, `tally` and `interrupts`, which a drag does not have.

A step with `act` has no shot that is tilted or on a plane, in its `shot`, its `doShot`, or a `frame` among its actions:
a touch is read on the flat drawing, and a player reads it through a camera that is not tilted. A
shot with `follow` has neither a `tilt` nor a `plane` other than the ground. Each is a `capability` finding.

While the viewer acts, the camera holds `doShot`, or the step's `shot`. The camera's lead to the
step's shot (section 12.5) is played while the instruction is said. Where `doShot` differs, the
camera moves on to it once what the step opens with has played, and is there before the first mark
is read; a step that opens with nothing has its lead go to `doShot` directly. A `frame` among the
actions that a right mark or `done` plays (section 15.3) moves the camera as in the watched part,
and the next mark is read once it has landed.

### 15.3 Right marks

What is right for a drag, and what it plays, is section 15.9's.

A mark is *right* when it takes a target that has not been taken, in the order `order` requires.
A mark on a target already taken, and on no other target, is ignored. What a right mark plays,
`then`, begins once what the mark before began has ended, and the step's clock runs on from there:

- `"watch"`: the step's own actions play from the current state, with any `bind` already set, and
  the step is done when they end.
- the name of an `each` of the step: the next iteration of that `each` runs, with the taken instance
  as its current instance, `i` the number of targets taken before it and `index` the taken instance's
  index (section 13.13). A stroke that takes several runs one iteration for each, in turn.
- the name of another action of the step: that action runs, from the moment of the mark and not at
  its own `at`, with the instances the mark took as its targets.
- an action object (of the kinds allowed in an `each`'s `then`): it runs with the instances the mark
  took as its targets, timed from the moment of the mark, with `i` the number of targets taken before.

When the step is done, a `done` line is said after any motion begun by the last mark ends; `done`
actions play in their own timing, with `start()` and `end()` of any action not among them taken as
the moment the step was done.

A tap is a mark that moves less than 14 units and ends within 0.6 seconds; any other mark is a
stroke. A tap takes a target when it lies inside the target's bounds grown by `pad`, and, where it
lies inside several, the one whose middle is nearest. The bounds are those the targets have as the
step opens (section 9.1). A stroke takes
a target when, with the target's bounds grown by 4, the length of the stroke inside them is at
least 0.6 times the target's shorter side, and the stroke reaches at least half way across the
target's width or along half its height. When several targets qualify, the one the stroke runs
through furthest is taken, and, with `many`, also those it runs through at least 0.3 times as far.

*A slip of the hand.* A stroke that takes exactly one target more than the step still needs is read
as taking the number it needs when the extra target is a slip: of the first and the last targets
along the stroke (ordered by where the length inside each lies along it), the one it runs through
less, and the stroke runs less than 0.75 times as far inside it as inside the one of the others it
runs through least, each with its bounds grown by 4. A stroke that stops inside a piece runs at most
about 0.8 times as far in it as in a piece it crosses, and one that leaves the piece's grown bounds
runs as far, so a stroke that goes right through one target too many, or two or more, is not a slip
and is the `tooMany` hint (section 15.4). The extra target is not taken, the mark is right, and a
stroke kept with `keep` is kept as drawn up to where it enters the extra target's grown bounds, or
from where it leaves them. The `slip` line (section 15.4), where the act gives one, is said and shown
as the mark plays, filled with `taken`, the number of targets the stroke takes; without it nothing is
said for the slip.

### 15.4 Misses

The misses of a drag are section 15.9's.

`misses` maps a kind of miss to the line said for it:

| Key | The mark |
|---|---|
| `tap` | A tap where a stroke is asked for. |
| `stroke` | A stroke where a tap is asked for. It is a hint (below). |
| `nothing` | A mark that takes no target and falls under no selection key. On an act whose input is `tap` it is a hint. |
| `tooMany` | A stroke that takes more targets than the step still needs (`left`); it takes none. It is a hint. |
| `order` | A mark on a target out of the order `order` asks for. |
| `slip` | Not a miss: the line said for a stroke whose one target too many is a slip of the hand (section 15.3), filled with `taken`. |
| any other key | A selection: a mark that would take one of its instances, such as a one where a ten is asked for. |

A mark of the wrong kind is a `tap` miss or a `stroke` hint wherever it is made. A mark of the right
kind that takes a target is an `order` miss if it breaks `order`, a `tooMany` hint if it takes more
than the step still needs, and otherwise right. A mark that takes no target, and is not on one already
taken, is tried against the selection keys, in the document's order, before it is `nothing`; they
must select disjoint instances. A miss with no line repeats the instruction. A miss is never met
with a sound or mark of failure; after a second miss on a step, a player offers to show the step,
and showing it plays it as in the watched part.

A *hint* is a mark that is not taken as an answer: a stroke that takes too many, and, on an act
whose input is `tap`, a stroke and a tap that takes nothing. Its line is shown and not said. It does
not count as a miss, and Show me is not offered for it, as for a drag's `short` (section 15.9). Where
the act gives no line for it, the mark is ignored: nothing is shown and the instruction is not
repeated.

### 15.5 `try`

`try` has `question` (an entry: the problem as written for the viewer to answer, required),
`say` (the line said, required) and `note` (an entry shown under the question). Try one shows the
question, a box where the answer is to be written, and the note, on the try-one problem.

### 15.6 `whatIf`

A What if? part follows do it with me. The viewer changes one value by dragging a handle, everything
drawn from the value follows, and goals are set in turn. A release that meets no goal says nothing and
counts as nothing: What if? is free play, and its goals guide it. A document that has `whatIf` lists
`input.drag` and `drawing.follow` in `requires`.

| Key | Holds |
|---|---|
| `say` | The line said as the part opens, before the first goal's. Optional. |
| `handle` | The selection the viewer drags, read from the drawing as section 15.9 reads a drag. Required. |
| `bind` | The `vars` name the drag changes, which starts as a number and which `handle` follows (section 15.9, `value`). Required. |
| `range` | `[min, max]`, the values it may take. Required. |
| `wrap` | As for a drag (section 15.9). By default `false`. |
| `snap` | When the viewer lets go, the value is rounded to `min` plus a multiple of this. By default 1. It must be above 0. |
| `pad` | How far round the handle as drawn a touch still takes hold of it, in drawing units (section 15.9). By default 24. |
| `label` | An entry: the handle's name, for a person who hears it (section 15.9). Required. |
| `reads` | An entry: the handle's value as read aloud, filled with the values at that moment (section 15.9). Required. |
| `actions` | Actions of the kinds a step has, played as the part opens, on the picture that do it with me ends on, with `say`. They may `set` a `vars` value other than `bind`, such as the scale of the picture, and show or put away what is drawn, such as the handle and the parts that do not follow `bind`. A `set` of `bind` is a `schema` error. |
| `goals` | An array of goals, at least one. Required. |
| `done` | A line said when every goal is met. |

A goal has these keys:

| Key | Holds |
|---|---|
| `say` | The line that asks for the goal, said as it opens, as an act's `say` is its instruction. Required. |
| `when` | A truth value of the `vars`, checked when the viewer lets go. Required. |
| `show` | The value Show me takes the handle to, evaluated when Show me is used, with the values then, so that it may go to the nearer of two places. It must lie in `range`, on a place of rest, and meet `when`. Required. |
| `near` | A number of units of the value, above 0. A release that does not meet the goal, within `near` of its `show`, glides there and meets it. |
| `done` | The line said when the goal is met, as an act's `done` is. |

`was` is a local of a goal's `when`, `show`, `say` and `done`: the value of `bind` as the goal opened,
as `left` is a local of a `tooMany` line (section 15.4). A goal that depends on which way the viewer
came, such as asking for the other side of a value, is written against `was`. `was` is reserved
(section 3).

Everything drawn from `bind` follows it as it is dragged, since `bind` is a changing value (section
9.7). A text that shows `bind`, or a value that follows it, shows `round(...)` or `floor(...)` of it
(section 14.3), and the handle is drawn from the value itself and not from a rounded one, which a drag
could not move (section 15.10). The viewer takes hold of the handle and moves it as section 15.9 reads
it; the value follows the finger smoothly, and is rounded by `snap` when the viewer lets go. A goal is
checked when the viewer lets go, once, with the rounded value. A release that meets no goal says no
line, gives no hint and counts nothing; the handle stays where it was let go, and Show me is offered
throughout. A release made while a goal's line is said is judged when the line ends, as section 15.9's
`early` judges one, so that no line is cut short by the line that says a goal is met; What if? has no
`early`, since the viewer may move the handle while a line is said.

The picture holds still while a goal's line is said, and through the beat after a goal is met; then the
next goal opens by itself, and after the last, `done` is said, if there is one, and try one waits for the
viewer. A goal that is met as it opens is not met until a release meets it, and the reader warns of it
(section 15.10).

What if? has no watched form. A player that reads `input.drag` and does not offer it leaves the part
out and tells whoever plays it which capability it lacks (section 2.3). A document that conforms with
`whatIf` is still played, in its other parts, by that player. A player that does not read the
capability refuses the document, as for every capability.

A What if? gives no `axis` or `per`: the direction of the drag and the units it moves by are read from
the drawing, and each of those keys is a `schema` error.

### 15.7 `why`

`why` has `say` (required), `actions` and `hold`. It is offered only while its step is paused. It
plays over the step's still picture as a step would, and when it is closed the step's picture and
line return as they were. It is not a step, and its effects do not last.

### 15.8 The player in this repository

The package's guided player plays a document's watched part, do it with me with both inputs, What
if?, and try one, on the problems section 5.5 picks. The app that plays it says how many times the
viewer has done the explainer, and the viewer does that many of the last steps that can be done. It
does not yet play `why` (section 15.7), and it refuses a document whose `tally` names a role that is
not an operation's. It plays the input `drag` (section 15.9) for one touch or mouse at a time; the
handle's `label` and `reads`, for a person using a screen reader, are offered by the view of the
player, for a drag act while it waits for the viewer and for What if? while a goal is open.

What if? is played from the do-it-with-me problem, with the steps the viewer does done right. Its
`actions` play first, on the picture those steps leave, and the first goal's line is said when they
have played. The viewer may take hold of the handle while a goal's line is said; a release made then
goes to its place of rest and is judged once the line ends, with `near` and `when` as for any release.
The handle is offered to a screen reader once the goal's line has been said, and a check judges it as
a release does. A goal's `show` is reached by a glide that takes 0.3 seconds and 0.02 seconds for each
place of rest it passes, to at most 1.5 seconds, on the style's `travel` easing; a release caught by
`near` glides the same way. With motion reduced the opening, the catch and Show me show their end at
once. A goal that has no `done` says nothing as it is met, and the last goal's `done` is said as one
line with the part's `done`.

The guided player can be made without offering the input `drag` (section 2.3). It then plays each
step that asks for a drag as watched, leaves What if? out, and reports the capability it lacks
(`GuidedDocument.lacks`). It does not play do it with me or What if? in a wording that lacks the
entries that part says (section 14.5), nor with the `skippable` playback, which plays only the
watched part (section 17).

### 15.9 A drag: the capability `input.drag`

A step whose `act` has `input: "drag"` asks the viewer to move a *handle*, an instance that follows a
`vars` value, until the value is right. The viewer takes hold of the handle and moves it, and the
player changes the value so that the handle follows the finger; everything that follows the value
moves with it (section 9.7). A document that uses a drag lists `input.drag` and `drawing.follow` in
`requires`. A player that reads `input.drag` and does not offer the input plays the step as watched
(section 2.3). What if? (section 15.6) takes hold of its handle and follows the finger by the reading below.

| Key | Holds |
|---|---|
| `handle` | The selection the viewer may take hold of, one instance at a time. Required. At least one of its instances must follow `value` (section 9.7), directly or through a `let`; otherwise the drag would move nothing, which is a `ref` error. |
| `value` | The name of a `vars` value, which starts as a number and which the drag changes. Required. |
| `range` | `[min, max]`, the values it may take. Required. |
| `wrap` | `true` if the range is a cycle: past `max` the value goes on from `min`, and below `min` from `max`. It may be `true` only where the drawing is the same at both ends, which is an `eval` error where it is not. By default `false`: the value stops at the ends. |
| `snap` | When the viewer lets go, the value is rounded to `min` plus a multiple of this. By default 1. It must be above 0. |
| `early` | `true` if the viewer may take hold of the handle and move it while the instruction is said (below). By default `false`: marks made while the instruction is said are ignored. |
| `right` | A truth value of the `vars`, checked when the viewer lets go. By default the value is right when it equals the `to` of the step's one `set` of `value`. |
| `pad` | How far round the handle as drawn a touch still takes hold of it, in drawing units. By default 24. |
| `label` | An entry: the handle's name, for a person who hears it ("the short hand"). Required. |
| `reads` | An entry: the handle's value as read aloud ("pointing to the 8"), filled with the values at that moment. Required. |
| `say`, `begin`, `then`, `done`, `misses` | As for every act (sections 15.2 to 15.4), with the misses below. |

`targets`, `need`, `many`, `order`, `bind`, `keep`, `ink`, `tally` and `interrupts` do not apply to a
drag; each is a `schema` error on one. Conversely, `handle`, `value`, `range`, `wrap`, `snap`, `right`,
`label`, `reads` and `early` are keys of a drag alone, and are a `schema` error on a stroke or a tap. A drag
needs exactly one `set` of `value` in its step, whose `to` is the value that is right, or a `right`
that says which values are; with neither, or with more than one `set`, the act is a `schema` error.
`then: "watch"` plays the step's own actions from the current state, and the `set` has nothing left
to do.

*Reading the drag.* The document does not say along what the handle moves: its path is whatever the
handle's keys make of the value. A hand turned by an expression of the value moves round its pivot, a
bar whose end names the value moves along a line, and a point whose `at` names two expressions of the
value moves along that curve. A player reads it from the drawing:

1. A touch takes hold of the handle when it lies within `pad` of the handle's drawn shape (the area a
   shape fills, the stroke of a line), not of its bounds. Where it lies within `pad` of the handle and
   of another instance that a `misses` key selects, the handle wins; otherwise the nearer drawn shape
   does. The *grabbed point* is the point of the handle's outline nearest the touch, kept as a place on
   the outline so that it moves with the handle however the document draws it. The *kept place* is
   where the touch lies relative to the grabbed point, as the handle was taken: the vector from the grabbed
   point to the touch. It is kept for as long as the touch holds the handle, and it moves with the handle as
   the grabbed point does. Where the grabbed point turns about a fixed point (item 3), the vector turns with
   it, by the angle the grabbed point has turned, so that a hand keeps its angle to the finger; for any other
   handle, which slides or moves along a curve or changes shape, the vector is kept unturned.
2. As the finger moves, the value becomes the one nearest the current value at which the grabbed point
   is where the kept place puts it for the finger: the finger is at the grabbed point plus the vector as
   it is then carried. The grabbed point is therefore held by the finger and not brought under it, so a
   handle taken inside its shape, or from within `pad` of it, does not jump when it is taken, and a handle
   that turns does not drift from the finger as it goes round. Choosing the nearest to the current value, and not the best anywhere,
   keeps the reading continuous: a hand that looks the same at two values is followed from the one it
   is at. Everything that follows the value is drawn with it at once.
3. Where the grabbed point turns about a fixed point (the handle's `pivot`, where only its `turn`
   follows the value), a finger within 40 units of the pivot does not change the value.
4. With `wrap` the value is taken round the cycle; without it the value stops at `min` or `max` while
   the finger goes on.

*Letting go.* The value follows the finger smoothly and is not stepped. When the viewer lets go, it is
rounded by `snap`, the handle glides there in 0.15 seconds (at once with motion reduced), and `right` is
checked once, with the rounded value, not while the viewer drags. A right drag ends the step: `then`
plays, then `done`. The value after a right drag is held as a value that a `set` leaves is held
(section 9.7), and the next step is evaluated with it as it begins. With the default `right` that is
the `set`'s `to`, so the steps after are as in the watched part. Where `right` admits other values and a
later step's `set` of the value goes to a number that names a parameter the step's own `set` names and
`right` does not, the later step goes on from the value the viewer left and arrives at the one the
parameter gives; a reader warns of it (section 15.10).

*Misses.* A drag that is let go somewhere other than right is a miss, said in a kind line and never with
a mark or sound of failure. The kinds, in the order they are tried:

| Key | The drag |
|---|---|
| a selection | It took hold of an instance of that selection instead of the handle; the handle does not move. |
| `tap` | A tap on the handle, where a drag is asked for: a touch that took hold of it, moved less than 14 units and was let go at the place of rest it began at. |
| `nothing` | A touch that took hold of nothing, moved like a drag (beyond 14 units) and was made by one finger on the drawing. |
| `short` | Let go between where it began and the right value, in the direction of increasing value, and at least two places of `snap` short of it. It is said as a hint: it does not count as a miss, and Show me is not offered for it. A value one place short of the right one is a `place`, which says where the handle points. |
| `place` | Any other value. |

A line is filled with the values as the viewer let go, so that `place` can say where the handle points.
The handle stays where it was let go, so that the viewer goes on from there. A touch that has taken hold of
the handle and is let go at a place of rest other than the one it began at moves the handle there, however
short its travel, so that a handle whose places of rest are nearer together than 14 units can be moved by
one place; only a touch that took hold of nothing must travel 14 units to count as a drag. A touch that is let
go where it took hold, with no change of value, is a `tap` if it moved less than 14 units, and is otherwise
ignored. The value is rounded by `snap` as for any release, so a finger moves the handle only by carrying it
at least half a place from where it took hold. A `misses` key selects a selection, as in section
15.4, except `tap`, `nothing`, `short` and `place`, which are kinds of a drag; `stroke`, `tooMany`,
`order` and `slip` are not kinds of a drag and are a `schema` error in one. A selection must not select the
handle (an `eval` error). After a second miss, a player offers to show the step, as section 15.4 says.

*Show me.* Showing a step with a drag plays it as in the watched part from the current state: the `set`
runs from the value the viewer left to its `to`, so the handle turns on, or back, from where it is
rather than jumping to the step's start first. With motion reduced it shows the finished picture. The
step then counts as shown, as for a stroke or a tap.

*Early.* Where the viewer would hold the handle while being told what to do with it, as a child holds the hands
of a toy clock while a teacher speaks, an act may set `early: true`. The viewer may then take hold of the handle
and move it while the instruction (`say`) is said, once any move of the camera to the step's shot (section 12.5)
has ended. Letting go snaps the value and the handle glides there as above; nothing is checked, no miss or hint is
said, and the instruction is said to its end. A tap on the handle, and a touch that takes hold of nothing, are
ignored while the instruction is said, as without `early`. When the instruction ends: a touch that still holds the
handle is checked when it is let go, as above; otherwise, where the viewer has not changed the value since the step
began, nothing is checked and the step waits; and otherwise the value the handle rests at is checked once, exactly as
letting go there would be, so that a right value ends the step (`then` and `done` play) and any other is the miss or
the hint of section 15.9. A right value set early is therefore not acknowledged until the instruction ends. With
`early`, taking hold of the handle while a miss's line or a hint is being said silences that line and puts the
note away, and the release is checked at once. A player that offers the handle to a screen reader (below) does not
free it early: the instruction is said first, so that the handle's announcements do not talk over it. Show me,
`then` and `done`, and every other input, are as without `early`. A player that does not read `early` waits for
the instruction, as it does without the key.

*Touch and speech.* A drag is a one-finger gesture. A player follows one touch at a time, by identity,
and ignores a second one. The handle is also reachable without a touch: for a person using a screen
reader it is an element named by `label` whose value is `reads`, moved by one `snap` at a time, and the
step is checked when the person activates it, which stands in for letting go. A handle that a finger
cannot take hold of, or whose places of rest are too close to tell apart, is a `touch` warning
(section 15.10).

### 15.10 What a reader finds in a drag

A reader reports the following, in addition to the structure of section 15.9. The findings that
evaluate the document do so for each sample, and carry the problem's values (section 21); they are made
at the shape of the narrowest area that `areas` declares, with its longer side taken as 800 points, or at
the shape of the layout's own picture where there is no `areas`.

| Finding | Code | Severity |
|---|---|---|
| `handle` has no instance that follows `value`, directly or through a `let`. | `ref` | error |
| `value` is not a `vars` value, or does not start as a number; `input.drag` or `drawing.follow` is not in `requires`. | `ref`, `capability` | error |
| The step has no `set` of `value` and no `right`; or more than one `set` of it. | `schema` | error |
| `range` has no length, or `snap` is not above 0. | `eval` | error |
| The `set`'s `to` lies outside `range`, or is not `min` plus a multiple of `snap`, so that the right value cannot be reached. | `eval` | error |
| `wrap` is `true` and the drawing of the instances that follow `value` at `min` differs from that at `max`, so that going round would jump. | `eval` | error |
| At the step's start the value already satisfies `right`. | `eval` | warning |
| The handle is drawn the same at the value the step starts at and at a quarter of a place of `snap` from it, so that a drag cannot move it: it is drawn from a rounded value. | `eval` | error |
| A text that follows `value` cannot be shown at a value half way between two places of rest, which a drag passes through: it shows `value`, or a value that follows it, and that is not a whole number there (section 14.3). | `eval` | error |
| The far end of the handle (its point furthest from its pivot) doubles back on its own path over the range, so that a drag could not tell two nearby values apart. A hand that turns the same way throughout does not, though it passes the same place again. | `eval` | warning |
| The capsule of the handle (its drawn shape grown by `pad`) is narrower than 44 points, or two places of rest of its far end are nearer than 44 points. | `touch` | warning |
| The capsule of an instance that a `misses` key selects overlaps that of the handle as the step begins, further from the handle's pivot than 40 units and a `pad`. | `touch` | warning |
| A `misses` key selects the handle. | `eval` | error |
| `label` or `reads` is missing; `reads` fills to the same text at two places of rest where the handle is drawn differently. | `schema`, `wording` | error, warning |
| A `right` that admits values other than the `set`'s `to` while a later step's `set` of the value names a parameter that the step's `set` names and `right` does not. | `eval` | warning |
| A drag in a step whose shot is tilted or on a plane (as for every act, section 15.2). | `capability` | error |

### 15.11 What a reader finds in a tap or a stroke

A reader reports the following for an act whose input is `tap` or `stroke`, in addition to the structure of
section 15.2. Each step is opened for a sample after the steps before it that the viewer does are done right, so
that its targets are those the viewer would meet. The findings carry the problem's values (section 21) and are
made at the shape of the narrowest area that `areas` declares, with its longer side taken as 800 points, or at the
shape of the layout's own picture where there is no `areas`, in the shot the viewer acts in (`doShot`, or the
step's `shot`), whose camera enlarges what it frames. An act is reported once for each finding, from the first
sample that has it. The reader judges three of the document's samples: the first, the last and the one between
them. The `order` finding below compares them with one another.

| Finding | Code | Severity |
|---|---|---|
| A target of a tap, with its `pad` all round, or a target of a stroke, grown by 4 all round (section 15.3), is narrower than 44 points in either direction. | `touch` | warning |
| Two targets of a tap act have bounds that overlap as the step begins, so that a tap where they overlap takes the one whose middle is nearer, which the viewer may not mean. | `touch` | warning |
| `need` is more than the number of targets, so that the step is done at the number of targets (section 15.2). `need` is evaluated at the values of `vars` the document starts with and the `bind` of the steps before it. | `eval` | warning |
| A `misses` key selects an instance that is also a target, so that a mark on it takes the target and never falls under the miss. | `eval` | warning |
| A selection that `order` names selects no instance for one sample, and the act's instruction (`say`, or else the step's line) is the same text as for another sample where that selection selects some, so that the instruction very likely names pieces that are not there. The finding names the step, the selection and the first such sample. | `wording` | warning |

A player reads a mark as sections 15.3 and 15.4 say. A tool that makes a mark at a point, along a path, or on an
instance, and reports whether the step takes it, which target, what the step says and plays, the tally and whether
the step is done, is how an author checks an act before a viewer meets it (the helper protocol's `step.mark`).

### 15.12 What a reader finds in a What if?

A reader reports the findings of section 15.10 for What if?'s handle, with `bind` for `value`, except the spacing of the places of
rest, which it does not judge: a number shown tells the viewer where the handle is, and `near` widens a goal.
The findings that evaluate the document do so for each of up to three samples, the first, the last and the one
between them, on the sample's do-it-with-me problem (section 5.5) as the viewer meets it, with the steps the viewer
does done right, and What if? opened by its `actions`. They carry that problem's values (section 21). A goal is
judged in turn, each one met by Show me, with `was` the value as the goal opened.

| Finding | Code | Severity |
|---|---|---|
| A key of section 15.6 missing, unknown or of the wrong kind; `axis` or `per` given. | `schema` | error |
| `bind` is not a `vars` value that starts as a number; `input.drag` or `drawing.follow` is not in `requires`. | `ref`, `capability` | error |
| `handle` has no instance that follows `bind`, directly or through a `let`. | `ref` | error |
| The handle is drawn the same at the value it starts at and at a quarter of a place of `snap` from it, so that a drag cannot move it (section 15.10). | `eval` | error |
| The handle is not drawn (its opacity is under 0.05) when `actions` have played. | `eval` | error |
| A text that follows `bind` cannot be shown at a value half way between two places of rest (section 15.10). | `eval` | error |
| `actions` sets `bind`, or has an action that would be a `schema` error in a step. | `schema` | error |
| A goal's `show` is outside `range`, is not `min` plus a multiple of `snap`, or does not meet the goal's `when`, so that Show me would not meet the goal; or a goal's line cannot be filled. | `eval` | error |
| A goal is met as it opens, on the path where each goal before it has been met by Show me. | `eval` | warning |
| `near` is not above 0. | `eval` | error |
| A text visible when `actions` have played, or a line of the part or of a goal, shows a parameter that `bind` starts from, directly or through a `let` that does not name `bind`, so that it would show the start while the value changes. | `eval` | warning |
| The handle's capsule (its drawn shape grown by `pad`) is narrower than 44 points, at the shape of the narrowest area that `areas` declares with its longer side taken as 800 points. | `touch` | warning |
| `label` or `reads` is missing; `reads` fills to the same text at two places of rest where the handle is drawn differently. | `schema`, `wording` | error, warning |
| What if? is played in a shot that is tilted or on a plane: the shot the last step leaves, or the one `actions` frame. | `capability` | error |

## 16. Style

### 16.1 Roles

A *role* names a colour by its meaning. The *neutral* roles are `paper`, `sheet`, `text`, `muted`,
`line`, `pencil` and `onResult`. An *operation* role has three values: `fill`, `ink` (for strokes and
text, with at least 3:1 contrast against the sheet) and `soft` (a pale tint). Where a document names
a role, it may name an operation role's value as `role.fill`, `role.ink` or `role.soft`; an
operation role named alone is its `ink` for a stroke or text and its `fill` for a fill.

The standard style defines the operation roles `subtract`, `trade`, `result`, `add`, `multiply`
and `divide`. A document names the neutral roles and `result` in any case, and the others when it
requires `components.arithmetic` (section 2.3), in every profile. A document's own colours (section
16.5) are named in the same keys and have the same three forms. A document names a role in each
appearance it is made for (section 16.6). A document does not define a role in its `style`; in the
`maths` profile it may change the colour of an operation role (section 16.7).

### 16.2 The standard style

The standard style is the file `Sources/ChalkScript/Resources/style.json` of this repository. Its
keys are those of a document's `style` (below), with `"format": "explainer-style"` and `"version":
1`. There is one standard style; a player uses it unless it is given a replacement whole, and a
document's `style` overrides values of whichever style the player uses (section 16.3). A style
profile is a file of the same form with one more key (section 16.4).

| Key | Holds |
|---|---|
| `palette.light`, `palette.dark` | Each role's colour, as `#RRGGBB`; an operation role as `{fill, ink, soft}`; and `suggested`, the colours a profile offers (section 16.4). |
| `easings` | Named curves, each a CSS cubic Bézier `[x1, y1, x2, y2]` with `x1` and `x2` from 0 to 1. `linear` always exists and cannot be redefined. |
| `motion.durations` | Default seconds by kind: `appear`, `draw`, `fade`, `travel`, and `lag` and `hold`, which a document's timing does not use. |
| `motion.easings` | The default curve, by name, for `appear`, `draw`, `fade` and `travel`. |
| `motion.camera` | `at`, `duration`, `easing`, `margin` and `dim` (sections 10 and 12.5), and `lens` (section 10.3): the vertical angle of view of a camera seen in space, in degrees from 10 to 120, by default 40. A document may give `lens`, which needs `drawing.planes`. |

A curve's eased value at progress *x* is the *y* of the Bézier from (0, 0) through the two handles
to (1, 1) at that *x*, exactly 0 at 0 and exactly 1 at 1.

### 16.3 A document's `style`

A document's `style` has the keys of the standard style except `palette`, `format` and `version`,
each optional: `easings` and `motion`. A value it gives replaces the value at the same path; a value
it omits keeps the style's. It has one key of its own, `overrides` (section 16.7). An unknown curve name is an error. A `style.palette` is a `schema` error
that names `colours`: a document's colours are named under `colours` (section 16.5), not given in
`style`.

### 16.4 A style profile

A *profile* is a style file (section 16.2) with one more key, `profile`, and is read over the
standard style, so it gives only what differs. A reader bundles the files of the profiles it has, in
`Sources/ChalkScript/Resources/profiles/`. A later profile is a new file in the same form, and the
format does not change.

| Key | Holds |
|---|---|
| `profile.id` | The name a document declares: two or more lowercase letters, such as `maths`. |
| `profile.title` | A short name for people. |
| `profile.fixed` | The roles whose meaning the profile fixes, each with a sentence saying what it means. |
| `profile.overrides` | `explained` or `free`: whether a change of an operation's colour in one document is explained to the person who asks and recorded with the request, or made with neither (section 16.7). |
| `profile.motion` | `rules` or `advice`: whether a breach of a motion rule about what a learner can follow (sections 10.4 and 13.15) is an error or a warning, with the code `motion` (section 21). A file that does not give it is read as `rules`; an unknown value is listed with its path and read as `rules`. |
| `palette.light.suggested`, `palette.dark.suggested` | Named colours, each one `#RRGGBB` value, offered as the first choice when a person asks for colours without naming them. As for an operation role, the ink is also the fill, and the soft form is the ink at 16% over the light sheet and 18% over the dark sheet. |

Two profiles are bundled. `maths` fixes the six operation roles (`subtract` taking away, `trade`
trading or regrouping, `result` the answer, `add` adding or joining, `multiply` groups of, `divide`
sharing), offers no suggested colour, and takes the motion rules as rules. `open` fixes none, suggests
`orange`, `green` and `purple`, and takes the motion rules as advice. The rules a player needs in order
to draw a document are errors in every profile; so is Reduce Motion's showing of stills and cuts,
which no profile changes.

### 16.5 A document's profile and colours

A document's top-level `profile` names the profile it is made for. A document that declares none is
made for `open`. A profile the reader does not have is a `ref` error that names it, so that a player
never draws a document under another profile.

A document's top-level `colours` gives each colour of its own a name that is not a role of the
style (section 3's pattern) and either a value written `#RRGGBB` under `light` and under `dark` for
each appearance the document is made for (section 16.6), or `suggested`, the name of one of its
profile's suggested colours, which has both, and `cue`, a sentence saying what
tells the colour's marks apart without colour, such as length, width or place. The name is then used
in every key that takes a role (sections 9.2, 9.3, 13.5 and 13.10), as `hour`, `hour.fill`,
`hour.ink` or `hour.soft`. A colour has one value for fill and ink, and its soft form is derived as
a suggested colour's is.

```json
"profile": "open",
"colours": {
  "hour": {"light": "#CF6900", "dark": "#FCA200", "cue": "the short, wide hand"},
  "minute": {"suggested": "purple", "cue": "the long, thin hand"}
}
```

The reader reports the following as `colour` warnings (section 21), each in plain words with the
measurement after it, and none stops a document playing. The checks are made in each appearance the
document is made for (section 16.6), and in no other. Colours compared are those the document
draws: the roles it names and the roles the format gives by default. A colour that already has a
contrast warning in one appearance is not also compared there.

A colour is held to a check by how it is drawn. It is drawn as a *stroke or text* where it is the
ink of a text element or one of its runs, a line, an arrow, an outline or a shape's `ink`, a `tag`
or a `tint`, or an `act`'s `ink` or `tally`, or where it is taken in a form other than `fill`; as a
*tint* where a `tint` names it, which draws the run's text in it over its soft form; and *only as a
fill* where every use of it is a shape's `fill`, or `fill` form, or a shot's `backdrop`. A colour drawn
nowhere is held as a stroke. A colour drawn only as a shot's `backdrop` (section 10.3) takes the sheet's
place, so it is not held to the sheet, though it is compared with the other colours drawn.

| Check | Warning |
|---|---|
| A colour drawn as a stroke or text keeps less than 3:1 contrast with the sheet, in an appearance the document is made for | The message names the contrast and the nearest colour that passes. |
| A colour named in a `tint` keeps less than 3:1 contrast on its own soft form | The same, naming the soft form. |
| A colour drawn only as a fill is under 20 from the sheet in CIELAB, with normal vision or a simulated deficiency (below) | The message says that it is drawn only as a fill and is close to the sheet, with the measurement and the nearest colour that stands apart. |
| Two colours drawn, one of them the document's own, are under 20 apart in CIELAB (D65, CIE76), with normal vision or a simulated protanopia, deuteranopia or tritanopia (Machado, Oliveira and Fernandes 2009) | One warning for the pair, naming both, the appearance and the condition. |
| Two colours drawn are the same value in every appearance the document is made for | One warning, saying that they are one colour under two names, and naming the one the format also draws, which is an operation's colour or a role of the style, when there is one. |
| A step names a colour of the document's own and also draws an arithmetic operation's colour (`subtract`, `trade`, `add`, `multiply` or `divide`, named or by default) that the document does not change | One warning for each colour and step, at the colour's path, which says that the colour may stand for the operation while its other marks keep the standard one (section 16.7). |
| In the `maths` profile, a colour is under 20 from an operation colour with normal vision | The colour may be read as that operation. |
| A colour has no `cue` | The message says what a cue is. |

A value that is not `#RRGGBB`, a colour with neither or both forms, a colour without a value for an
appearance the document is made for, and a suggested colour the profile does not have are errors.

### 16.6 The appearances a document is made for

A document is drawn in one of two *appearances*, `light` and `dark`, each with its own palette
(section 16.2). `appearances` lists the appearances the document is made for, as an array of unique
names with at least one. A document without it is made for both. A name other than `light` and
`dark`, an empty array and a repeated name are `schema` errors.

A player is asked to draw in an appearance, usually the device's. If the document is made for it,
the player draws in it. Otherwise the player draws in the appearance the document is made for, and
says so to whoever asked (section 18). Anything the player draws round the drawing, such as a
caption and controls, is drawn in the same appearance. A player never derives a colour for one
appearance from a colour given for another.

A colour of the document's own (section 16.5) gives a value for each appearance the document is
made for. A value for another appearance may be given; it is not checked and not drawn. The reader's
`colour` checks are made in each appearance the document is made for, and in no other.

```json
"appearances": ["dark"],
"colours": {
  "hour": {"dark": "#FF924A", "cue": "the short, wide hand"}
}
```

### 16.7 Changing an operation's colour in one document

In a profile whose `overrides` is `explained`, which of the bundled profiles is `maths`, a document
may change the colour of a role the profile fixes. It does so under `style.overrides`, one entry for
each role changed:

```json
"profile": "maths",
"style": {
  "overrides": {
    "subtract": {"light": "#995DE1", "dark": "#C67EFF", "asked": "Make taking away purple, like our worksheets."}
  }
}
```

| Key | Holds |
|---|---|
| `light`, `dark` | The colour, written `#RRGGBB`, for each appearance the document is made for (section 16.6). As for a colour of the document's own, the one value is the fill and the ink, and the soft form is derived. |
| `asked` | Required in a profile whose `overrides` is `explained`. The request of the person who asked for the change, in that person's words where possible. |

The change is for a person to ask for, after being told why the colour is fixed: the operation
colours are the same in every explainer of the profile, so that a learner who knows what one means
can rely on it, and they are chosen and checked so that people with a colour-vision deficiency can
tell them apart. `asked` records that request, so that a later author finds the reason beside the
change. An author does not use an override to colour something that is not an operation; that is a
colour of the document's own (section 16.5). Nor does an author use a colour of the document's own
to change an operation's: a cross-out, a tally or a box that the format draws by default keeps the
operation's colour, so the marks of one operation would have two. The reader warns of a step that
does this (section 16.5).

The reader reports each entry as an `override` warning (section 21) at its path, which names the
operation and says why its colour is normally fixed, so that every check of the document tells
whoever made it. The overriding colour is held to the `colour` checks of section 16.5 as a colour of
the document's own is, at the entry's path, beside every other colour the document draws; it is
compared with the colours of the other operations, and not with the standard colour it replaces. An
overridden role is drawn in its colour wherever the role is drawn, by name or by default (a
cross-out, a tally, a box).

An entry without `asked`, or with an empty one, an entry without a value for an appearance the
document is made for, a value that is not `#RRGGBB` and an entry for a name the profile does not fix
are `schema` errors.

In a profile whose `overrides` is `free`, which of the bundled profiles is `open`, a document may
change the colour of any of the six operations in the same way, with no explanation to give. The
entry has `light` and `dark`; `asked` is optional and, when given, is a string. The reader reports
no `override` warning, and a player draws the colour as for `maths`. The `colour` checks of section
16.5 apply to its values as to any colour of the document's own, except the comparison with the
colours that `maths` fixes, which `open` does not have.

The override is part of the document, and so of its hash and its revision (section 19). A player
may draw an overridden role in the document's colour or in the standard colour; both conform. A
player that draws the document's colour draws the value for the appearance it draws in (section
16.6), and tells the viewer nothing of the change.

## 17. Playback options

The options are chosen by whoever plays the document, not by the document:

| Option | Values |
|---|---|
| `control` | `paced`: no step starts until the viewer asks, and no step is cut short. `skippable`: the viewer may finish a playing step at once and jump to any step, and only the watched part is played. |
| `counts` | `spoken` or `shown`. When shown, a `say` with `count: true` is neither spoken nor captioned; the drawing still shows the count. |
| `countPace` | A positive number, by default 1. A step marked `counts` is timed as written, and every time on its own timeline (its actions' starts, durations, staggers, gaps and fades, its `duration` and its `hold`) is then multiplied by it, so that a time given by `start()` or `end()` is not multiplied twice. The camera's lead is not. |

When counts are spoken, a step marked `counts` holds its clock at the start of its own timeline,
after any camera lead, until its own line has been heard, so that its first count follows the line.

`plays` maps `paced` and `skippable` to a wording name: the wording the document suggests for each,
for a player that has no choice of its own.

What a viewer sees and hears depends on the document's revision, the wording, the locale and these
options together. A review of a document names all of them.

## 18. State, stills and what a player is given

A player is given the document, a problem, a wording, a locale, the playback options and the size
of the drawing area, from which it finds the area it lays the document out for and chooses the
layout (section 8). When that area is not the one it was given, it says so to whoever gave it.
It is also given the appearance it is asked to draw in, from which it finds the one it draws in
(section 16.6); when they differ, it says so to whoever asked.

The *state* of the drawing is, for every instance, its opacity, progress, position, place, angle,
size, look, text, tint, and whether it is crossed out or ghosted, with the same for each cross-out;
and the values of `vars`, which at a moment of a step are those its `set`s give then (section 9.7). A group instance (section 9.6) has its own opacity, position, place, angle and
size, and each of its members its own state inside it. The state before the first step is given by the elements' keys and `start`.
A step plays from the state the previous step ended in, and its actions' selections are evaluated
against that state as it begins.

The *still* of a step is the state at its end: every action's end, including its marks. It is what
is shown when the step pauses, and what is shown in place of the motion when motion is reduced. A
step's marks are removed as the next step begins. Tags and pulses leave nothing in a still. A
still has each `vars` value that a `set` changed at its end, and so does a picture shown with motion
reduced. A value that a drag in do it with me leaves is part of the state the next step starts from
(section 15.9), and the still of a step has it. A still is seen through the camera of the step's last shot, which may be tilted
(section 10.3), so a still of a tilted shot is a picture in perspective.

## 19. The canonical form, the hash and the revision

The *canonical form* of a JSON value is its serialisation by the JSON Canonicalization Scheme (RFC
8785). The *hash* of a value is the SHA-256 digest of its canonical form's UTF-8 bytes, written in
lowercase hexadecimal; a *short hash* is its first 12 digits.

- The document's hash is the hash of the whole document. Its short hash is the `base` of a patch.
- A translated entry's `of` is the first 8 digits of the hash of its source entry.
- The *revision* of a document for a wording and a locale is the short hash of the document with
  `about` removed, `wording` reduced to that locale with only its `shared` section and that wording,
  and `notes`, `maxLength` and `of` removed from every entry left; an entry then left with only
  `text` is written as that string. A change to another language or another wording, to a note for
  translators, or to formatting leaves the revision unchanged.

How a document is laid out as text is not part of its meaning. A tool that writes a document should
keep the author's layout and key order where it can, so that a line in a stored file stays where it
was from one edit to the next.

## 20. Patches

A document is edited by a *patch*: an object with `base`, the short hash of the document it was
made against, and `ops`, a JSON Patch (RFC 6902) array of `add`, `remove`, `replace`, `move`, `copy`
and `test` operations.

- A patch whose `base` is not the document's current short hash is refused, and the refusal gives
  the current short hash, so an edit made meanwhile is never overwritten unseen.
- No operation may have the path or `from` `""`, `/format` or `/version`.
- A patch is atomic. The operations are applied in order to a copy. If any fails, or the result has
  an error (section 21), nothing changes and the refusal lists why. Warnings do not refuse a patch.
- An accepted patch's result gives the new short hash and the number of findings of each severity.
  It does not need to return the document.

A tool reading part of a document addresses it by JSON Pointer, so that an agent can read one step
or one locale without the rest.

## 21. Findings

A reader and a validator report *findings*. Each has:

| Field | Holds |
|---|---|
| `severity` | `error` or `warning`. |
| `code` | What kind of finding, below. |
| `path` | A JSON Pointer to the value at fault, as deep as can be named. |
| `at` | For a finding inside an expression or an entry's text: the offset, in Unicode code points from 0, at which it was found. |
| `values` | For a finding made by evaluating the document: the problem's values. |
| `time` | For a finding at a moment of a step: the time on the step's clock. |
| `message` | One sentence. |

| Code | Finding |
|---|---|
| `json` | The file is not JSON, is not an object, or has a duplicate key. Its path is that of the object with the duplicate key, or empty, and its message gives the line and column. |
| `format` | `format` is missing or is not `chalkscript-explainer`. |
| `version` | The major version is not implemented (error), or the minor version is newer than the reader's (warning). |
| `capability` | A required capability is not implemented, or one used is not required, a `z` that names a changing value and an element's `opacity` among the uses of `drawing.follow`, an act with the input `drag` and a `whatIf` among the uses of `input.drag` and of `drawing.follow` (sections 15.9 and 15.6), and a What if? in a shot that is tilted or on a plane (section 15.12). |
| `schema` | A missing key, a value of the wrong type, an unknown verb, kind or input, or a name that does not match its pattern. A drag with a key of a stroke or a tap, a stroke or a tap with a key of a drag, and a drag with no `set` of its value and no `right`, or with more than one `set` (section 15.9). A What if? without a key it requires, with `axis` or `per`, or whose `actions` set `bind` (section 15.6). |
| `unknown` | An unknown key (warning). |
| `ref` | A reference to a step, action, element, run, part, shot, layout, entry, `vars` value (a shot's `follow` and a drag's `value` among them), role, curve or profile that does not exist, or a drag's or a What if?'s handle that follows no value it changes, or to a suggested colour its profile does not have. A mark that an action waits for (section 12.6) that no line of its step has in a wording of the source locale, or that is in more than one. A shot's `follow` of a value that no step playing in the shot changes is a warning. |
| `expr` | A syntax error, unknown name, unknown function, wrong arguments, or a cycle. |
| `touch` | A handle that a finger cannot take hold of or tell from its neighbours, or a handle whose capsule overlaps another's (section 15.10); a What if?'s handle whose capsule is under 44 points (section 15.12). A target of a tap or a stroke that a finger cannot take, or two targets of a tap that overlap (section 15.11). Always a warning (EXP-18). |
| `wording` | A placeholder that cannot be filled, a typed numeral, a spoken form that cannot be derived, or an entry in both `shared` and a wording; a mark that is malformed, is twice in a text, is in a `visual` entry or a phrase, or is in the shown text but not the spoken (errors); a translation, form or case that lacks a mark an action waits for (a warning); a drag's or a What if?'s `reads` that gives the same text at two places where the handle is drawn differently (a warning); an act whose `order` names a selection that is empty for a sample where the instruction is the same text as for a sample where it is not (a warning, section 15.11). |
| `eval` | An evaluation error for a problem (section 6.6). One at a value that a `set` changes (section 9.7) names that value, and its `time` is the moment of the step at which the value is reached. A step in which a shot follows a value that changes more than once in the step, or frames no part or region, or in which a `frame` runs while the camera follows, names the step (section 10.4). A `frame` that starts with another or overlaps another, or starts before the change a following shot follows ends (section 13.15), names the step and both actions. A warning that two actions of a step start at one moment and wait for different marks (section 12.6) names the step, both actions and both marks, and has the `time` of the moment. The findings of a drag in do it with me that need a problem's values (section 15.10) are `eval` findings with the problem's `values`: the right value out of reach, a wrap that would jump, a step already right as it begins, a handle that folds back, a miss that selects the handle, a handle drawn the same at a place of rest and beside it, a text that cannot be shown between two places of rest, and a right that leaves a later step's parameter unfixed. The findings of a What if? that need a problem's values (section 15.12) are `eval` findings with the values of the do-it-with-me problem. A tap or a stroke whose `need` is more than its targets, and a `misses` key that selects a target, are `eval` warnings with the problem's `values` (section 15.11). |
| `motion` | A motion a learner may not follow (sections 10.4 and 13.15): a `frame` with another action running during it, or a wait for the voice inside it; a followed change with another action running, or shorter than the camera's move; a followed region that does not change steadily by a quarter, or whose share of the view does not (section 10.4). An error in a profile whose `motion` is `rules`, and a warning in one whose `motion` is `advice`, which gives the reason and says that the `maths` profile refuses it. It has the problem's `values`. |
| `range` | A problem outside the parameters' ranges. |
| `camera` | A warning for a step in which an instance that the camera does not dim lies at an edge of the picture, or is cut by it by a sliver (section 10.3). Its path is the step's, and its `time` is the step's clock at the moment of the instance that lies nearest the edge, or absent where that is the still. |
| `areas` | A declared shape at which another layout is chosen, a layout no entry names, a layout whose `size` has a shape outside the range declared for it, or a `suits` that depends on the area's size (warnings). |
| `colour` | A colour of the document's that may not be seen or told from another in an appearance the document is made for, that is the same colour as another under two names, that stands in for an operation's colour in a step that also draws it, or that has no `cue` (warnings; section 16.5). |
| `override` | An operation's colour that the document changes, in a profile whose `overrides` is `explained` (a warning; section 16.7). |
| `order` | An instance outside a group that overlaps, as drawn, a member of it that its own `z` would put on the other side of it, so that no layer of the group keeps both orders (section 9.6); two instances that overlap as drawn and change places in the draw order between two checked values of a change (section 9.7). Warnings. |
| `patch` | A patch refused: a stale base, a protected path, or an operation that failed. |

A validator adds its own codes for the checks it computes. One finding is written on one line as
severity, code, path, then `@` and the offset, the values in braces and `t=` and the time where they
apply, then a colon and the message:

```
error expr /steps/takeOnes/actions/cross/target @9: unknown name 'bo' (did you mean 'bO'?)
error eval /steps/takeTens/actions/cross/target {a: 20, b: 11}: ten[2] is outside ten (2 instances)
error wording /wording/en-US/everyday/skip @12: number {b} is followed by letters, so its spoken form cannot be derived
```

## 22. Conformance, and the files beside this reference

A document *conforms* when a reader finds no error in it. It is *sound* for a problem when nothing
evaluated for that problem fails. A reader conforms when it reports what sections 2 to 21 make an
error or a warning. A player conforms when, for a conforming document and a problem for which it is
sound, it lays the document out for the area section 8.2 gives, draws it in the appearance section 16.6 gives, and plays the steps, timing, camera, lines and interaction this reference defines, and
refuses what section 2 says it must refuse.

Beside this reference:

| File | Is |
|---|---|
| `explainer-1.0.schema.json` | The JSON Schema (draft 2020-12) of a version 1.x document. It checks structure and types; it does not parse expressions or resolve references, which a reader does. |
| `examples/subtraction.explainer` | Two-digit subtraction, trading a ten when the ones are too few, with two English wordings and do it with me. It uses a tall layout with the camera, and declares the shapes 0.6 to 1.35 (tall) and 1.35 to 2.2 (stage). |
| `examples/equal-groups.explainer` | Multiplication as equal groups, counted on group by group, with two English wordings and do it with me, in which the groups may be touched in any order. Its places are named values, which a tall layout replaces to stack the groups in rows; it declares the shapes 0.6 to 0.9 (tall) and 0.9 to 2.2 (stage). |
| `examples/oclock-and-half-past.explainer` | Setting a clock to an hour or to half past an hour, with one English wording and do it with me, for a child learning to tell the time. One value, the minutes after twelve, turns both hands. The learner drags the short hand to the hour, then the long hand half way round, within one hour, while the short hand follows; both drags may be taken hold of while the instruction is said (`early`). It uses the capabilities `drawing.turn`, `drawing.follow` and `input.drag` and colours of its own, and declares the shapes 0.9 to 1.35. |
| `examples/compare-tape.explainer` | A comparing word problem, "How many more or fewer shells did Maya find than Leo?", with one English wording, do it with me and What if?, for a child of about seven. Two bars start at the same place, the shorter is drawn on, dashed, to the longer one's end, and the dashed part is the difference. Its `kind` picks problems that ask the same question with a difference of the same shape (ten or more, a whole number of tens) and another size. In What if? the learner drags the end of Maya's bar by a grip, everything drawn follows, and three goals are set in turn: the bars the same, the dashed part exactly 10, and the question turned the other way, written against `was`. It is the one example with a What if?, and uses the capabilities `drawing.follow` and `input.drag`; it declares the shapes 1.35 to 2.2. |
| `check-schema.py` | Checks that the schema accepts the four examples and the clock of the studio's test fixtures, whose drag acts it changes one key at a time, and refuses documents with an unknown verb, a missing required key, a value of the wrong type, an `areas` entry whose `ratio` is not two numbers, an `appearances` that is not a list of `light` and `dark`, and a `set` with both `value` and `text` or with `value` and no `to`, a shot whose `follow` is not a name, and a plane without `at`, a plane tilted above 90 and a lens below 10. Run it with `python3 docs/format/check-schema.py`. It uses the `jsonschema` package when it is installed and otherwise a validator of the schema keywords it uses. |

## 23. Prior art

The format borrows from the following work. No code was copied from any of them.

- **`.ani`**, the document format of [Garinmckayl/anima](https://github.com/Garinmckayl/anima)
  (MIT licence). From it come detection by content with a declared format and version; required
  capabilities that a reader refuses rather than approximates; ids that never need escaping in a
  JSON Pointer, and collections as maps keyed by id; edits as atomic patches checked against a hash
  of the canonical document; findings with a code and a path; bounded expressions with no side
  effects; namespaced extensions that tools keep; and, for a later capability for imported artwork,
  a restricted list of path commands.
- **[wheresryan22/anatomy](https://github.com/wheresryan22/anatomy)** (MIT licence). From it come
  the principle that every number shown comes from the same small model that moves the parts, which
  `params` and `let` express, and its conventions for isometric drawing and exploded views (an
  assembly moved along a vector, staggered, and closed in reverse order), as the basis of a later
  capability.
- **glTF 2.0** ([Khronos](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)): the rule that
  a minor version does not change existing behaviour, and required extensions that a client which
  lacks them does not load.
- **Manim** ([Manim Community](https://docs.manim.community/)): an animation as a verb applied to an
  object for a run time with a rate function, and a staggered start across a group, which `each`
  and an action's stagger follow.
- **RFC 6901** (JSON Pointer), **RFC 6902** (JSON Patch), **RFC 8785** (the JSON Canonicalization
  Scheme) and **RFC 8259** (JSON), at [rfc-editor.org](https://www.rfc-editor.org/).
- **Unicode Technical Standard #35** ([unicode.org](https://www.unicode.org/reports/tr35/)): CLDR's
  plural categories and rule-based number spell-out, and Message Format's selection on a value
  with a catch-all, which `forms` and `select` follow.
- **BCP 47** ([RFC 5646](https://www.rfc-editor.org/rfc/rfc5646)) for locale tags, **CSS Easing
  Functions Level 1** ([W3C](https://www.w3.org/TR/css-easing-1/)) for cubic Bézier curves, and
  **FIPS 180-4** for SHA-256.

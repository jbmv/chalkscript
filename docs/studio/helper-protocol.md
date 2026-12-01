# The helper protocol, version 1

ChalkScript Studio is the macOS app in which an explainer is made. An agent in Claude's desktop app
or Claude Code reaches it through `chalkscript-mcp`, a small helper that the client launches and
speaks the Model Context Protocol (MCP) to over stdio. The helper keeps no state and reads no
document. It forwards each tool call to the running studio over a Unix domain socket, in the
protocol this document defines, and writes the studio's reply as a short tool result. The studio
owns every document, applies every edit and plays every step.

This document is written so that the studio's end can be implemented from it alone. The helper's
end is `Sources/ChalkScriptMCP`, and the library also holds an implementation of the studio's end
(section 10). The document format it refers to is defined in
[explainer-1.0.md](../format/explainer-1.0.md), cited below as "the format reference".

## Contents

1. The socket
2. Messages
3. A connection
4. Versions and extension
5. Errors
6. Methods
7. Findings
8. Timing, cancellation and a call that is cut off
9. What the helper does with each reply
10. The Swift interface
11. Connecting a client

## 1. The socket

The studio listens on a Unix domain socket (`AF_UNIX`, `SOCK_STREAM`) at

```
~/Library/Application Support/ChalkScript Studio/studio.sock
```

where `~` is the home folder of the user the process runs as, read from the user database
(`getpwuid`) rather than from `HOME`, so that both ends find the same path whatever environment
the client gives the helper. The helper takes another path from its `--socket PATH` argument, or
from the environment variable `CHALKSCRIPT_STUDIO_SOCKET`, in that order.

- The studio creates the folder with mode `0700` if it is missing, and the socket with mode
  `0600`.
- A socket file may be left at the path by a studio that quit without removing it. Before binding,
  the studio tries to connect to it: if that succeeds, another studio is running and this one must
  not take the path; if it fails, the studio removes the file and binds.
- The studio removes the socket file when it quits.
- The studio accepts a connection only from a process of the same user, which it checks with
  `getpeereid`. The helper connects only to a socket owned by its own user, which it checks with
  `lstat`.
- A path in `sockaddr_un` holds at most 103 bytes on macOS. A longer path is refused by both ends.

The location is outside any sandbox container, because the helper is launched by the client, not
by the studio, and must find the socket without knowing the studio's container. A studio that is
later sandboxed would need an exception for this folder, or both ends would move to an app group
container; either is a change of the default path, not of the protocol.

The helper treats a missing socket file, a path that is not a socket, and a refused connection
alike: the studio is not running.

## 2. Messages

Messages are JSON-RPC 2.0, one message per line: UTF-8 text, terminated by a line feed, with no
line feed inside it (a line feed inside a string is written `\n`). This is the framing of MCP's
stdio transport, which that specification recommends for custom transports over a byte stream.

- A request has `jsonrpc: "2.0"`, an `id`, a `method` and `params`, an object. The helper's ids are
  integers.
- A response has `jsonrpc: "2.0"`, the request's `id`, and either `result` or `error`. An `error`
  has an integer `code`, a `message` and optionally `data`.
- A notification has a `method` and no `id`. The helper sends none in version 1. The studio may
  send them, and the helper ignores them.
- An empty line is ignored, and a carriage return before the line feed is removed.
- A line longer than 32 MiB is discarded by the helper; the studio may set its own limit and answer
  such a line with a parse error.
- An object must not have two members with the same key. Both ends keep the order of an object's
  members and the text of every number as received, because a patch's values become part of a
  stored document (the format reference, section 19).

## 3. A connection

The helper opens one connection per tool call:

1. It connects, and sends `hello` with id 1.
2. It waits for the reply to `hello`.
3. It sends the call's request with id 2.
4. It waits for the reply, then closes the connection.

The studio answers each request on a connection in the order received, with exactly one response
carrying the request's `id`. The first request on a connection must be `hello`; the studio answers
any other first request with error `-32600` and closes the connection. A connection may carry
further requests after the first call, and the studio must accept them, although the helper sends
only one.

Connections are independent: several may be open at once, from one helper or from several (one per
client conversation). The studio must therefore apply edits to a document one at a time. The base
hash of `document.patch` makes this safe: of two edits made against the same hash, the second is
refused as stale, and its agent reads the document again.

## 4. Versions and extension

`hello` carries the protocol's version, an integer, which this document defines as `1`.

Within a version, either end may add:

- an optional key to the params or result of a method, which the other end ignores when it does
  not know it;
- a method, which an end that does not know it answers with `-32601`;
- an error code, which the helper reports through its message.

Anything else, such as a change to what an existing key means, or a key that a receiver must
understand, needs a new version. A studio that speaks several versions answers `hello` with the one
the helper asked for, or refuses it with error `1` and the versions it speaks.

The later work this protocol was designed for needs no new version: the studio's reader supplies
the findings of `document.check` and `documents.list`, its patch engine answers `document.patch`,
and its player answers `step.show`, each in the shapes below. Until they exist, a studio may
answer `document.check` with no findings and omit the counts from `documents.list`.

## 5. Errors

The studio answers a request it cannot carry out with an error. Its `message` is one sentence for
the agent to read, and should say what to do differently, such as "No document named
`subtraction` is in the project; `list` gives the names." The helper passes the message to the
agent as a tool error.

| Code | Meaning |
|---|---|
| `-32700` | The line is not JSON. |
| `-32600` | The message is not a request, or the first request is not `hello`. |
| `-32601` | The method is unknown. |
| `-32602` | A parameter is missing or has the wrong type. |
| `-32603` | The studio failed in a way it cannot describe. |
| `1` | `hello` asked for a version the studio does not speak; `data` is `{"supported": [<int>, ...]}`. |
| `2` | No project is open in the studio. |
| `3` | No document of that name is in the project, including a `from` of `document.create` that names none. |
| `4` | The JSON Pointer names no value in the document. |
| `5` | No step of that name is in the document. |
| `6` | Any other failure the person or the agent can act on, said in the message, such as a name for a new document that is taken or malformed, or a `from` that cannot be read. |

A refused patch is not an error: it is a result with `applied: false` (section 6.4), because it
carries findings in the same form as an accepted one.

## 6. Methods

In the tables, a key marked "no" may be absent. Names of documents and steps are strings. A
*hash* is a document's short hash: the first 12 lowercase hexadecimal digits of the SHA-256 digest
of its canonical form (the format reference, section 19).

### 6.1 `hello`

Opens a connection.

| Param | Required | Holds |
|---|---|---|
| `protocol` | yes | The version the helper speaks: `1`. |
| `helper` | yes | `{"name": "chalkscript-mcp", "version": "<semver>"}`. |
| `client` | no | The MCP client's `{"name", "version"}`, as it declared them, which the studio may show to the person. |

| Result | Required | Holds |
|---|---|---|
| `protocol` | yes | The version the studio will speak on this connection: `1`. |
| `app` | yes | `{"name", "version"}` of the studio. |

```
→ {"jsonrpc":"2.0","id":1,"method":"hello","params":{"protocol":1,"helper":{"name":"chalkscript-mcp","version":"0.1.0"},"client":{"name":"claude-code","version":"2.1.310"}}}
← {"jsonrpc":"2.0","id":1,"result":{"protocol":1,"app":{"name":"ChalkScript Studio","version":"0.1.0"}}}
```

A studio that does not speak the version answers error `1` and closes the connection.

### 6.2 `documents.list`

Lists the documents of the project open in the studio. No params.

| Result | Required | Holds |
|---|---|---|
| `project` | yes | The project's name, for the agent to mention. |
| `documents` | yes | An array of document summaries, in the order the studio shows them. |

A document summary:

| Key | Required | Holds |
|---|---|---|
| `doc` | yes | The document's name, which the other methods take. The studio chooses it; the file's name without `.explainer`, relative to the project folder, is recommended. |
| `title` | no | The document's `title`. |
| `hash` | yes | The document's hash. |
| `errors`, `warnings` | no | The counts of its findings. Both are absent when the studio has not checked it. |

Errors: `2`.

### 6.3 `document.read`

Reads a document, or the part of it at a JSON Pointer (RFC 6901), so that an agent can read one
step or one locale without the rest (the format reference, section 20).

| Param | Required | Holds |
|---|---|---|
| `doc` | yes | A name from `documents.list`. |
| `pointer` | yes | A JSON Pointer; `""` is the whole document. |

| Result | Required | Holds |
|---|---|---|
| `hash` | yes | The hash of the whole document as read. |
| `value` | yes | The value at the pointer, with its keys in the document's order. |

The studio reads the document as it currently stands in the app, including edits made in the app
and not yet saved. Errors: `2`, `3`, `4`.

### 6.4 `document.patch`

Applies a patch as the format reference's section 20 defines it: atomically, against a base hash,
never to `""`, `/format` or `/version`.

| Param | Required | Holds |
|---|---|---|
| `doc` | yes | A name from `documents.list`. |
| `base` | yes | The hash the patch was made against. |
| `ops` | yes | A JSON Patch (RFC 6902) array. The helper checks only that it is an array of objects; the studio checks the operations. |

| Result | Required | Holds |
|---|---|---|
| `applied` | yes | Whether the document changed. |
| `hash` | yes | The hash after the patch if it applied, or the current hash if it did not. |
| `errors`, `warnings` | yes | The counts of the document's findings after the patch, including those found by playing the samples (section 6.5), or of the refused result's. |
| `plays` | no | `false` when the patch applied and the document does not play for a sample, that is, when `errors` is not 0; absent otherwise, and then the document plays. |
| `findings` | no | When refused: why, as findings (section 7), with code `patch` for a stale base, a protected path or an operation that failed, and the reader's own codes for an error in the result. When applied and `plays` is `false`: the first finding that stops it, as an array of one. Otherwise omitted. |

Which errors refuse a patch. A patch is refused for an error the reader finds in the result: `json`,
`format`, `version`, `capability`, `schema`, `ref`, `expr`, `wording`, `range` and `areas`. A
result that reads is applied even when playing a sample finds an error: an `eval` error, a `motion`
error (in the `maths` profile), or an error in drawing what the document describes (`capability` or
`ref` for something the studio does not draw). The patch is applied, and counted in `errors`, so
that a person can see what breaks and a document that does not play can be repaired in steps;
`plays` is `false` and `findings` holds the first such finding. An agent does not report such an
edit as done without saying that the document does not play.

A stale base is refused with the current hash in `hash` and a `patch` finding, so that an edit made
meanwhile, in the app or by another conversation, is never overwritten unseen. An accepted patch
is shown in the studio's window at once, and joins the app's undo history as one step. The
studio does not return the document. Errors: `2`, `3`, and `-32602` when `ops` is not an array.

```
→ {"jsonrpc":"2.0","id":2,"method":"document.patch","params":{"doc":"subtraction","base":"3f2a9c1b7e04","ops":[{"op":"replace","path":"/steps/trade/hold","value":0.5}]}}
← {"jsonrpc":"2.0","id":2,"result":{"applied":true,"hash":"8d01e2c4b6a9","errors":0,"warnings":1}}
```

### 6.5 `document.check`

Gives a document's findings.

| Param | Required | Holds |
|---|---|---|
| `doc` | yes | A name from `documents.list`. |
| `pointer` | no | Only findings whose `path` is this pointer or lies under it. |

| Result | Required | Holds |
|---|---|---|
| `hash` | yes | The hash of the document checked. |
| `errors`, `warnings` | yes | The counts of all the document's findings, whatever `pointer` selects. |
| `findings` | yes | The findings selected, most severe first, then in document order. They include the warnings of the camera at an edge of the picture (the format reference, section 10.3), found by playing each sample. |

Errors: `2`, `3`, `4`.

### 6.6 `step.show`

Plays a step of a document in the studio's window, for the person to watch. The studio opens the
document if it is not already shown, and answers once the step has started, not when it ends.

| Param | Required | Holds |
|---|---|---|
| `doc` | yes | A name from `documents.list`. |
| `step` | no | A step's name; without it, the first step of the problem. |
| `problem` | no | The values of the document's `params`; without it, the studio's current problem for the document, or its first sample. |
| `ratio` | no | A number greater than 0: the width over the height of the drawing area the picture is laid out for. Without it, the shape the window is showing. It changes only the picture, not the window. |
| `appearance` | no | `light` or `dark`: the appearance the picture is asked for in. Without it, the appearance the window is previewing. It changes only the picture, not the window. |
| `at` | no | A number of 0 or more: a moment of the step, in the seconds of its timeline, as played. With `image`, the picture is of that moment and not of the step's end. It changes only the picture: the window plays the step from its start. Or an array of one to nine such numbers, the moments of one answer: `moments` (below) has an entry for each, in the order given, and `image` is one picture of them all. |
| `image` | no | `true` to return a picture of the step's still (the format reference, section 18), or, with `at`, of the step at that moment. |
| `bounds` | no | `true`, or an array of names of parts, elements and instances such as `leaf[3]`: to return the box each instance is drawn in at the moment, or, with a list, only the boxes of the instances it names (`bounds`, below). A name that is no part or element of the document is error `-32602`. |
| `reduceMotion` | no | `true` to return the timeline, and with `image` the picture, of the step as a player with Reduce Motion on shows it (EXP-11; below). It changes only the answer: the window plays the step as its own Reduce Motion control and the Mac's setting have it. |
| `part` | no | `"whatIf"`: the call is for the document's What if?, which is not a step, and `step` is left out. The result is the one of What if? below, and the window is not changed. Anything else is `-32602`. |
| `value` | no | With `part`: the value of What if?'s bound value to show, a number from the lower to the upper end of its `range`. It need not be a place of rest. Without it, the value What if? opens at. |

| Result | Required | Holds |
|---|---|---|
| `step` | yes | The name of the step shown. |
| `index`, `count` | no | Its place among the problem's steps, from 1, and their number. |
| `timeline` | no | The step's timeline, as text (below). The studio gives it with every answer; a client that predates it ignores the key. |
| `image` | no | Present only when asked for: `{"data": "<base64>", "mimeType": "image/png"}`. It is small, because it is sent to a model: laid out for the area of the shape asked for whose longer side is 480 points, so never more than 480 by 480, at one pixel per point. |
| `ratio`, `layout` | no | Present with `image`: the ratio of the area the picture is of, to two decimals, and the layout drawn there. |
| `drawn` | no | Present with `image` only when the document declares shapes and not `ratio`: the ratio of the shape the document is drawn at inside the area, to two decimals. |
| `appearance` | no | Present with `image`: the appearance the picture is drawn in. |
| `at` | no | Present with `image` when `at` was given: the moment asked for. |
| `reduceMotion` | no | `true` when `reduceMotion` was asked for: the timeline, and the picture and what is said of it, are as Reduce Motion shows the step. |
| `values` | no | Present with `image` only when the document changes a number during a step with `set` and `value` (the format reference, section 9.7): an object of each changing value's name to its number, to four decimals, as the picture draws it: at the moment `at` gives, or at the step's end for the still. A moment inside a hold gives the values just before the wait, as the picture does. |
| `camera` | no | Present with `image`: what the camera shows at that moment, and how much of the area the layout's picture covers. An object with `fills`, always, and, when the layout has the camera on (the format reference, section 10.2), `shot` (the step's shot, or, once a `frame` has begun, the shot that `frame` moves to, section 13.15; absent for the whole drawing), `follows` (the name of the `vars` value the camera follows in this step, section 10.4, when it does, and not once a `frame` has begun), `view`, `scale` and, for a shot that turns the picture, `up`. `view` is `[x, y, width, height]`, the region of the drawing in the picture in the drawing's units, to a tenth: the camera as the picture draws it at the moment `at` gives, in the lead on its way to the shot and, in a step that follows a value, framed at the value then; at the step's end for the still. In a turned shot it is the box in the turned picture's frame, whose middle is a point of the drawing (the format reference, section 10.3). `scale` is how many times larger a drawing unit is drawn than with the whole layout in view, to two decimals. `fills` is the share of the drawing area that the layout's picture covers, to two decimals: 1 when the layout has the area's shape, and below 1 when the shapes differ, because a player scales the picture to fit the area, never cropping or stretching, and leaves margins; an 880 by 800 layout in an area of ratio 1.78 fills 1.1 / 1.78, 0.62. `slid` is present when the camera slid the view off the middle of the shot's region to keep the picture inside the drawing (the format reference, section 10.3): `[dx, dy]`, the distance from the middle of the region, grown by its margin, to the middle of the view, in the drawing's units to a tenth, where either is not zero; a region widened on the side the view slid from centres it. For a shot seen in space, that is tilted or on a plane, or in a move to or from one, in a document with `drawing.planes` (the format reference, section 9.8), it also has `tilt` (degrees, to a tenth), `plane` (the plane the shot is on, absent for the ground), `eye` and `looksAt` (each `[x, y, height]`, to a tenth, in the drawing's units and the height above the ground: where the camera stands and the point it looks at), `lens` (the vertical angle of view, in degrees), `from` (`[x, y]`, to a tenth, the ground point the shot stands above, present where the shot gives `from`; the eye is above it), `backdrop` (the colour role the shot fills the picture with behind its planes, present where the shot gives `backdrop`, also during the move to it, while it fades in), `texts` and `hidden`. `up` is then also the direction the camera faces. `texts` is an array of `{id, size}`, one for each text the picture shows: its scene element's id, and the size it is drawn at, in the scene's units, at its anchor, which is its size set times the scale its plane has there. `hidden` is the elements that cannot be seen at that moment, kept short, as `{count, behind, outOfShot, named}`, and is present for every shot seen in space, with the counts 0 where nothing is unseen: `count` is the number of instances that cannot be seen, which is `behind` and `outOfShot` together; `behind` is how many are hidden behind a plane or behind the camera, and `outOfShot` how many lie outside the picture, which the shot dims and means to leave out; `named` is an array of at most four entries `{id, count, why, dimmed}`. Where three or more instances of one element cannot be seen for the same `why`, as the lines of a grid behind the camera, they are one entry: `id` is the element (`grid` for `grid.0` to `grid.17`), `count` is how many of its instances, `why` is the reason they share, and `dimmed` is the largest of theirs. Any other instance is an entry of its own, with its own `id` and no `count`. Groups come first, the largest first, then the single instances in the order drawn; what they do not name is `count` less the instances they cover. `why` is `behind the plane <name>, under <element>` (or `behind the ground`) where its middle lies inside a filled shape of a plane drawn after its own, `outside the picture` or `behind the camera`, and `dimmed`, present where the element is dimmed by 0.05 or more, is how strongly, to two decimals: an element out of shot is dimmed and not meant to be seen. |
| `edges` | no | Present, with or without `image`, when the layout has the camera on and the shot is not seen in space: the instances the picture shows at an edge of it at that moment (at the step's end for the still), an array of `{id, side, distance}`, nearest first, and empty where nothing is. `id` is the instance as the document names it, such as `moonLit[6]`; `side` is `left`, `right`, `top` or `bottom`; `distance` is how far inside that edge the instance's box lies, in the drawing's units to a tenth, and negative where the edge cuts it. They are the instances the `camera` warning would name (the format reference, section 10.3), judged on the box each is drawn in, with its stroke and its text as set: one the camera does not dim, whose box is within 1 percent of the picture's shorter side of the edge on the inside, or is cut by it by 2 to 50 percent of its size along that axis; and not one that an action of the step is moving at that moment. A side along which the instance is as large as the picture is not judged. A shot seen in space is not judged: its `camera` reports what it hides, and the field is absent. |
| `bounds` | no | Present when `bounds` was asked for: an array of `{id, box}`, one for each instance drawn at that moment that is not fixed, in draw order, a group's members one by one. `id` is as in `edges`, and `box` is `[x, y, width, height]` in the drawing's units, before the camera, to a whole unit: the box round the instance's outline and half its stroke, its text as set, or its arrow with its head, at its place with its transforms; an instance not drawn, with no opacity or nothing to draw, is not listed. A drawing of thirty instances costs about as much text as a third of a picture, which is why it is asked for. |
| `moments` | no | Present when `at` is an array: one entry for each moment, in the order given, `{at, values, camera, edges, bounds}`, each as the result has it for a call with that `at` alone: `values` and `camera` with `image`, `edges` where the layout has the camera on, `bounds` when asked for. The result then has none of `at`, `values`, `camera`, `edges` and `bounds` of its own. With `image`, `image` is one picture of every moment, in a grid of up to three columns, each cell the shape of the picture a single moment would have and the moment written under it in seconds, so that the whole is no more than 480 points on its longer side and costs about as much as one picture; each cell is a third of the width at nine moments, which is enough to see where things are and not to read small text. |
| `notMadeFor` | no | Present with `image` only when the document is not made for the appearance asked for: that appearance. The picture is then drawn as a player draws the document, in the appearance it is made for (the format reference, section 16.6). |

A picture at a moment is the picture the window shows that many seconds after the step starts,
with the studio's stand-in voice: the studio plays the step on a player of its own, without
showing it, and moves that player's clock to the moment. While the clock is held for the voice
(the format reference, section 12.6) the picture does not change, so a moment inside a hold gives
the picture just before the wait. A moment at the step's length, or within the tenth of a second
to which the timeline writes it, gives the step's still. A moment past that is error `6`, whose
message gives the step's length; the step is shown in the window all the same.

What if? with `part: "whatIf"` is shown as a picture and its texts, with no timeline: the studio opens What if? on the problem
do it with me is played on (or `problem`) and holds its bound value at `value`, in the picture the part draws after its opening,
laid out for the shape `ratio` asks for. `step`, `at`, `bounds`, `reduceMotion` and `goal` are `-32602` with `part`, and `image`
defaults to `true`. The result holds `part` (`"whatIf"`), `step` (`"What if?"`, for a client that expects one), `name` (the bound
value's name), `value` (as asked, or the value the part opens at), `range` (`[min, max]`), `snap`, `values` (an object with the bound
value), `layout`, `texts` and, with `image`, `image`, `ratio`, `drawn`, `appearance` and `notMadeFor` as above. `texts` is an array of
`{id, text}`, one for each text the picture shows (an element, or a member of a group, that is drawn at all), in draw order, with the
text as it is set at that value, so that a client can check that each number follows the value without a picture. A document
without `whatIf`, or whose What if? cannot be played on the problem, is error `6` and says why; a `value` outside `range` is `-32602`.
Errors: `2`, `3`, `6`, `-32602`.

The timeline is the step as the window plays it for the problem shown, on the clock of the studio's
stand-in voice, which says nothing and finishes each line after the time `ReadingTime` estimates
for it (0.3 s and a third of a second for each word of its spoken form). It is worked out from the
step's lines and waits, without playing the step, and its length is the time the player takes with
that voice, to within a frame. It is a few lines of text:

- A header line: `step <name> (<index> of <count>), <problem>: <length> s as played`. When the
  length on the step's own clock (the format reference, section 12.4) differs, the header gives
  that too, and says whether the clock is held for the voice or the step only waits for its last
  line. It ends `; ends of lines estimated`. The times are seconds from the step's start, to a
  tenth.
- A row for each line said, `<start>-<end> <action> says "<spoken form>"`, where a line is said
  from when the voice reaches it, after the lines queued before it; the step's own line is
  `line`. A visual line is `shows` and not said. A count word is in its iteration's row.
- A row `<start>-<end> held for the voice` for each span in which the clock waits for the voice. It
  ends `, at <action>'s wait` where one action's wait is the cause (the format reference, section 12.6),
  and `, at the waits of <a> and <b>` where several are, an `each` among them by its name.
- A row `<time> mark @<name> (estimated)` for each mark of a line (the format reference, section 14.2),
  at the time the stand-in voice reaches it, which is after the estimate of the words before it. A
  span in which the clock waits for a mark is `<start>-<end> held for @<name>`, with the same ending as
  a hold for the voice, and the row of the action that waits for it, or of a `frame` that does, ends
  `, waits for @<name>` and, where the action starts a tenth of a second or more after the voice reaches
  the mark, `, <n> s after it`, as in `3.3-4.2 camera moves to near (look), waits for @first, 3 s after it`. A wait for a
  mark does not shorten what the action is chained after (`at`), so the action starts at the later of the two, and the gap
  is the time that and what comes before it takes beyond the mark, which the timeline reports and does not judge: the times of the marks are estimates. Where
  the line has no such mark the action waits for the voice, and its row says so.
- A row for each action, `<start>-<end> <name> <verb> <targets>`, with the times mapped through the
  holds, a run of indices written as `nums[0-11]`, a stagger as `one every 0.4`, and the text a
  `tag`, `set` or `appear` shows. Rows are ordered by start. A row whose start a hold has moved ends
  `; written for <t> s, after the hold at <action>`: `<t>` is the time the step's own clock gives the
  action, which is its start in the row with no hold, and `<action>` the action whose wait is the hold
  (`after the holds at <a> and <b>` where more than one has moved it). Every action that starts at or after
  a wait is moved by it, the action that waits excepted, whose own hold is not its cause; a step with no
  hold has no such note. A line's row, which says when it is said, has none.
- For a `set` that changes a value (the format reference, section 13.9), the row is
  `<start>-<end> <name> set <value> <from> to <to>, <curve>; follows: <elements>`: the value's name,
  the number it holds as the change starts and the one it ends at, the name of its curve, and the
  elements that follow the value, in draw order, or `follows nothing`. It has no targets.
- A row `0-<lead> camera moves to <shot>` for a step with a camera lead (the format reference, section
  12.5), or `camera tilts to <shot>` where the move changes the tilt, where `<shot>` is the step's shot or `the whole drawing`, placed after the lines said and before
  the actions, which start after it. It ends `, framed at <value> <number>` where the shot follows a
  value that the step changes (section 10.4), the camera moving to the shot framed with the value as the
  change begins, and `, framed over <value> <from> to <to>` for each value the step changes where the
  shot does not follow, the camera moving to the frame round everything the change covers (section 10.3).
  Where either end of the move is tilted or on a plane (section 9.8) it then ends
  ` (tilt <from> to <to>, facing <direction>); stands at <x>, <y>, <height> high to <x>, <y>, <height> high`,
  with `tilt <n>` where the tilt does not change and `stands at` and one place where the eye does not move;
  the direction is the one the camera faces at the end, and the places are where its eye is at the start
  and at the end, to a tenth. Where the shot the camera moves to gives `from`, the row ends `, above its from <x>, <y>`. For example `0-0.9 camera tilts to sky (tilt 0 to 90, facing 270); stands at
  790, 260, 120.9 high to 837.6, 260, 182.5 high`.
- For a `frame` (the format reference, section 13.15), in place of an action row, `<start>-<end> camera
  moves to <shot> (<name>)` (`tilts to` where it changes the tilt), or `<start> camera cuts to <shot>
  (<name>)` for one with no duration, with `, framed over <value> <from> to <to>` before the name for each
  value the step changes, as the lead's row gives them, and the tilt and the place of the eye after them as
  the lead's row gives them. In a layout without the camera the row is `<start>-<end> <name> frame <shot>; this layout has
  no camera, so nothing moves`. A `frame` that waits for a mark ends with the note above, after its name: `(look), waits for @first, 3 s after it`.
- For a shot that follows a value (section 10.4), a row after the `set` row, over the same span,
  `<start>-<end> camera follows <value> in <shot>: view <w> by <h> to <w> by <h> at the end, zooming out
  <n> times`: the size of the view, in the drawing's units, with the value as the change begins and as it
  ends, and the ratio of the two widths as `zooming out` or, where the view narrows, `zooming in`.
- For an `each`, a row `<start>-<end> <name> each <targets>, <n> times`, then one indented row for
  each iteration, `<start> [<i>] ...`, that gives the lines and actions of that iteration.
  Consecutive iterations in which nothing runs are one row, `<start>-<end> [<first>-<last>] nothing:
  every when is false`.

With `reduceMotion` the timeline is the step as a player with Reduce Motion on plays it with the
same voice: the finished picture is shown from the step's start, the clock runs straight to each
wait, and only the lines take time. Its header is `step <name> (<index> of <count>), <problem>:
with Reduce Motion, <length> s, the time its lines take; the finished picture is shown from the
start and nothing moves; ends of lines estimated`, and its rows are:

- A row for each line, as above, the lines said one after another from 0.
- A row `0 shown finished: <names>` that names the actions whose end the picture shows, where the
  step has any besides its lines, its `frame`s and its changes of a value.
- For each value the step changes, a row `0 <name> set <value> at <to>, the end of its change;
  follows: <elements>`.
- In a layout with the camera on, a row `0 camera is on <shot>: view <w> by <h>, with no move`:
  the shot the step ends on, which is its last `frame`'s where it has one, and the size of the
  view there. For a shot that follows a value it reads `<shot>, framed at <value> <to>`. For a shot seen in
  space it ends `; tilt <n>, facing <direction>, stands at <x>, <y>, <height> high`.

The picture with `reduceMotion` is the one that player shows while the step plays, which is the
step's still at every moment, with the camera on the step's end; `values` and `camera` are the
step's end's. An `at` is then in the seconds of this timeline, and one past its length is error
`6`.

An `at` in a document is on the step's own clock, not on the timeline's.

A document that declares the shapes of area it is made for (the format reference, section 8.2) is
pictured as a player lays it out: for a shape it does not declare, the picture is of the area
asked for, with the document laid out for the nearest declared shape and drawn in it scaled,
centred and framed in the `line` role; `ratio` is the area's and `drawn` is that shape's. The
helper says both in its text, as "0.75 is not a shape the document is made for; drawn at 0.9
inside it". At a declared shape, and for a document that declares none, there is no `drawn`. Without
`ratio` and before the window has given the drawing an area, the picture has the stage's shape.
A `ratio` that is not a number greater than 0 is error `-32602`.

A step that the problem does not have (its `when` is false) is error `5`, whose message names the
steps the problem has. A problem outside the parameters' ranges is error `6`. Errors: `2`, `3`,
`5`, `6`, `-32602`.

### 6.7 `guide.read`

Gives part of the authoring guide: how the format is written and how an agent edits it. The guide
is held by the studio so that it matches the format the studio reads.

| Param | Required | Holds |
|---|---|---|
| `topic` | no | A topic's name; without it, the guide's list of topics with one line each. |

| Result | Required | Holds |
|---|---|---|
| `text` | yes | Markdown. |

An unknown topic is error `6`, whose message lists the topics.

### 6.8 `document.create`

Makes a document in the project's folder and shows it in the window: the studio writes the file in
the folder's top level, reads the folder again at once, without waiting for any change it would
notice itself, and selects the document and plays its first step as `step.show` does, at the
studio's first preview of a document.

| Param | Required | Holds |
|---|---|---|
| `title` | yes | The new document's `title`; not empty. |
| `name` | no | The name to give it, matching `^[a-z][a-z0-9-]{0,63}$`. Without it, the studio makes one from the title: lower case, the ASCII letters and digits kept, every other run of characters turned into one hyphen, hyphens trimmed from the ends, `explainer-` put in front when the result does not begin with a letter, and cut to 64 characters; `-2`, `-3` and so on are added when the name is taken. |
| `from` | no | A name from `documents.list`; the new document is a copy of it, with its own `id` and `title`. Without it, the studio's starter. |

The name is also the new document's `id`, which the format requires to match the pattern above, so
the file's name and the `id` agree. A name that is given and is taken or does not match the pattern
is refused, never replaced by another, so that the agent is not told it made `clock` when it made
`clock-2`.

The starter is the smallest document the reader accepts without findings: one parameterless
sample (`params` of `{}` and `samples` of `[{}]`), one `text` element, one step with its line, and
one layout, `stage`, of 880 by 800 declared in `areas` for the ratios 0.9 to 1.35, which is the
studio's Square range. It declares both appearances, `"appearances": ["light", "dark"]`, just
before `areas`. It is built by the studio, not read from a file of the project.

| Result | Required | Holds |
|---|---|---|
| `doc` | yes | The new document's name. |
| `hash` | yes | Its hash. |
| `errors`, `warnings` | yes | The counts of its findings, as `documents.list` gives them. |
| `value` | yes | The whole document, with its keys in order. |

Errors: `2`; `3`, for a `from` that names no document; `6`, for a `name` that is taken or does
not match the pattern, a `from` that cannot be read, or a file that cannot be written; and
`-32602`, for a `title` that is missing or empty or a parameter of the wrong type. Nothing is
written for any error. Adding the method does not change the protocol's version (section 4).

### 6.9 `step.mark`

Makes taps, strokes and drags in a step of a document's do it with me, as a viewer would, and says what
the step did with each. It opens the step as the package's guided player does, with the steps the viewer
does before it done right, reads each mark by sections 15.3, 15.4 and 15.9 of the format reference, and
answers with an account. It does not play in the window, change the window's step or problem, or
change the document.

| Param | Required | Holds |
|---|---|---|
| `doc` | yes | A name from `documents.list`. |
| `step` | yes, without `part` | A step of the document with an `act`, as the problem has it. The marks of a tap or a stroke are read by a step with that input, and the marks of a drag by a step whose input is `drag`. |
| `part` | no | `"whatIf"`: the marks are made on the document's What if? (below) and not on a step, so `step` and `fading` are left out. Anything else is `-32602`. |
| `goal` | no | With `part`: the goal to open, a whole number from 0; 0 by default. The goals before it are met by Show me first. |
| `marks` | yes | One to 24 marks, made in order on one opening of the step. A mark is an object with one key. `tap`: a point `[x, y]` in the drawing's units, or the name of an instance such as `ten[0]`, whose middle is tapped. `stroke`: a path `[[x, y], ...]` of two points or more, or the name of one instance, which is crossed along its longer side, or an array of names, which a line through their middles crosses. An instance named must be a target of the step or one a `misses` selection holds. For a step with a drag the marks are those below. |
| `problem` | no | The problem do it with me is played on, as `step.show` takes one. Without it, the problem the format reference's section 5.5 picks for the problem the window plays. |
| `fading` | no | Which steps the viewer does, as an app that fades support backward chooses them: a visit, a whole number from 1, at which the viewer does that many of the last steps that have an `act`. Without it, the viewer does every step that has an `act`. |
| `early` | no | `true` to make the marks while the step's instruction is being said, as a viewer may on a drag act with `early` (section 15.9 of the format reference). The instruction ends after the last mark, or at a `lineEnds` mark. Without it, or `false`, the marks are made after the instruction, as the viewer meets the step once it has been said. With `part`, the instruction is the goal's line (below). |

The helper's tool takes one more parameter, `header`, which it does not forward (below): `true` prints the account's opening lines in full.

| Result | Required | Holds |
|---|---|---|
| `text` | yes | The account, below. |
| `done` | yes | Whether the step is done after the last mark. |
| `headerLines` | no | How many of the first lines of `text` are the opening lines, those before the first mark (or, with `early`, before the line that says the marks are made while the instruction is said). |
| `headerKey` | no | A string that is the same for two calls whose opening lines are the same: it is made from the document, its hash, the step, the problem the step is played on and the visit that `fading` chooses. The marks and `early` are not part of it. |

The account's first lines say how the step meets the viewer: the step, the problem and which steps the viewer does; what
it asks for and its instruction; `need` and the number of targets, `pad`, `order` and `tally`; what it
says as it opens; each target and its bounds as `x y width height` in the drawing's units; and each
`misses` key. Then, for each mark: what it was, with the points used; whether it took the targets it
names, missed as a kind of miss (`tap`, `nothing`, `order` or the selection named) with the line the
note says, was a hint (`tooMany`, and on a tap act `stroke` and `nothing`; section 15.4 of the format
reference) with the line the note shows and does not say, was ignored as such a hint because the act
gives it no line, so that nothing is shown and the instruction is not repeated, or was ignored because
it fell on a target already taken; a hint and a mark ignored as one say why they are not misses; for a
stroke that runs through one target more than the step needs, the length it runs inside the target at an
end of it that it runs through least and inside the least of the others, and whether that made the target
a slip of the hand, which is not taken (section 15.3 of the format reference); for a mark
that took nothing, the nearest target and what the mark lacked (its distance beyond `pad`, a stroke too
short or not far enough across); for a mark that took a target, how long what it plays lasts, the lines
said, and the elements the picture then draws differently; the tally; and whether the step is done.

The marks of a step with a drag (section 15.9 of the format reference) are objects with one key:

| Key | Holds |
|---|---|
| `drag` | A path `[[x, y], ...]` of two points or more; or an object. `{"on": <handle>, "to": <value>}` takes hold of the handle (an instance such as `hourHand`, which may be left out when the step has one) at its farthest point from its pivot and goes to the value the way the handle's drawing goes there, in the direction of increasing value, or of decreasing value with `"back": true` (a range that wraps). `{"on": <handle>, "to": [x, y]}` and `{"from": [x, y], "to": [x, y]}` go in a straight line from the handle's far end, or from the point. `{"path": [[x, y], ...]}` is a path. In each form `"hold": true` leaves the touch down, and `"lift": f` (above 0 and below 1) lets go at that fraction of the way and takes hold again at the same place of the handle. A path or a line is given a point at least every 6 units, and at most 400 in all, as a finger reports them. |
| `release` | `true`: lets go of a touch that was held, where the finger is. |
| `adjust` | A whole number of places of rest, not 0, negative for back: moves the handle by `snap` that many times as a screen reader's swipe does, and checks nothing. |
| `activate` | `true`: checks the handle where it is, as a screen reader's activation does. |
| `map` | `true`, an array of values, or `{"on": <handle>, "at": [<value>, ...]}`: describes the handle without moving it. |
| `lineEnds` | `true`, in a call with `early`, once: the instruction ends here. The marks before it are made while it is said and those after it once it has been said, so that a touch held at the line's end can be let go after it. |

For a step with a drag, the opening lines say what the step asks for and its instruction; the handle, the
value it changes, the range, whether it wraps and `snap`, and `pad`; the right value (the `to` of the step's
`set`, or that `right` says) and the value the step opens at; the handle's `label` and `reads` at that value;
what it says as it opens; where a drag on the handle takes hold; and each `misses` key. Then, for each mark:

- For a drag: what it was, and for each touch what it took hold of (the instance and the grabbed point,
  the point of the handle's outline that the touch is nearest and keeps; an instance of a selection, which
  does not move; or nothing, with the nearest handle, its distance from the touch and how far that is outside
  `pad`), the number of moves, the value the handle was taken to at up to eight of them, the most the grabbed
  point was from where the finger holds the handle (a handle taken inside its drawing does not jump to the finger, section 15.9), and the moves at which the dead radius held the value. When it lets go: the value
  as the finger left it and the place of rest it snapped to, and whether that was right, a hint (`short`), a
  miss of a kind (`place`, `tap`, `nothing` or a selection) with the line the note says filled with the values
  as let go, or nothing, when the touch was let go where it took hold. A right drag says how long what it
  plays lasts and the lines said; any that changed the picture says the elements it then draws differently.
  A touch that is held says where the finger is and the value of the handle, and nothing is checked.
- With the parameter `early`, the opening lines add that the marks are made while the instruction is said. On a drag act
  with the key `early` the opening lines also say so. A drag then takes hold of the handle, moves it and lets go as above, and
  the account says that it was held unjudged: where the handle rests, with nothing checked and no line said; a touch
  that took no handle, or did not move, is said to be ignored. A drag, an `adjust` or an `activate` on an act without
  `early` is said to be ignored because the instruction was being said, and a tap or a stroke is, whatever the step.
  When the instruction ends (at `lineEnds`, or after the last mark) the account says what became of the step: on an act
  with `early`, either that a touch still holds the handle, which is judged when it is let go; or that the handle is
  where the step began, so nothing is judged and the step waits; or the value the handle rests at, and what judging
  it once was, as a drag that let go is told (right, a hint, or a miss of a kind, with the line said); on any other
  act, that nothing made meanwhile was read and nothing is judged.
- For `adjust`: the handle's label and what it reads, as a screen reader says them, and the value.
- For `activate`: the same, then what became of the check, as for a drag that let go.
- For `map`: the handle, its value, range and `snap`, the pivot, and for each place listed (up to 24, evenly
  spread, with the right value and the value now among them) the value, where the grabbed point is, and what
  `reads` says there.
- Whether the step is done.

#### What if?

With `part: "whatIf"` the call opens the document's What if? (section 15.6 of the format reference) on the problem do it with me is
played on, as the guided player does, at goal `goal`, with each goal before it met by Show me. The marks are those of a drag above, that is `drag`, `release`, `adjust`,
`activate`, `map` and `lineEnds`, and `showMe`: `{"showMe": true}`, which is a mark of What if? alone (`-32602` elsewhere). A `tap` or
a `stroke` is accepted and said to be ignored, because What if? has nothing to tap. A drag reads as section 15.9 has it, so `on`, `from`, `to`,
`path`, `hold`, `lift` and `back` are as above, but there is no `place`, `tap`, `nothing` or `short` miss: a release that meets
no goal says nothing and counts nothing.

The opening lines say: the document, the problem and the goal, and how many goals have been met by Show me; how long the part's opening
plays, what it says of its own and which elements its `actions` draw differently; the handle, the value it changes, its range, whether it
wraps, `snap` and the number of places of rest, `pad`, and the value the part opens at; the handle's `label` and `reads` as the goal opens; where a
drag on the handle takes hold of it; for each goal before it, the line that asked for it, where Show me took the value and what it
said; and for the goal itself, its line filled, `was`, `near`, where Show me goes and whether `when` holds there. A goal whose `when`
already holds as it opens is said to be met as it opens, with how the viewer meets it: nothing is judged until a release, and a release
where a touch took hold judges nothing.

Then, for each mark: for a drag, what it took hold of, its moves and the value along them, and the most the grabbed point was from where the
finger holds the handle, as above; and, when it lets go, the value as the finger left it and the place of rest it snapped to, and then one of

- that the goal is met, with, when `near` took the release on to `show`, where it glided; how long the picture takes and the line said (the goal's `done`, and for the last goal the
  part's), the elements the picture then draws differently, and what follows: after the beat (1 s) the next goal opens saying its line,
  with the value as its `was`, or that it was the last goal and Try one is offered;
- that the goal stays open, with nothing said and no miss counted, and how far the place of rest is from `show` where the goal has `near`;
- that the touch was let go where it took hold, so nothing is judged, or took nothing or barely moved, so nothing changes.

`adjust` and `activate` are a screen reader's: the handle's `label` and what `reads` says at the new value, and, for `activate`, what became of
the check as for a release; they are ignored while the goal's line is said (below). `map` lists the places of rest as for a drag, with
the goal's `show` among them. `showMe` says where the value glides from and to, how long it takes, the line said and the next goal, and
whether the goal's `when` holds at `show`: Show me meets the goal whatever `when` says, and the account says when no release at that value would. A goal
that is met reads no more marks: each later mark is said to be not read, and the next goal is the next call's `goal`.

With `early`, the marks are made while the goal's line is said, which a viewer may do in What if?: a drag moves the handle, and a release is
held where it was snapped and not judged, so that the line is heard to its end. `adjust` and `activate` are ignored. When the line ends, at a `lineEnds` mark or after
the last mark, the account says that a touch still holds the handle, which is judged when it is let go; or that a release held while the line was
said is judged once now, as a release is; or that nothing was let go away from where the goal opened, so nothing is judged. A release
that leaves the value where the goal opened it has nothing to judge.

The result's `done` says whether the goal is met after the last mark. The helper shortens the opening lines of a call whose document,
hash, part, goal and problem are those of the previous one as it does for a step, naming the goal. Errors: `2`, `3`, `5` (a goal the
document does not have), `6` (a document with no `whatIf`, or one that cannot be played on the problem; a touch that took nothing to
let go of; a value outside the range; an `adjust` or `activate` while a touch is held), `-32602`. Adding `part`, `goal`, `value` and
`showMe` does not change the method or the protocol's version (section 4).

The studio always answers with the opening lines in full and says which they are in `headerLines` and `headerKey`.
The helper, which answers the agent, prints them in full for the first `step.mark` call it answers and for any whose
`headerKey` differs from that of the previous one it answered, and for a call that takes `header: true`, which the
helper does not forward. For any other call it replaces them with one line that names the step and the document and
says that the opening lines are unchanged from the previous mark call, and the lines for the marks follow as ever. The
helper keeps the previous key in the process, so two helpers do not shorten each other's replies; a call that the
studio refused is not an answer and changes nothing; a result without `headerLines` and `headerKey` is printed as it is.
A call with `header: true` is an answered call, so the next one is compared with it.

A step that the problem does not have is error `5`; a step with no act, a tap or a stroke made on a step with a
drag (and the reverse; the message for a tap on a drag step tells the agent to make a drag that does not move, `{"drag": [[x, y], [x, y]]}` on the handle, to reach the `tap` miss), a handle that is not one of the step's, a value outside the range, an `adjust` or an
`activate` while a touch is held, a `release` with none held, a
`fading` visit before the step is done by the viewer, an instance whose place is not known, a problem outside
the parameters' ranges, and a document that do it with me cannot be played on are error `6`, each with
a message that says what to change. A `lineEnds` mark in a call without `early`, or a second one, and an `early` that
is not a truth value, are `-32602`. Errors: `2`, `3`, `5`, `6`, `-32602`. Adding the marks of a drag, `early` and `lineEnds` does
not change the method or the protocol's version (section 4).

## 7. Findings

A finding is an object with the fields of the format reference's section 21:

| Key | Required | Holds |
|---|---|---|
| `severity` | yes | `error` or `warning`. |
| `code` | yes | A code of section 21, or a validator's own. |
| `path` | yes | A JSON Pointer to the value at fault. |
| `at` | no | An offset in Unicode code points. |
| `values` | no | The problem's values, an object. |
| `time` | no | Seconds on the step's clock. |
| `message` | yes | One sentence. |

The helper writes each finding on one line as section 21 does:

```
error eval /steps/takeTens/actions/cross/target {a: 20, b: 11}: ten[2] is outside ten (2 instances)
```

## 8. Timing, cancellation and a call that is cut off

The helper waits 5 seconds for the reply to `hello` and 120 seconds for the reply to a call. The
studio should answer well within these: `step.show` answers when the step starts, and a check
that takes long should return what it has.

An MCP client may cancel a call. The helper then closes the call's connection and sends the client
nothing for it. The studio sees the connection close, may stop work on the request, and must not
leave a document half changed: a patch either applies whole or not at all, even when the
connection closes while it is being applied.

If the connection closes after the helper has sent a request and before the reply, the helper
cannot know whether the call took effect, and says so to the agent, who reads the document's hash
before trying an edit again. A retried patch made against the old hash is refused as stale if the
first one applied, so a retry never applies an edit twice.

## 9. What the helper does with each reply

The helper offers eight tools. Each maps to one method; the text in the last column is what the
agent receives.

| Tool | Method | Result text |
|---|---|---|
| `list` | `documents.list` | `project <name>`, then one line per document: name, hash, `ok`, the counts or `unchecked`, and the title. |
| `read` | `document.read` | `hash <hash>`, then the value as compact JSON on one line. |
| `edit` | `document.patch` | `applied; hash <hash>; <counts>`; when `plays` is `false`, a second line that the edit was applied and the document does not play for a sample, with the first finding that stops it as one line, and a third that the studio applies such an edit so that it can be repaired in steps. Or a tool error: `refused; hash <hash>` and one line per finding. |
| `check` | `document.check` | `hash <hash>; <counts>`, then one line per finding, at most 40, and how many more there are. |
| `show` | `step.show` | `showing <step> (<index> of <count>)`; for What if?, `showing What if? with <name> at <value> (range <min> to <max>, snapping to <snap>)`, then the picture's line as below and a line `texts shown: <id> "<text>"; ...`; with `reduceMotion`, that the timeline, or the timeline and picture, are as Reduce Motion shows the step; with a picture, its moment when one was asked for, its ratio, layout and appearance, and the appearance asked for when the document is not made for it; then, for a shot seen in space, the camera's `tilt`, `eye` and the rest, with `standing above <x>, <y>` and `backdrop <role>` where the shot gives them, and a line `not seen: <n> hidden behind a plane or the camera, <n> out of shot`, always, with the counts 0 where nothing is unseen, followed by `; ` and the entries that name what is unseen when there are any; then the step's timeline on the following lines when the result has one, and the picture when one was asked for. |
| `mark` | `step.mark` | The account, as lines of text. |
| `create` | `document.create` | `created <doc>; hash <hash>; <counts>`, then the new document as compact JSON on one line. |
| `guide` | `guide.read` | The text. |

The helper checks the arguments' types before forwarding and answers a wrong one with a tool error,
without connecting. It answers with a tool error, too, when the studio is not running, speaks
another version, refuses the call, closes before answering, does not answer in time, or sends a
reply this document does not allow, such as a line that is not JSON, a reply to another id, or a
result without a required key. None of these ends the helper.

## 10. The Swift interface

`ChalkScriptMCP` holds both ends.

- `StudioClient` is the helper's end. `call(_:params:client:cancellation:)` makes one connection
  and returns a `StudioOutcome`.
- `StudioListener` is the studio's end. It creates the socket as section 1 describes, accepts
  connections on background threads, checks the peer's user, answers `hello`, and passes every
  other request to a `StudioHandler`:

```swift
public protocol StudioHandler: Sendable {
    func respond(to method: String, params: JSONObject, client: Implementation?) -> StudioReply
}
```

`respond` is called on a connection's thread, so a studio that keeps its documents on the main
actor hops there itself. `JSONValue` and `JSONObject` keep key order and number text as received
(section 2); `Finding` and `DocumentSummary` build the objects of sections 6 and 7.

## 11. Connecting a client

The helper's MCP side serves revision `2026-07-28` by per-request metadata, and the `initialize`
handshake for revisions `2024-11-05` to `2025-11-25`, so that a client of either era can use it.

In Claude Code, the helper is added as a stdio server. The path below is where the studio app is to
carry it:

```
claude mcp add --transport stdio --scope user chalkscript -- \
  "/Applications/ChalkScript Studio.app/Contents/Helpers/chalkscript-mcp"
```

In a checkout of this repository, `swift build --product chalkscript-mcp` builds it at
`.build/debug/chalkscript-mcp`, which can be given in place of the app's copy.

In Claude's desktop app, the helper is installed as a desktop extension: an `.mcpb` archive holding
the `chalkscript-mcp` binary and a `manifest.json` that declares a `binary` server whose command is
`${__dirname}/server/chalkscript-mcp`, the platform `darwin`, and the eight tools by name and
description. The manifest is `Studio/Extension/manifest.json`, and
`Studio/Extension/build-extension.sh` packs it with the helper from a built studio
([studio-app.md](studio-app.md)). For distribution the binary is to be signed with a Developer ID and
notarised; a development build carries the developer's own signature.

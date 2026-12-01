"""Checks the explainer format's JSON Schema against the example documents.

The schema must accept the four examples and refuse a document with an unknown verb, a missing
required key, a value of the wrong type, or an `areas` entry that lacks `layout` or `ratio`, whose
`ratio` is not two numbers above 0, an empty `areas`, an element's `let` that is not an object of
named values, a `turn` or `pivot` on a text element, an outline or a piece, or a `turn` verb whose `to` is not a
number, a `set` with both `value` and `text`, with `value` and no `to`, with `value` and a `target`, or with a `value` that is not a name, a document colour with no value and no suggested colour or with a value that is not `#RRGGBB`, an `appearances` that is empty, repeats a name, is not an array or names anything but `light` and `dark`, a `profile` that is not a name, and a
`style.palette`, a `width` on a line, arrow, outline or shape that is 0, below 0, a list or an empty string, and a `width` on a text element, an element's `opacity` below 0, above 1 or a list, a `vanchor` of a text element that is not `baseline` or `middle`, a group without `members`, with a `progress` in its `start` or with a `width`, an `appear` with both `from` and `rise` or with a `from` that is not a point or a selection, an arc entry of two numbers, with a key other than `arc`, `from` and `to`, or without `to`, a plane without `at`, with a `tilt` above 90 or a `scale` of 0 or with a key it does not have, an element whose `plane` is a number, a shot whose `tilt` is a list, whose `plane` is a number, whose `from` is not a point or whose `backdrop` is not a role, a shot whose `up` is a list, a shot whose `follow` is a number or is not a name, a step whose `camera` is anything but `cut`, a `frame` without a `shot`, with a `target` or a `mark`, or inside an `each`, a group without `members`, with a `progress` in its `start` or with a `width`, an `appear` with both `from` and `rise` or with a `from` that is not a point or a selection, a `wait` that is neither `voice` nor a mark written `@name`, a `style.overrides` entry with no value, and, in the clock beside the examples, a drag act without `handle`, `value`, `range`, `label` or `reads`, with a key of a stroke or a tap (`targets`, `need`, `many`, `order`, `bind`, `keep`, `ink`, `tally`, `interrupts`), with a `range` of one number, a `wrap` or an `early` that is not true or false, an input that is not `stroke`, `tap` or `drag`, or a miss of `stroke`, `tooMany`, `order` or `slip`, a stroke or a tap with a key of a drag, and a `whatIf` without one of `handle`, `bind`, `range`, `label`, `reads` or `goals`, with `axis` or `per`, with a goal without `say`, `when` or `show`, with a goal's `near` that is a list, with a `wrap` that is not true or false, or with an action that has no verb. It must accept the clock, `O'clock and half past` (the capability `input.drag`), which has two drag acts, a drag with a `right`, a `pad` and no `wrap`, a drag with `early`, and a `whatIf` with every key and with only the keys it requires. It must accept a `style.overrides` entry with its values, with or without `asked`, a `profile`, `appearances` of one or of both, `colours` by values (one value in a document made for one appearance) and by a suggested colour, a `tag` with an `ink`, arc entries among a shape's `points`, a group with its keys, an `appear` from a point or an instance, an element's `let` of expressions, a shot's `up`, a shot's `follow`, planes with every key, an element's `plane` and a shot's `tilt`, `plane`, `from` and `backdrop` (the capability `drawing.planes`), a camera's `lens`, a `frame` with a duration, a curve and a wait, an action that waits for a mark, a text element's `vanchor` of `baseline` or `middle`, and the keys `turn` and `pivot` of a line, arrow or
shape and the verb `turn` (the capability `drawing.turn`), a `set` of a `vars` value with a duration, a curve and a wait, also inside an `each`, and an element's `opacity` that is a number from 0 to 1 or an expression (the capability `drawing.follow`), and a `width` that is a number above 0 or an expression on a line, arrow, outline and shape. Each refused document is an example with one
change, and the check also requires that the schema refuses it at the place that was changed. That a
document that uses `drawing.turn`, `drawing.follow` or `drawing.planes` lists it in `requires` is a finding of the reader, not of the schema.

Usage: python3 docs/format/check-schema.py

The `jsonschema` package is used when it is installed. Otherwise the script uses its own validator
of the keywords the schema uses (draft 2020-12), which refuses a schema with any other keyword.
"""
import copy
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
SCHEMA = HERE / "explainer-1.0.schema.json"
HAND = {"kind": "shape", "closed": True, "fill": "text", "pivot": [200, 300],
        "points": [[210, 300], [200, 200], [190, 300], [200, 320]]}
EXAMPLES = [
    HERE / "examples" / name
    for name in ("subtraction.explainer", "equal-groups.explainer", "oclock-and-half-past.explainer", "compare-tape.explainer")
]
# The clock, the one document with drag acts, kept with the studio's test fixtures.
CLOCK = HERE.parent.parent / "Tests" / "ChalkScriptStudioCoreTests" / "Fixtures" / "clock-oclock-half-past.explainer"

ANNOTATIONS = {"$schema", "$defs", "title", "description"}
KEYWORDS = {
    "type", "const", "enum", "pattern", "minLength", "maxLength", "minimum", "maximum", "exclusiveMinimum",
    "exclusiveMaximum", "properties", "required", "additionalProperties", "propertyNames", "minProperties",
    "dependentRequired", "items", "prefixItems", "minItems", "maxItems", "uniqueItems", "oneOf", "anyOf", "allOf",
    "if", "then", "$ref",
}


def is_type(value, name):
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "boolean":
        return isinstance(value, bool)
    if name == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if name == "integer":
        return is_type(value, "number") and float(value).is_integer()
    raise ValueError(f"unknown type {name}")


def same(a, b):
    if isinstance(a, bool) or isinstance(b, bool):
        return type(a) is type(b) and a == b
    return a == b


class Validator:
    """A validator of the subset of JSON Schema 2020-12 that the format's schema uses."""

    def __init__(self, schema):
        self.root = schema
        self.check_schema(schema)

    def check_schema(self, s):
        if isinstance(s, bool):
            return
        unknown = set(s) - KEYWORDS - ANNOTATIONS
        if unknown:
            raise ValueError(f"the fallback validator does not implement {sorted(unknown)}")
        for k in ("properties", "$defs"):
            for sub in s.get(k, {}).values():
                self.check_schema(sub)
        for k in ("additionalProperties", "propertyNames", "items", "if", "then"):
            if k in s:
                self.check_schema(s[k])
        for k in ("prefixItems", "oneOf", "anyOf", "allOf"):
            for sub in s.get(k, []):
                self.check_schema(sub)

    def resolve(self, ref):
        if not ref.startswith("#/"):
            raise ValueError(f"only local references are implemented: {ref}")
        node = self.root
        for part in ref[2:].split("/"):
            node = node[part.replace("~1", "/").replace("~0", "~")]
        return node

    def errors(self, value, schema=None, path=""):
        """Yields (path, message) for every way `value` fails `schema`."""
        s = self.root if schema is None else schema
        if s is True:
            return
        if s is False:
            yield path, "no value is allowed here"
            return
        if "$ref" in s:
            yield from self.errors(value, self.resolve(s["$ref"]), path)
        if "type" in s:
            types = s["type"] if isinstance(s["type"], list) else [s["type"]]
            if not any(is_type(value, t) for t in types):
                yield path, f"expected {' or '.join(types)}"
                return
        if "const" in s and not same(value, s["const"]):
            yield path, f"expected {s['const']!r}"
        if "enum" in s and not any(same(value, e) for e in s["enum"]):
            yield path, f"expected one of {s['enum']}"
        if isinstance(value, str):
            if "pattern" in s and not re.search(s["pattern"], value):
                yield path, f"{value!r} does not match {s['pattern']}"
            if len(value) < s.get("minLength", 0):
                yield path, "too short"
            if "maxLength" in s and len(value) > s["maxLength"]:
                yield path, "too long"
        if is_type(value, "number"):
            if "minimum" in s and value < s["minimum"]:
                yield path, f"less than {s['minimum']}"
            if "maximum" in s and value > s["maximum"]:
                yield path, f"more than {s['maximum']}"
            if "exclusiveMinimum" in s and value <= s["exclusiveMinimum"]:
                yield path, f"not more than {s['exclusiveMinimum']}"
            if "exclusiveMaximum" in s and value >= s["exclusiveMaximum"]:
                yield path, f"not less than {s['exclusiveMaximum']}"
        if isinstance(value, dict):
            yield from self.object_errors(value, s, path)
        if isinstance(value, list):
            yield from self.array_errors(value, s, path)
        for sub in s.get("allOf", []):
            yield from self.errors(value, sub, path)
        if "anyOf" in s and not any(self.valid(value, sub, path) for sub in s["anyOf"]):
            yield path, "matches none of the alternatives"
        if "oneOf" in s:
            n = sum(self.valid(value, sub, path) for sub in s["oneOf"])
            if n != 1:
                # Report the closest alternative's errors, so the place at fault is named.
                if n == 0:
                    best = min((list(self.errors(value, sub, path)) for sub in s["oneOf"]), key=len)
                    yield from best if best else [(path, "matches none of the alternatives")]
                else:
                    yield path, "matches more than one alternative"
        if "if" in s and self.valid(value, s["if"], path) and "then" in s:
            yield from self.errors(value, s["then"], path)

    def object_errors(self, value, s, path):
        for k in s.get("required", []):
            if k not in value:
                yield path, f"missing required key {k!r}"
        for k, keys in s.get("dependentRequired", {}).items():
            if k in value:
                for d in keys:
                    if d not in value:
                        yield path, f"{k!r} requires {d!r}"
        if len(value) < s.get("minProperties", 0):
            yield path, "too few keys"
        props = s.get("properties", {})
        for k, v in value.items():
            p = f"{path}/{k.replace('~', '~0').replace('/', '~1')}"
            if "propertyNames" in s:
                for _, msg in self.errors(k, s["propertyNames"], p):
                    yield p, f"key {k!r}: {msg}"
            if k in props:
                yield from self.errors(v, props[k], p)
            elif "additionalProperties" in s:
                if s["additionalProperties"] is False:
                    yield p, f"unknown key {k!r}"
                else:
                    yield from self.errors(v, s["additionalProperties"], p)

    def array_errors(self, value, s, path):
        if len(value) < s.get("minItems", 0):
            yield path, f"fewer than {s['minItems']} items"
        if "maxItems" in s and len(value) > s["maxItems"]:
            yield path, f"more than {s['maxItems']} items"
        if s.get("uniqueItems"):
            seen = [json.dumps(v, sort_keys=True) for v in value]
            if len(set(seen)) != len(seen):
                yield path, "items are not unique"
        prefix = s.get("prefixItems", [])
        for i, v in enumerate(value):
            sub = prefix[i] if i < len(prefix) else s.get("items", True)
            yield from self.errors(v, sub, f"{path}/{i}")

    def valid(self, value, schema, path=""):
        return next(iter(self.errors(value, schema, path)), None) is None


def validator(schema):
    """Returns a function from a document to its list of (path, message) errors, and its name."""
    try:
        import jsonschema
    except ImportError:
        v = Validator(schema)
        return (lambda doc: list(v.errors(doc))), "the script's own validator"
    jsonschema.Draft202012Validator.check_schema(schema)
    v = jsonschema.Draft202012Validator(schema)

    def errors(doc):
        out = []
        for e in v.iter_errors(doc):
            # Descend into the alternatives, so the place at fault is named.
            leaves = [e]
            while leaves[0].context:
                leaves = sorted(leaves[0].context, key=lambda c: -len(c.absolute_path))
            out += [("/" + "/".join(str(p) for p in leaf.absolute_path), leaf.message) for leaf in leaves]
        return out

    return errors, f"jsonschema {jsonschema.__version__}"


def changed(doc, change):
    d = copy.deepcopy(doc)
    change(d)
    return d


def main():
    schema = json.loads(SCHEMA.read_text(encoding="utf-8"))
    errors, used = validator(schema)
    failures = 0
    print(f"validating with {used}")
    docs = {}
    for path in EXAMPLES:
        docs[path.name] = json.loads(path.read_text(encoding="utf-8"))
        found = errors(docs[path.name])
        print(f"{'accepted' if not found else 'REFUSED'}: {path.name}")
        for p, m in found[:10]:
            print(f"    {p}: {m}")
        failures += bool(found)

    groups = docs["equal-groups.explainer"]
    refused = [
        ("an unknown verb", "/steps/same/actions/mark/do",
         lambda d: d["steps"]["same"]["actions"]["mark"].update({"do": "spin"})),
        ("an unknown verb inside an each", "/steps/skip/actions/count/then/tag/do",
         lambda d: d["steps"]["skip"]["actions"]["count"]["then"]["tag"].update({"do": "erase"})),
        ("a missing required key (sequence)", "",
         lambda d: d.pop("sequence")),
        ("a missing required key (a verb's parameter)", "/steps/same/actions/mark",
         lambda d: d["steps"]["same"]["actions"]["mark"].pop("ink")),
        ("a value of the wrong type (samples)", "/samples",
         lambda d: d.update({"samples": {"a": 2, "b": 2}})),
        ("a value of the wrong type (a duration)", "/steps/same/actions/loop/dur",
         lambda d: d["steps"]["same"]["actions"]["loop"].update({"dur": [0.9]})),
        ("an areas entry without layout", "/areas/0",
         lambda d: d["areas"][0].pop("layout")),
        ("an areas entry without ratio", "/areas/0",
         lambda d: d["areas"][0].pop("ratio")),
        ("an areas ratio of one number", "/areas/0/ratio",
         lambda d: d["areas"][0].update({"ratio": [0.9]})),
        ("an areas ratio that is not numbers", "/areas/0/ratio/1",
         lambda d: d["areas"][0].update({"ratio": [0.9, "wide"]})),
        ("an areas ratio with a minimum of 0", "/areas/0/ratio/0",
         lambda d: d["areas"][0].update({"ratio": [0, 2.2]})),
        ("an empty areas", "/areas",
         lambda d: d.update({"areas": []})),
        ("an element's let that is not an object", "/elements/dot/let",
         lambda d: d["elements"]["dot"].update({"let": "i + 1"})),
        ("an element's let value that is not a value", "/elements/dot/let/k",
         lambda d: d["elements"]["dot"].update({"let": {"k": ["i"]}})),
        ("a turn on a text element", "/elements/equation/turn",
         lambda d: d["elements"]["equation"].update({"turn": 30})),
        ("a pivot on a text element", "/elements/equation/pivot",
         lambda d: d["elements"]["equation"].update({"pivot": [0, 0]})),
        ("a turn on an outline", "/elements/ring/turn",
         lambda d: d["elements"]["ring"].update({"turn": 30})),
        ("a turn on a piece", "/elements/dot/turn",
         lambda d: d["elements"]["dot"].update({"turn": 30})),
        ("a turn that is not a number", "/elements/hand/turn",
         lambda d: d["elements"].update({"hand": dict(HAND, turn=[30])})),
        ("a pivot that is not a point", "/elements/hand/pivot",
         lambda d: d["elements"].update({"hand": dict(HAND, pivot=[0])})),
        ("a turn verb whose to is not a number", "/steps/same/actions/spin/to",
         lambda d: d["steps"]["same"]["actions"].update({"spin": {"do": "turn", "target": "hand", "to": [90]}})),
        ("a document colour with neither value nor a suggested colour", "/colours/hour",
         lambda d: d.update({"colours": {"hour": {"cue": "the short hand"}}})),
        ("an appearance that is not light or dark", "/appearances/0",
         lambda d: d.update({"appearances": ["sepia"]})),
        ("an empty appearances", "/appearances",
         lambda d: d.update({"appearances": []})),
        ("a repeated appearance", "/appearances",
         lambda d: d.update({"appearances": ["dark", "dark"]})),
        ("appearances that is not an array", "/appearances",
         lambda d: d.update({"appearances": "dark"})),
        ("a document colour that is not #RRGGBB", "/colours/hour/light",
         lambda d: d.update({"colours": {"hour": {"light": "red", "dark": "#F59623"}}})),
        ("a profile that is not a name", "/profile",
         lambda d: d.update({"profile": 3})),
        ("a palette in a document's style", "/style/palette",
         lambda d: d.update({"style": {"palette": {"light": {"text": "#000000"}}}})),
        ("a plane without at", "/planes/sky",
         lambda d: d.update({"planes": {"sky": {"tilt": 90}}})),
        ("a plane tilted above 90", "/planes/sky/tilt",
         lambda d: d.update({"planes": {"sky": {"at": [0, 0], "tilt": 120}}})),
        ("a plane with a scale of 0", "/planes/sky/scale",
         lambda d: d.update({"planes": {"sky": {"at": [0, 0], "scale": 0}}})),
        ("a plane with a key it does not have", "/planes/sky/roll",
         lambda d: d.update({"planes": {"sky": {"at": [0, 0], "roll": 5}}})),
        ("a plane whose at is an expression", "/planes/sky/at/0",
         lambda d: d.update({"planes": {"sky": {"at": ["a * 10", 0]}}})),
        ("an element whose plane is a number", "/elements/dot/plane",
         lambda d: d["elements"]["dot"].update({"plane": 3})),
        ("a shot whose tilt is a list", "/shots/look/tilt",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "tilt": [30]}}})),
        ("a shot whose plane is a number", "/shots/look/plane",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "plane": 2}}})),
        ("a shot whose from is not a point", "/shots/look/from",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "tilt": 90, "from": [10]}}})),
        ("a shot whose backdrop is not a role", "/shots/look/backdrop",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "backdrop": "night.wide"}}})),
        ("a lens below 10", "/style/motion/camera/lens",
         lambda d: d.update({"style": {"motion": {"camera": {"lens": 5}}}})),
        ("an opacity above 1 on a piece", "/elements/dot/opacity",
         lambda d: d["elements"]["dot"].update({"opacity": 1.5})),
        ("an opacity below 0 on a group", "/elements/pair/opacity",
         lambda d: d["elements"].update({"pair": {"kind": "group", "members": "dot + ring", "opacity": -0.5}})),
        ("an opacity that is a list on an outline", "/elements/ring/opacity",
         lambda d: d["elements"]["ring"].update({"opacity": [0.5]})),
        ("a width of 0 on a line", "/elements/rule/width",
         lambda d: d["elements"].update({"rule": {"kind": "line", "from": [0, 0], "to": [0, 10], "width": 0}})),
        ("a width below 0 on an arrow", "/elements/pointer/width",
         lambda d: d["elements"].update({"pointer": {"kind": "arrow", "ink": "multiply", "from": [0, 0], "to": [0, 10], "width": -2}})),
        ("a width of 0 on an outline", "/elements/ring/width",
         lambda d: d["elements"]["ring"].update({"width": 0})),
        ("a width that is a list on a shape", "/elements/hand/width",
         lambda d: d["elements"].update({"hand": dict(HAND, width=[4])})),
        ("a width that is an empty string on a line", "/elements/rule/width",
         lambda d: d["elements"].update({"rule": {"kind": "line", "from": [0, 0], "to": [0, 10], "width": ""}})),
        ("a width on a text element", "/elements/equation/width",
         lambda d: d["elements"]["equation"].update({"width": 4})),
        ("a text element whose vanchor is not baseline or middle", "/elements/equation/vanchor",
         lambda d: d["elements"]["equation"].update({"vanchor": "top"})),
        ("a group without members", "/elements/pair",
         lambda d: d["elements"].update({"pair": {"kind": "group"}})),
        ("a group whose start has a progress", "/elements/pair/start/progress",
         lambda d: d["elements"].update({"pair": {"kind": "group", "members": "dot", "start": {"progress": 0}}})),
        ("a group with a width", "/elements/pair/width",
         lambda d: d["elements"].update({"pair": {"kind": "group", "members": "dot", "width": 3}})),
        ("an appear with from and rise", "/steps/same/actions/enter/rise",
         lambda d: d["steps"]["same"]["actions"].update({"enter": {"do": "appear", "target": "dot", "from": [0, 0], "rise": 10}})),
        ("an appear whose from is one number", "/steps/same/actions/enter/from",
         lambda d: d["steps"]["same"]["actions"].update({"enter": {"do": "appear", "target": "dot", "from": [0]}})),
        ("an arc entry of two numbers", "/elements/hand/points/0",
         lambda d: d["elements"].update({"hand": dict(HAND, points=[{"arc": [0, 0], "from": 0, "to": 90}])})),
        ("an arc entry with a key other than arc, from and to", "/elements/hand/points/0",
         lambda d: d["elements"].update({"hand": dict(HAND, points=[{"arc": [0, 0, 5], "from": 0, "to": 90, "sweep": 90}])})),
        ("an arc entry without to", "/elements/hand/points/0",
         lambda d: d["elements"].update({"hand": dict(HAND, points=[{"arc": [0, 0, 5], "from": 0}])})),
        ("a shot whose up is a list", "/shots/look/up",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "up": [90]}}})),
        ("a shot whose follow is a number", "/shots/look/follow",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "follow": 3}}})),
        ("a shot whose follow is not a name", "/shots/look/follow",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "follow": "g + 1"}}})),
        ("a step whose camera is not cut", "/steps/same/camera",
         lambda d: d["steps"]["same"].update({"camera": "fade"})),
        ("a step whose camera is a boolean", "/steps/same/camera",
         lambda d: d["steps"]["same"].update({"camera": True})),
        ("a set with both value and text", "/steps/same/actions/grow",
         lambda d: d["steps"]["same"]["actions"].update({"grow": {"do": "set", "value": "g", "to": 1, "text": "same"}})),
        ("a set with a value and no to", "/steps/same/actions/grow",
         lambda d: d["steps"]["same"]["actions"].update({"grow": {"do": "set", "value": "g"}})),
        ("a set with a value and a target", "/steps/same/actions/grow",
         lambda d: d["steps"]["same"]["actions"].update({"grow": {"do": "set", "value": "g", "to": 1, "target": "dot"}})),
        ("a set whose value is not a name", "/steps/same/actions/grow/value",
         lambda d: d["steps"]["same"]["actions"].update({"grow": {"do": "set", "value": ["g"], "to": 1}})),
        ("a frame without a shot", "/steps/same/actions/look",
         lambda d: d["steps"]["same"]["actions"].update({"look": {"do": "frame", "at": 1}})),
        ("a frame with a target", "/steps/same/actions/look",
         lambda d: d["steps"]["same"]["actions"].update({"look": {"do": "frame", "shot": "close", "target": "dot"}})),
        ("a frame that is a mark", "/steps/same/actions/look",
         lambda d: d["steps"]["same"]["actions"].update({"look": {"do": "frame", "shot": "close", "mark": True}})),
        ("a wait that is not the voice or a mark", "/steps/same/actions/look/wait",
         lambda d: d["steps"]["same"]["actions"].update({"look": {"do": "frame", "shot": "close", "wait": "earth"}})),
        ("a wait for a mark with no name", "/steps/same/actions/look/wait",
         lambda d: d["steps"]["same"]["actions"].update({"look": {"do": "pulse", "target": "dot", "wait": "@"}})),
        ("a frame inside an each", "/steps/same/actions/each/then/look/do",
         lambda d: d["steps"]["same"]["actions"].update({
             "each": {"do": "each", "target": "dot", "gap": 0.2, "then": {"look": {"do": "frame", "shot": "close"}}}})),
        ("a changed operation colour with no value", "/style/overrides/multiply",
         lambda d: d.update({"style": {"overrides": {"multiply": {"asked": "orange, please"}}}})),
    ]
    accepted = [
        ("a turn and a pivot on a line, an arrow and a shape",
         lambda d: d["elements"].update({
             "hand": dict(HAND, turn="30 * 2", pivot=[200, "a"]),
             "rule": {"kind": "line", "from": [0, 0], "to": [0, 10], "turn": 45},
             "pointer": {"kind": "arrow", "ink": "multiply", "from": [0, 0], "to": [0, 10], "turn": 45, "pivot": [0, 5]}})),
        ("the verb turn, with and without to, and inside an each",
         lambda d: d["steps"]["same"]["actions"].update({
             "spin": {"do": "turn", "target": "hand", "to": "a * 30", "dur": 1, "ease": "linear", "mark": True},
             "back": {"do": "turn", "target": "hand", "at": "end(spin)"},
             "each": {"do": "each", "target": "hand", "gap": 0.2, "then": {"spin": {"do": "turn", "to": 90}}}})),
        ("a group, with members, a pivot and a turn, and a repeated one with a let",
         lambda d: d["elements"].update({
             "pair": {"kind": "group", "members": "dot + ring", "pivot": [10, "a"], "turn": 30, "start": {"opacity": 0}, "z": 2, "fixed": False},
             "pairs": {"kind": "group", "repeat": 2, "let": {"k": "i"}, "when": "a > 0", "members": "dot[k]"}})),
        ("an appear from a point and from one instance, in an each too",
         lambda d: d["steps"]["same"]["actions"].update({
             "enter": {"do": "appear", "target": "dot", "from": [0, "a"], "grow": 0.25},
             "again": {"do": "appear", "target": "dot", "from": "ring", "dur": 1},
             "each": {"do": "each", "target": "dot", "gap": 0.2, "then": {"enter": {"do": "appear", "from": "ring[i]"}}}})),
        ("arc entries, with expressions, among a shape's points",
         lambda d: d["elements"].update({
             "orbit": {"kind": "shape", "ink": "line", "points": [{"arc": [440, 270, 170], "from": 270, "to": -90}]},
             "lit": dict(HAND, points=[[0, 0], {"arc": ["a", 0, 10, "a * 2"], "from": 0, "to": "a"}])})),
        ("a width, a number or an expression, on a line, an arrow, an outline and a shape",
         lambda d: (d["elements"]["ring"].update({"width": "a * 2"}),
                    d["elements"].update({
                        "hand": dict(HAND, width=12),
                        "rule": {"kind": "line", "from": [0, 0], "to": [0, 10], "width": 0.5},
                        "pointer": {"kind": "arrow", "ink": "multiply", "from": [0, 0], "to": [0, 10], "width": "a + 2"}}))),
        ("a profile, document colours by values and by a suggested colour, and a tag with an ink",
         lambda d: (d.update({"profile": "open", "colours": {
             "hour": {"light": "#B5481F", "dark": "#F59623", "cue": "the short hand"},
             "minute": {"suggested": "purple", "cue": "the long hand"}}}),
             d["steps"]["same"]["actions"].update({"card": {"do": "tag", "target": "equation", "text": "same", "ink": "hour"}}))),
        ("appearances of one, with a document colour that gives only that value",
         lambda d: d.update({"appearances": ["dark"], "colours": {"hour": {"dark": "#F59623", "cue": "the short hand"}}})),
        ("a text element placed by its vertical middle",
         lambda d: d["elements"]["equation"].update({"vanchor": "middle"})),
        ("appearances of both",
         lambda d: d.update({"appearances": ["light", "dark"]})),
        ("a changed operation colour with its values and no request",
         lambda d: d.update({"style": {"overrides": {"multiply": {"light": "#B5481F", "dark": "#F59623"}}}})),
        ("a changed operation colour with its values and the request",
         lambda d: d.update({"style": {"overrides": {"multiply": {"light": "#B5481F", "dark": "#F59623", "asked": "orange, please"}}}})),
        ("a set of a vars value, with a duration and a curve, and inside an each",
         lambda d: d["steps"]["same"]["actions"].update({
             "grow": {"do": "set", "value": "g", "to": "a + 1", "dur": 3, "ease": "linear", "at": 0.5, "wait": "voice", "mark": True},
             "each": {"do": "each", "target": "dot", "gap": 0.2, "then": {"grow": {"do": "set", "value": "g", "to": "i", "dur": 0.1}}}})),
        ("an element's opacity, a number from 0 to 1 or an expression, on a piece, an outline and a group (the capability drawing.follow)",
         lambda d: (d["elements"]["dot"].update({"opacity": 0.5}), d["elements"]["ring"].update({"opacity": "g / 10"}),
                    d["elements"].update({"pair": {"kind": "group", "members": "dot + ring", "opacity": 0}}))),
        ("an element's let of expressions", lambda d: d["elements"]["dot"].update({"let": {"k": "i + 1", "r": "k * 2"}})),
        ("a shot's follow, the name of a vars value",
         lambda d: d.update({"shots": {"close": {"region": [0, 0, 100, 100], "margin": 10, "follow": "g"}}})),
        ("a step's camera, cut", lambda d: d["steps"]["same"].update({"camera": "cut"})),
        ("a frame to a shot, with a duration, a curve and a wait, and one that cuts",
         lambda d: d["steps"]["same"]["actions"].update({
             "look": {"do": "frame", "shot": "close", "at": "a * 0.5", "dur": 1.2, "ease": "linear", "wait": "voice", "when": "a > 1"},
             "cut": {"do": "frame", "shot": "close", "at": "end(look)", "dur": 0}})),
        ("an action that waits for a mark, and a frame that does",
         lambda d: d["steps"]["same"]["actions"].update({
             "reach": {"do": "pulse", "target": "dot", "at": 0.5, "wait": "@earth"},
             "turnTo": {"do": "frame", "shot": "close", "at": 3, "wait": "@earth2"}})),
        ("planes with every key, an element's plane, a shot's tilt, plane, from and backdrop, and a camera's lens",
         lambda d: (d.update({"planes": {"sky": {"origin": [815, 815], "at": [295, 260], "height": 10, "toward": 270, "tilt": 90, "scale": 1.5}},
                              "style": {"motion": {"camera": {"lens": 35}}},
                              "shots": {"sky": {"region": [0, 0, 100, 100], "plane": "sky", "up": 270, "tilt": 90, "from": ["a * 10", 260],
                                                "backdrop": "text"},
                                        "over": {"region": [0, 0, 100, 100], "tilt": "a * 10"}}}),
                    d["elements"]["dot"].update({"plane": "sky"}))),
        ("a shot's up, a number and an expression",
         lambda d: d.update({"shots": {"look": {"region": [0, 0, 100, 100], "up": 90}, "along": {"region": [0, 0, 100, 100], "up": "a * 45"}}})),
    ]
    # The clock, with a drag act in two of its steps, and the drag acts changed one key at a time.
    clock = json.loads(CLOCK.read_text(encoding="utf-8"))
    found = errors(clock)
    print(f"{'accepted' if not found else 'REFUSED'}: {CLOCK.name}")
    for p, m in found[:10]:
        print(f"    {p}: {m}")
    failures += bool(found)

    def hour_act(d):
        return d["steps"]["hour"]["act"]

    required_what_if = {"handle": "minuteHand", "bind": "t", "range": [0, 720], "label": "do.longHandName", "reads": "do.longHandReads",
                        "goals": [{"say": "do.half", "when": "t == 510", "show": 510}]}
    what_if = dict(required_what_if, say="do.half", wrap=True, snap=5, pad=30, done="do.half",
                   actions={"show": {"do": "appear", "target": "minuteHand", "dur": 0.3},
                            "scale": {"do": "set", "value": "g", "to": 2, "at": "end(show)"}},
                   goals=[{"say": "do.half", "when": "t == was + 30", "show": "was + 30", "near": 10, "done": "do.half"}])
    drag_accepted = [
        ("a drag with a right, a pad and no wrap",
         lambda d: (hour_act(d).pop("wrap"), hour_act(d).update({"right": "t == hourT", "pad": 30}))),
        ("a drag with early set to true", lambda d: hour_act(d).update({"early": True})),
        ("a drag whose handle, range and snap are expressions",
         lambda d: hour_act(d).update({"handle": "hourHand", "range": [0, "60 * 12"], "snap": "30 * 2"})),
        ("a What if? with every key (the capability input.drag)", lambda d: d.update({"whatIf": copy.deepcopy(what_if)})),
        ("a What if? with only the keys it requires", lambda d: d.update({"whatIf": copy.deepcopy(required_what_if)})),
    ]
    drag_refused = [
        (f"a drag without {key}", "/steps/hour/act", (lambda key: lambda d: hour_act(d).pop(key))(key))
        for key in ["handle", "value", "range", "label", "reads"]
    ] + [
        (f"a drag with {key}, which is a key of a stroke or a tap", "/steps/hour/act",
         (lambda key, value: lambda d: hour_act(d).update({key: value}))(key, value))
        for key, value in [("targets", "nums"), ("need", 1), ("many", True), ("order", ["nums"]), ("bind", "t"), ("keep", True),
                           ("ink", "pencil"), ("tally", "add"), ("interrupts", True)]
    ] + [
        (f"a drag with a miss of {kind}", "/steps/hour/act/misses",
         (lambda kind: lambda d: hour_act(d)["misses"].update({kind: "do.holdIt"}))(kind))
        for kind in ["stroke", "tooMany", "order", "slip"]
    ] + [
        ("a drag whose range is one number", "/steps/hour/act/range", lambda d: hour_act(d).update({"range": [0]})),
        ("a drag whose wrap is not true or false", "/steps/hour/act/wrap", lambda d: hour_act(d).update({"wrap": "yes"})),
        ("a drag whose early is not true or false", "/steps/hour/act/early", lambda d: hour_act(d).update({"early": "yes"})),
        ("a drag whose right is a list", "/steps/hour/act/right", lambda d: hour_act(d).update({"right": [1]})),
        ("a drag whose value is not a name", "/steps/hour/act/value", lambda d: hour_act(d).update({"value": ["t"]})),
        ("an act whose input is not stroke, tap or drag", "/steps/hour/act/input", lambda d: hour_act(d).update({"input": "swipe"})),
        ("an act with no input", "/steps/hour/act", lambda d: hour_act(d).pop("input")),
        ("a What if? with axis, which it no longer has", "/whatIf", lambda d: d.update({"whatIf": dict(what_if, axis="x")})),
        ("a What if? with per, which it no longer has", "/whatIf", lambda d: d.update({"whatIf": dict(what_if, per=1)})),
    ] + [
        (f"a What if? without {key}", "/whatIf", (lambda key: lambda d: d.update({"whatIf": {k: v for k, v in what_if.items() if k != key}}))(key))
        for key in ["handle", "bind", "range", "label", "reads", "goals"]
    ] + [
        (f"a What if? goal without {key}", "/whatIf/goals/0",
         (lambda key: lambda d: d.update({"whatIf": dict(what_if, goals=[{k: v for k, v in what_if["goals"][0].items() if k != key}])}))(key))
        for key in ["say", "when", "show"]
    ] + [
        ("a What if? goal whose near is a list", "/whatIf/goals/0/near",
         lambda d: d.update({"whatIf": dict(what_if, goals=[dict(what_if["goals"][0], near=[2])])})),
        ("a What if? whose wrap is not true or false", "/whatIf/wrap", lambda d: d.update({"whatIf": dict(what_if, wrap="yes")})),
        ("a What if? with an empty list of goals", "/whatIf/goals", lambda d: d.update({"whatIf": dict(what_if, goals=[])})),
        ("a What if? with an action that has no verb", "/whatIf/actions/show",
         lambda d: d.update({"whatIf": dict(what_if, actions={"show": {"target": "minuteHand"}})})),
    ]
    stroke_refused = [
        (f"a stroke or a tap with {key}, which is a key of a drag", "/steps/skip/act",
         (lambda key, value: lambda d: d["steps"]["skip"]["act"].update({key: value}))(key, value))
        for key, value in [("handle", "dot"), ("value", "g"), ("range", [0, 1]), ("wrap", True), ("snap", 1), ("right", "g == 1"),
                           ("label", "same"), ("reads", "same"), ("early", True)]
    ] + [
        ("a stroke or a tap without targets", "/steps/skip/act", lambda d: d["steps"]["skip"]["act"].pop("targets")),
    ]

    def run(base, accepted_cases, refused_cases):
        nonlocal failures
        for what, change in accepted_cases:
            found = errors(changed(base, change))
            print(f"{'accepted' if not found else 'REFUSED'}: {what}")
            for p, m in found[:10]:
                print(f"    {p}: {m}")
            failures += bool(found)

        for what, where, change in refused_cases:
            found = errors(changed(base, change))
            named = any(p == where or (where and p.startswith(where + "/")) for p, _ in found)
            ok = bool(found) and named
            print(f"{'refused' if ok else 'NOT REFUSED AT THE PLACE CHANGED'}: {what}, at {where or '/'}")
            if not ok:
                for p, m in found[:10]:
                    print(f"    {p}: {m}")
            failures += not ok

    run(groups, accepted, refused + stroke_refused)
    run(clock, drag_accepted, drag_refused)

    print("ok" if not failures else f"{failures} failure(s)")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())

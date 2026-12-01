import CoreGraphics
import Foundation

// What a reader finds in a document's What if? by opening it, as section 15.10 lists them.

extension ExplainerDocument {
    /// The name of the step that stands for What if?'s opening in `openingDocument`.
    static let whatIfOpeningStep = "whatIfOpening"

    /// The document with What if?'s opening appended to the sequence as a step that says the last step's line and
    /// plays `whatIf.actions`, so that the picture What if? opens on is a still of the film. Nil where the document
    /// has no What if?, or cannot be read with the step.
    func openingDocument() -> ExplainerDocument? {
        guard let w = root["whatIf"]?.object, var steps = root["steps"]?.object, var sequence = root["sequence"]?.array,
            let last = sequence.last?.string, steps[Self.whatIfOpeningStep] == nil
        else { return nil }
        let lastStep = steps[last]
        guard let say = lastStep?["say"] ?? lastStep?["like"]?.string.flatMap({ steps[$0]?["say"] }) else { return nil }
        steps[Self.whatIfOpeningStep] = .object(JSONObject([("say", say), ("actions", w["actions"] ?? .object(JSONObject()))]))
        sequence.append(.string(Self.whatIfOpeningStep))
        var edited = root
        edited["steps"] = .object(steps)
        edited["sequence"] = .array(sequence)
        let json = JSONValue.object(edited)
        let checker = DocumentChecker(edited, capabilities: Self.capabilities)
        checker.check()
        guard !checker.findings.hasErrors else { return nil }
        return ExplainerDocument(json: json, findings: checker.findings, coverage: checker.coverage, expressions: checker.expressions)
    }

    /// What opening What if? on each of the document's problems finds (section 15.10): for up to three samples, the
    /// findings of `whatIfFindings(problem:)`, each reported once, from the first sample that has it.
    func whatIfFindings() -> [DocumentFinding] {
        guard root["whatIf"] != nil else { return [] }
        var out: [DocumentFinding] = []
        var seen = Set<String>()
        for values in Self.spread(samples, Self.markSamples) {
            for f in whatIfFindings(problem: values) where seen.insert(f.code.rawValue + " " + f.path).inserted { out.append(f) }
        }
        return out
    }

    /// What opening What if? finds for the do-it-with-me problem of `values`, after the steps the viewer does
    /// are done right: a handle that is not drawn when the part opens, a drag that cannot move it, a text that
    /// cannot be shown between two places of rest, a goal that Show me does not meet or that is met as it opens, a
    /// text that shows where the bound value started, and the handle's size. The findings carry the do-it-with-me
    /// problem's values. A problem the document cannot be played for gives none, since playing it reports why.
    public func whatIfFindings(problem values: [String: DocumentValue]) -> [DocumentFinding] {
        guard let w = root["whatIf"]?.object, case let .string(bind)? = w["bind"], !findings.hasErrors,
            let opening = openingDocument()
        else { return [] }
        let problem = problemsOfKind(values).doWithMe
        // The narrowest area the document is made for, which the handle's size is judged at.
        let area = areaEntries.map(\.min).min().map { Self.area(ratio: $0, longerSide: Self.dragReferenceSide) }
        func resolution(_ record: GuidedRecord) -> DocumentExplainer? {
            try? DocumentExplainer(document: opening, problem: problem, wording: nil, locale: nil, playback: DocumentPlayback(), area: area, guided: record)
        }
        // Each step the viewer does is done right, as it opens after the steps before it.
        var record = GuidedRecord()
        guard let first = resolution(record) else { return [] }
        for (k, step) in first.resolved.steps.enumerated() where step.act != nil {
            record.steps[step.name] = StepRecord()
            guard let opened = resolution(record), let act = opened.resolved.steps[k].act else { return [] }
            record.steps[step.name] = GuidedDocument.rightMarks(act)
        }
        guard let e = resolution(record), let k = e.resolved.steps.indices.last else { return [] }
        let resolved = e.resolved
        let end = resolved.steps[k].duration
        let standing = e.film.stillValues[k]
        guard let x0 = standing[bind] else { return [] }

        let g = Resolver(opening, problem: problem, layout: resolved.layout, area: area, wording: resolved.wording, locale: resolved.locale, playback: DocumentPlayback())
        g.guided = record
        for (name, x) in standing { g.varValues[name] = .number(x) }
        var out: [DocumentFinding] = []
        func report(_ severity: DocumentFinding.Severity, _ code: DocumentFinding.Code, _ path: String, _ message: String) {
            out.append(DocumentFinding(severity, code, path, values: problem, message))
        }
        func number(_ key: String, default d: Double? = nil) -> Double? { try? g.number("/whatIf/" + key, default: d, what: key) }
        guard let lo = number("range/0"), let hi = number("range/1"), let snap = number("snap", default: 1),
            let pad = number("pad", default: Self.dragDefaultPad), let handles = try? g.selection("/whatIf/handle").instances.map(\.whole), !handles.isEmpty
        else { return out }
        guard hi > lo else {
            report(.error, .eval, "/whatIf/range", "range [\(Canonical.number(lo)), \(Canonical.number(hi))] has no length")
            return out
        }
        guard snap > 0 else {
            report(.error, .eval, "/whatIf/snap", "snap is \(Canonical.number(snap)), not more than 0")
            return out
        }

        // The handle is drawn when the part opens, where the viewer can take hold of it.
        for h in handles {
            guard let probe = e.probe(h, step: k, at: end, value: bind), let shape = probe.shape(at: x0) else { continue }
            if shape.parts.isEmpty {
                report(.error, .eval, "/whatIf/handle", "What if?: \(h) is not drawn when the part opens (its opacity is under \(Canonical.number(HandleProbe.visible))), so the viewer has nothing to take hold of; show it in actions")
            }
        }

        // The roles and the scale the handle is judged at.
        let roles = DocumentRoles(colours: colours, overrides: overridingColours)
        let scale = area.map { Double(min($0.width / resolved.size.width, $0.height / resolved.size.height)) }
            ?? Self.dragReferenceSide / Double(max(resolved.size.width, resolved.size.height))
        judgeHandles(
            HandleJudging(
                label: "What if?", path: "/whatIf", value: bind, object: w, lo: lo, hi: hi, snap: snap, pad: pad, wraps: w["wrap"] == .bool(true), x0: x0,
                handles: handles, standing: standing, spacing: false, drawnWith: standing),
            g: g, roles: roles, scale: scale, area: area, values: problem, film: e.film, into: &out)

        // The goals, in order, each met by Show me.
        var m = x0
        for (j, goal) in (w["goals"]?.array ?? []).enumerated() {
            let gp = "/whatIf/goals/\(j)"
            guard let go = goal.object else { continue }
            let was = m
            func at(_ x: Double) { g.varValues[bind] = .number(x) }
            at(m)
            if go["near"] != nil, let near = try? g.number(gp + "/near", locals: ["was": .number(was)], what: "near"), !(near > 0) {
                report(.error, .eval, gp + "/near", "near is \(Canonical.number(near)), not more than 0")
            }
            if (try? g.truth(gp + "/when", locals: ["was": .number(was)])) == true {
                report(.warning, .eval, gp + "/when", "goal \(j + 1) is met as it opens, with \(bind) \(Canonical.number(m)), where each goal before it has been met by Show me, so the viewer is asked for what is already so; write it against was, the value as the goal opened")
            }
            g.locals.append(["was": .number(was)])
            if let say = go["say"]?.string {
                do { _ = try g.fill(say, at: gp + "/say") } catch { report(.error, .eval, gp + "/say", "What if?: goal \(j + 1)'s line cannot be said as it opens, with \(bind) \(Canonical.number(m)): \(error.message)") }
            }
            g.locals.removeLast()
            let to: Double
            do {
                to = try g.number(gp + "/show", locals: ["was": .number(was)], what: "show")
            } catch {
                report(.error, .eval, gp + "/show", "goal \(j + 1)'s show cannot be evaluated with \(bind) \(Canonical.number(m)): \(error.message)")
                continue
            }
            var shows = true
            if to < lo - 1e-9 || to > hi + 1e-9 {
                report(.error, .eval, gp + "/show", "goal \(j + 1) shows \(bind) \(Canonical.number(to)) with \(bind) \(Canonical.number(m)), outside the range [\(Canonical.number(lo)), \(Canonical.number(hi))], so Show me would not meet it")
                shows = false
            } else if abs((to - lo) / snap - ((to - lo) / snap).rounded()) > 1e-9 {
                report(.error, .eval, gp + "/show", "goal \(j + 1) shows \(bind) \(Canonical.number(to)) with \(bind) \(Canonical.number(m)), which is not \(Canonical.number(lo)) plus a multiple of snap \(Canonical.number(snap)), so Show me would not meet it")
                shows = false
            }
            at(to)
            if shows {
                if (try? g.truth(gp + "/when", locals: ["was": .number(was)])) == false {
                    report(.error, .eval, gp + "/show", "goal \(j + 1) shows \(bind) \(Canonical.number(to)) with \(bind) \(Canonical.number(m)), where its when is not met, so Show me would not meet it")
                    shows = false
                }
            }
            g.locals.append(["was": .number(was)])
            if let done = go["done"]?.string {
                do { _ = try g.fill(done, at: gp + "/done") } catch { report(.error, .eval, gp + "/done", "What if?: goal \(j + 1)'s line when it is met cannot be said, with \(bind) \(Canonical.number(to)): \(error.message)") }
            }
            g.locals.removeLast()
            if shows { m = to }
        }
        g.varValues[bind] = .number(x0)

        // A text that shows what the bound value started from, which does not change as the viewer drags.
        out += startingNames(in: e, step: k, at: end, bind: bind, resolver: g, problem: problem)
        return out
    }

    /// The names in `names` of the parameters that the value `bind` starts from, directly or through a `let`.
    private func startingParameters(of bind: String) -> Set<String> {
        func named(_ path: String) -> Set<String> {
            var found = Set<String>()
            expressions[path]?.root.walk { if case let .name(n) = $0.kind { found.insert(n) } }
            return found
        }
        var seen = Set<String>()
        var out = Set<String>()
        var todo = Array(named("/vars/" + bind))
        while let n = todo.popLast() {
            guard seen.insert(n).inserted else { continue }
            if root["params"]?[n] != nil { out.insert(n) } else if root["let"]?[n] != nil { todo += named("/let/" + n) }
        }
        return out
    }

    /// Whether the `let` `name` names the value `bind`, directly or through another `let`.
    private func followsLet(_ name: String, bind: String, seen: inout Set<String>) -> Bool {
        guard seen.insert(name).inserted, root["let"]?[name] != nil else { return false }
        var names = Set<String>()
        expressions["/let/" + name]?.root.walk { if case let .name(n) = $0.kind { names.insert(n) } }
        return names.contains(bind) || names.contains { followsLet($0, bind: bind, seen: &seen) }
    }

    /// The warnings for a text visible in What if?, or a line it says, that names a parameter the bound value
    /// starts from, directly or through a `let` that does not name the bound value.
    private func startingNames(in e: DocumentExplainer, step k: Int, at end: Double, bind: String, resolver g: Resolver, problem: [String: DocumentValue]) -> [DocumentFinding] {
        let starts = startingParameters(of: bind)
        guard !starts.isEmpty else { return [] }
        /// The parameter among `starts` that the value `name` shows the start of, if any.
        func stale(_ name: String, _ seen: inout Set<String>) -> String? {
            guard seen.insert(name).inserted, name != bind else { return nil }
            if root["params"]?[name] != nil { return starts.contains(name) ? name : nil }
            guard root["let"]?[name] != nil else { return nil }
            var names = Set<String>()
            expressions["/let/" + name]?.root.walk { if case let .name(n) = $0.kind { names.insert(n) } }
            var followed = Set<String>()
            if names.contains(bind) || names.contains(where: { followsLet($0, bind: bind, seen: &followed) }) { return nil }
            for n in names.sorted() { if let found = stale(n, &seen) { return found } }
            return nil
        }
        func placeholders(of entry: String) -> [String] {
            guard let (found, _, _) = g.filler.lookup(entry) else { return [] }
            guard let source = found.string ?? found["text"]?.string else { return [] }
            return PlaceholderText(source).placeholders.map(\.name)
        }
        var out: [DocumentFinding] = []
        var told = Set<String>()
        func check(_ entry: String, path: String, what: String) {
            for name in placeholders(of: entry) {
                var seen = Set<String>()
                if let p = stale(name, &seen), told.insert(path + p).inserted {
                    out.append(DocumentFinding(
                        .warning, .eval, path, values: problem,
                        "What if?: \(what) shows {\(name)}, which comes from \(p), the value \(bind) starts from, so it stays as \(p) has it while the viewer drags \(bind); show something that names \(bind)"))
                }
            }
        }
        var visible = Set<String>()
        func collect(_ element: SceneElement, _ opacity: Double) {
            let o = opacity * element.opacity
            if case let .group(members) = element.kind { members.forEach { collect($0, o) } }
            if o >= HandleProbe.visible { visible.insert(String(element.id.split(separator: ".").first ?? "")) }
        }
        e.still(after: k).elements.forEach { collect($0, 1) }
        for (name, element) in root["elements"]?.object?.entries ?? [] where visible.contains(name) && element["kind"] == .string("text") {
            if let entry = element["text"]?.string { check(entry, path: DocumentPath.join("/elements", name, "text"), what: "the text \(name)") }
        }
        if let w = root["whatIf"]?.object {
            for key in ["say", "label", "reads", "done"] { if let entry = w[key]?.string { check(entry, path: "/whatIf/" + key, what: "the line \(key)") } }
            for (j, goal) in (w["goals"]?.array ?? []).enumerated() {
                for key in ["say", "done"] {
                    if let entry = goal[key]?.string { check(entry, path: "/whatIf/goals/\(j)/" + key, what: "goal \(j + 1)'s \(key)") }
                }
            }
        }
        return out
    }
}

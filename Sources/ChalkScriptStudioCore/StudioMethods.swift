#if os(macOS)
import ChalkScript
import ChalkScriptMCP
import struct ChalkScript.Scene
import Foundation

extension StudioModel {
    /// Answers one request of the helper protocol (`docs/studio/helper-protocol.md`, section 6).
    /// `hello` is answered by the listener and never reaches here.
    public func respond(to method: String, params: ChalkScriptMCP.JSONObject, client: Implementation?) -> StudioReply {
        do {
            return .result(try answer(method, params, client))
        } catch {
            return .error(code: error.code, message: error.message)
        }
    }

    private func answer(_ method: String, _ params: WireObject, _ client: Implementation?) throws(MethodError) -> WireJSON {
        switch method {
        case Studio.Method.list:
            guard let folder else { throw MethodError.noProject }
            note("list", client: client)
            return .object([
                "project": .string(folder.lastPathComponent),
                "documents": .array(documents.map {
                    DocumentSummary(doc: $0.name, title: $0.title, hash: $0.hash, errors: $0.errors, warnings: $0.warnings).json
                }),
            ])

        case Studio.Method.read:
            let name = try Self.string(params, "doc")
            let pointer = try Self.string(params, "pointer", required: false) ?? ""
            let d = try existing(name)
            guard let doc = d.document else { throw MethodError.unreadable(d) }
            guard let value = doc.json.value(at: pointer) else { throw Self.noValue(pointer, in: doc.json, name) }
            note("read \(name)\(pointer)", client: client)
            return .object(["hash": .string(doc.shortHash), "value": Bridge.wire(value)])

        case Studio.Method.patch:
            let name = try Self.string(params, "doc")
            let base = try Self.string(params, "base")
            guard let raw = params["ops"]?.array else {
                throw MethodError(code: Studio.RPCError.invalidParams, "ops must be an array of JSON Patch operations.")
            }
            var ops: [DocJSON] = []
            for op in raw {
                guard let o = Bridge.doc(op) else {
                    throw MethodError(code: Studio.RPCError.invalidParams, "An operation holds a number that is not finite.")
                }
                ops.append(o)
            }
            let result = try patch(name, base: base, ops: ops)
            var reply = WireObject()
            reply["applied"] = .bool(result.applied)
            reply["hash"] = .string(result.hash)
            if result.applied, let d = document(named: name) {
                // The counts include what the samples' evaluation finds, as `check` gives them.
                reply["errors"] = .int(d.errors)
                reply["warnings"] = .int(d.warnings)
                // A result the reader accepts can still fail for a sample, which refuses nothing but means the
                // document does not play: say so, with the first finding that stops it (errors come first).
                if let stops = d.findings.first, stops.severity == .error {
                    reply["plays"] = .bool(false)
                    reply["findings"] = .array([Bridge.wire(stops.json)])
                }
                note("edit \(name): applied", client: client)
            } else {
                reply["errors"] = .int(result.errors)
                reply["warnings"] = .int(result.warnings)
                reply["findings"] = .array(result.findings.map { Bridge.wire($0.json) })
                note("edit \(name): refused", client: client)
            }
            return .object(reply)

        case Studio.Method.check:
            let name = try Self.string(params, "doc")
            let pointer = try Self.string(params, "pointer", required: false) ?? ""
            let d = try existing(name)
            if let doc = d.document, doc.json.value(at: pointer) == nil { throw Self.noValue(pointer, in: doc.json, name) }
            let selected = d.findings.filter { pointer.isEmpty || $0.path == pointer || $0.path.hasPrefix(pointer + "/") }
            note("check \(name)\(pointer)", client: client)
            return .object([
                "hash": .string(d.hash), "errors": .int(d.errors), "warnings": .int(d.warnings),
                "findings": .array(selected.map { Bridge.wire($0.json) }),
            ])

        case Studio.Method.show:
            let name = try Self.string(params, "doc")
            if params["part"] != nil { return try showWhatIf(name, params, client) }
            let step = try Self.string(params, "step", required: false)
            var problem: [String: DocumentValue]?
            if let p = params["problem"] { problem = try Self.problemValues(p) }
            let wantsImage: Bool
            switch params["image"] {
            case nil: wantsImage = false
            case let .bool(b)?: wantsImage = b
            default: throw MethodError(code: Studio.RPCError.invalidParams, "image must be true or false.")
            }
            var ratio: Double?
            if let r = params["ratio"] {
                guard let n = r.double, n > 0, n.isFinite else {
                    throw MethodError(code: Studio.RPCError.invalidParams, "ratio must be a number greater than 0, the area's width over its height.")
                }
                ratio = n
            }
            var appearance: Appearance?
            if let a = params["appearance"] {
                guard let asked = a.string.flatMap(Appearance.init(rawValue:)) else {
                    throw MethodError(code: Studio.RPCError.invalidParams, "appearance must be light or dark.")
                }
                appearance = asked
            }
            // A moment, or up to nine of them for one picture.
            var asked: [Double] = []
            var several = false
            if let t = params["at"] {
                if let list = t.array {
                    let numbers = list.compactMap(\.double)
                    guard (1...9).contains(list.count), numbers.count == list.count, numbers.allSatisfy({ $0 >= 0 && $0.isFinite }) else {
                        throw MethodError(code: Studio.RPCError.invalidParams,
                                          "at lists from one to nine moments, each a number of seconds from the step's start, 0 or more.")
                    }
                    several = true
                    asked = numbers
                } else {
                    guard let n = t.double, n >= 0, n.isFinite else {
                        throw MethodError(code: Studio.RPCError.invalidParams, "at must be a number of seconds from the step's start, 0 or more.")
                    }
                    asked = [n]
                }
            }
            let reduceMotion: Bool
            switch params["reduceMotion"] {
            case nil: reduceMotion = false
            case let .bool(b)?: reduceMotion = b
            default: throw MethodError(code: Studio.RPCError.invalidParams, "reduceMotion must be true or false.")
            }
            var wantsBounds = false
            var boundNames: [String]?
            switch params["bounds"] {
            case nil: break
            case let .bool(b)?: wantsBounds = b
            case let .array(list)?:
                let names = list.compactMap(\.string).filter { !$0.isEmpty }
                guard !names.isEmpty, names.count == list.count else {
                    throw MethodError(code: Studio.RPCError.invalidParams, "bounds must be true, or an array of names of parts, elements or instances such as leaf[3].")
                }
                wantsBounds = true
                boundNames = names
            default:
                throw MethodError(code: Studio.RPCError.invalidParams, "bounds must be true, or an array of names of parts, elements or instances such as leaf[3].")
            }
            let shown = try show(name, step: step, problem: problem)
            if let made = shaped?.made, let unknown = boundNames?.first(where: { !made.names($0) }) {
                throw MethodError(code: Studio.RPCError.invalidParams, "bounds names \(unknown), which is no part or element of \(name).")
            }
            var reply: WireObject = ["step": .string(shown.step), "index": .int(shown.index + 1), "count": .int(shown.count)]
            // Each moment asked: nil for the step's still, since a moment at the step's end, as the timeline
            // writes it to a tenth, is the still.
            var moments: [Double?] = []
            if let e = shaped?.shown {
                let timeline = StepTimeline.make(e, step: shown.index, reduceMotion: reduceMotion)
                reply["timeline"] = .string(timeline.text)
                let length = Canonical.number((timeline.length * 10).rounded() / 10)
                for at in asked {
                    guard at <= timeline.length + 0.05 else {
                        throw MethodError(code: Studio.ErrorCode.failed,
                                          "at \(Canonical.number(at)) is past the end of the step \(shown.step), which lasts \(length) s "
                                          + (reduceMotion ? "with Reduce Motion; " : "as played; ")
                                          + "at is in the seconds of the step's timeline, from 0 to \(length).")
                    }
                    moments.append(at < timeline.length - 1e-6 ? at : nil)
                }
            } else {
                moments = asked.map { _ in nil }
            }
            let moment = several ? nil : moments.first.flatMap { $0 }
            // Without a ratio, the picture is at the shape the window is showing.
            let shape = ratio ?? shownRatio ?? Double(Scene.stage.width / Scene.stage.height)
            // Without an appearance, the picture is in the one the window is previewing.
            if reduceMotion { reply["reduceMotion"] = .bool(true) }

            // Each value a `set` changes, as the picture draws it at a moment.
            func values(at moment: Double?) -> WireObject? {
                guard let e = shaped?.shown else { return nil }
                let v = (reduceMotion ? nil : moment).map { e.values(step: shown.index, at: StepTimeline.clock(e, step: shown.index, atPlayed: $0)) }
                    ?? e.values(step: shown.index, at: .infinity)
                return Self.valuesObject(v)
            }
            // What lies at an edge of the picture, nearest first, whether or not the picture is asked for, and the
            // boxes of what is drawn, when asked for.
            func edgesAndBounds(_ object: inout WireObject, at moment: Double?) {
                guard let e = shaped?.made else { return }
                if let edges = StepPicture.edges(e, step: shown.index, at: moment, reduceMotion: reduceMotion, ratio: shape) {
                    object["edges"] = .array(edges.map {
                        .object(["id": .string($0.id), "side": .string($0.side.rawValue), "distance": Self.rounded($0.distance, 10)])
                    })
                }
                if wantsBounds {
                    let boxes = StepPicture.bounds(e, step: shown.index, at: moment, reduceMotion: reduceMotion, ratio: shape, of: boundNames)
                    object["bounds"] = .array(boxes.map {
                        .object(["id": .string($0.id), "box": .array([$0.box.minX, $0.box.minY, $0.box.width, $0.box.height].map { Self.rounded(Double($0), 1) })])
                    })
                }
            }
            func describe(_ picture: StepPicture.Picture) {
                reply["image"] = .object(["data": .string(picture.png.base64EncodedString()), "mimeType": .string("image/png")])
                reply["ratio"] = .number(Canonical.number((picture.ratio * 100).rounded() / 100))
                reply["layout"] = .string(picture.layout)
                if let drawn = picture.drawn { reply["drawn"] = .number(Canonical.number((drawn * 100).rounded() / 100)) }
                reply["appearance"] = .string(picture.appearance.used.rawValue)
                if picture.appearance.differs { reply["notMadeFor"] = .string(picture.appearance.asked.rawValue) }
            }

            if several {
                if wantsImage, let e = shaped?.made,
                   let picture = StepPicture.sheet(
                       e, step: shown.index, at: moments, labels: asked, reduceMotion: reduceMotion, ratio: shape, appearance: appearance ?? previewAppearance) {
                    describe(picture)
                }
                var list: [ChalkScriptMCP.JSONValue] = []
                for (at, m) in zip(asked, moments) {
                    var object: WireObject = ["at": .number(Canonical.number(at))]
                    if reply["image"] != nil {
                        if let v = values(at: m) { object["values"] = .object(v) }
                        if let e = shaped?.made, let c = StepPicture.camera(e, step: shown.index, at: m, reduceMotion: reduceMotion, ratio: shape) {
                            object["camera"] = .object(Self.cameraObject(c))
                        }
                    }
                    edgesAndBounds(&object, at: m)
                    list.append(.object(object))
                }
                reply["moments"] = .array(list)
            } else {
                if wantsImage, let e = shaped?.made,
                   let picture = StepPicture.png(
                       e, step: shown.index, at: moment, reduceMotion: reduceMotion, ratio: shape, appearance: appearance ?? previewAppearance) {
                    describe(picture)
                    if let at = asked.first { reply["at"] = .number(Canonical.number(at)) }
                    if let v = values(at: moment) { reply["values"] = .object(v) }
                    // What the camera shows, and how much of the area the layout's picture fills.
                    if let c = picture.camera { reply["camera"] = .object(Self.cameraObject(c)) }
                }
                edgesAndBounds(&reply, at: moment)
            }
            note("show \(name) \(shown.step)", client: client)
            return .object(reply)

        case Studio.Method.mark:
            let name = try Self.string(params, "doc")
            if params["part"] != nil { return try markWhatIf(name, params, client) }
            let step = try Self.string(params, "step")
            guard params["goal"] == nil else {
                throw MethodError(code: Studio.RPCError.invalidParams, "goal belongs to part: \"whatIf\"; a step is marked without it.")
            }
            guard let list = params["marks"]?.array, (1...Self.markLimit).contains(list.count) else {
                throw MethodError(code: Studio.RPCError.invalidParams, "marks must list from one to \(Self.markLimit) marks, each a tap, stroke, drag, adjust, activate, release or map.")
            }
            var aims: [MarkRequest] = []
            for m in list { aims.append(try Self.request(m)) }
            guard !aims.contains(where: \.isShowMe) else {
                throw MethodError(code: Studio.RPCError.invalidParams, "{\"showMe\": true} is a mark of What if?; make it with part: \"whatIf\" and no step.")
            }
            var early = false
            if let v = params["early"] {
                guard let b = v.bool else { throw MethodError(code: Studio.RPCError.invalidParams, "early is true or false.") }
                early = b
            }
            let ends = aims.filter { if case .lineEnds = $0 { true } else { false } }.count
            guard ends == 0 || (early && ends == 1) else {
                throw MethodError(code: Studio.RPCError.invalidParams, "{\"lineEnds\": true} ends the instruction that the marks of a call with early are made during, once; without early there is none to end.")
            }
            var learnerSteps = LearnerSteps.every
            if let v = params["fading"] {
                guard let n = v.int, n >= 1 else { throw MethodError(code: Studio.RPCError.invalidParams, "fading must be a visit, a whole number from 1.") }
                learnerSteps = .fading(visit: n)
            }
            let d = try existing(name)
            guard let doc = d.document else { throw MethodError.unreadable(d) }
            // Without a problem, the one do it with me is played on for the problem the window plays.
            let problem: [String: DocumentValue]
            if let given = params["problem"] {
                problem = try Self.problemValues(given)
                let outside = doc.check(problem: problem)
                guard outside.isEmpty else {
                    throw MethodError(code: Studio.ErrorCode.failed,
                                      "The problem is outside \(name)'s parameters: " + outside.map(\.message).joined(separator: "; ") + ".")
                }
            } else {
                problem = doc.problemsOfKind(self.problem(for: name)).doWithMe
            }
            var lines: [String] = []
            var headerLines = 0
            var done = false
            do throws(GuidedTrial.Refusal) {
                var trial = try GuidedTrial.open(document: doc, problem: problem, step: step, learnerSteps: learnerSteps, whileSaying: early)
                lines = MarkAccount.opening(trial.opening, in: name)
                headerLines = lines.count
                let drag = trial.opening.drag
                if early { lines.append(MarkAccount.saying(trial.opening)) }
                for (k, request) in aims.enumerated() {
                    switch request {
                    case let .mark(aim):
                        let made = try trial.make(aim)
                        lines += MarkAccount.attempt(k + 1, made, of: trial.opening.need)
                    case let .drag(aim):
                        lines += MarkAccount.drag(k + 1, try trial.drag(aim), value: drag?.value ?? "value", lo: drag?.lo ?? 0, hi: drag?.hi ?? 0)
                    case .release:
                        lines += MarkAccount.drag(k + 1, try trial.release(), value: drag?.value ?? "value", lo: drag?.lo ?? 0, hi: drag?.hi ?? 0)
                    case let .adjust(places):
                        lines += MarkAccount.voiceOver(k + 1, try trial.adjust(by: places), value: drag?.value ?? "value")
                    case .activate:
                        lines += MarkAccount.voiceOver(k + 1, try trial.activate(), value: drag?.value ?? "value")
                    case let .map(name, values):
                        lines += MarkAccount.drag(k + 1, try trial.mapping(on: name, at: values), value: drag?.value ?? "value", lo: drag?.lo ?? 0, hi: drag?.hi ?? 0)
                    case .lineEnds:
                        lines += MarkAccount.lineEnd(trial.endLine(), value: drag?.value ?? "value", began: drag?.began)
                    case .showMe:
                        break
                    }
                }
                if trial.saying { lines += MarkAccount.lineEnd(trial.endLine(), value: drag?.value ?? "value", began: drag?.began) }
                done = trial.finished
            } catch {
                throw MethodError(code: error.noStep ? Studio.ErrorCode.noStep : Studio.ErrorCode.failed, error.message)
            }
            note("mark \(name) \(step)", client: client)
            return .object([
                "text": .string(lines.joined(separator: "\n")), "done": .bool(done),
                "headerLines": .int(headerLines),
                "headerKey": .string(MarkAccount.headerKey(document: name, hash: d.hash, step: step, problem: problem, learnerSteps: learnerSteps)),
            ])

        case Studio.Method.create:
            let title = try Self.string(params, "title")
            let name = try Self.string(params, "name", required: false)
            let source = try Self.string(params, "from", required: false)
            let made = try make(title: title, name: name, from: source)
            guard let doc = made.document else { throw MethodError.unreadable(made) }
            note("create \(made.name)", client: client)
            return .object([
                "doc": .string(made.name), "hash": .string(made.hash),
                "errors": .int(made.errors), "warnings": .int(made.warnings),
                "value": Bridge.wire(doc.json),
            ])

        case Studio.Method.guide:
            let topic = try Self.string(params, "topic", required: false)
            note("guide \(topic ?? "")", client: client)
            guard let topic, !topic.isEmpty else { return .object(["text": .string(guide.contents)]) }
            guard let text = guide.topic(topic) else {
                throw MethodError(code: Studio.ErrorCode.failed,
                                  "The guide has no topic \(topic); its topics are \(guide.names.joined(separator: ", ")).")
            }
            return .object(["text": .string(text)])

        default:
            throw MethodError(code: Studio.RPCError.methodNotFound, "ChalkScript Studio has no method \(method).")
        }
    }

    /// The part a call names, which is What if? alone (`part: "whatIf"`).
    private static func part(_ params: WireObject) throws(MethodError) {
        guard params["part"]?.string == "whatIf" else {
            throw MethodError(code: Studio.RPCError.invalidParams, "part must be \"whatIf\", the part after do it with me; leave it out for a step.")
        }
    }

    /// The problem What if? is played on: the one given, or the one do it with me is played on for the problem the window plays.
    private func whatIfProblem(_ name: String, _ doc: ExplainerDocument, _ params: WireObject) throws(MethodError) -> [String: DocumentValue] {
        guard let given = params["problem"] else { return doc.problemsOfKind(self.problem(for: name)).doWithMe }
        let problem = try Self.problemValues(given)
        let outside = doc.check(problem: problem)
        guard outside.isEmpty else {
            throw MethodError(code: Studio.ErrorCode.failed,
                              "The problem is outside \(name)'s parameters: " + outside.map(\.message).joined(separator: "; ") + ".")
        }
        return problem
    }

    /// `step.mark` with `part: "whatIf"` (section 6.9 of the helper protocol).
    private func markWhatIf(_ name: String, _ params: WireObject, _ client: Implementation?) throws(MethodError) -> WireJSON {
        try Self.part(params)
        guard params["step"] == nil else {
            throw MethodError(code: Studio.RPCError.invalidParams, "part names What if?, which is not a step: leave step out.")
        }
        guard params["fading"] == nil else {
            throw MethodError(code: Studio.RPCError.invalidParams, "fading chooses which steps the viewer does; What if? is played after every step the viewer does.")
        }
        var goal = 0
        if let g = params["goal"] {
            guard let n = g.int, n >= 0 else { throw MethodError(code: Studio.RPCError.invalidParams, "goal is the goal to open, a whole number from 0.") }
            goal = n
        }
        guard let list = params["marks"]?.array, (1...Self.markLimit).contains(list.count) else {
            throw MethodError(code: Studio.RPCError.invalidParams, "marks must list from one to \(Self.markLimit) marks, each a drag, release, adjust, activate, map or showMe.")
        }
        var aims: [MarkRequest] = []
        for m in list { aims.append(try Self.request(m)) }
        var early = false
        if let v = params["early"] {
            guard let b = v.bool else { throw MethodError(code: Studio.RPCError.invalidParams, "early is true or false.") }
            early = b
        }
        let ends = aims.filter { if case .lineEnds = $0 { true } else { false } }.count
        guard ends == 0 || (early && ends == 1) else {
            throw MethodError(code: Studio.RPCError.invalidParams, "{\"lineEnds\": true} ends the goal's line that the marks of a call with early are made during, once; without early there is none to end.")
        }
        let d = try existing(name)
        guard let doc = d.document else { throw MethodError.unreadable(d) }
        let problem = try whatIfProblem(name, doc, params)
        var lines: [String] = []
        var headerLines = 0
        var done = false
        do throws(GuidedTrial.Refusal) {
            var trial = try WhatIfTrial.open(document: doc, problem: problem, goal: goal, whileSaying: early)
            let o = trial.opening
            lines = MarkAccount.whatIfOpening(o, in: name)
            headerLines = lines.count
            if early { lines.append(MarkAccount.whatIfSaying(o)) }
            for (k, request) in aims.enumerated() {
                switch request {
                case let .mark(aim): lines += MarkAccount.whatIfIgnored(k + 1, aim)
                case let .drag(aim): lines += MarkAccount.whatIf(k + 1, try trial.drag(aim), o)
                case .release: lines += MarkAccount.whatIf(k + 1, try trial.release(), o)
                case let .adjust(places): lines += MarkAccount.whatIf(k + 1, try trial.adjust(by: places), o)
                case .activate: lines += MarkAccount.whatIf(k + 1, try trial.activate(), o)
                case let .map(on, values): lines += MarkAccount.whatIf(k + 1, try trial.mapping(on: on, at: values), o)
                case .showMe: lines += MarkAccount.whatIf(k + 1, trial.showMe(), o)
                case .lineEnds: lines += MarkAccount.whatIfLineEnd(trial.endLine(), o)
                }
            }
            if trial.saying { lines += MarkAccount.whatIfLineEnd(trial.endLine(), o) }
            done = trial.met
        } catch {
            throw MethodError(code: error.noStep ? Studio.ErrorCode.noStep : Studio.ErrorCode.failed, error.message)
        }
        note("mark \(name) whatIf \(goal)", client: client)
        return .object([
            "text": .string(lines.joined(separator: "\n")), "done": .bool(done),
            "headerLines": .int(headerLines),
            "headerKey": .string(MarkAccount.headerKey(document: name, hash: d.hash, step: "whatIf \(goal)", problem: problem, learnerSteps: .every)),
        ])
    }

    /// `step.show` with `part: "whatIf"` (section 6.6 of the helper protocol): the picture and the texts with the bound value at `value`.
    /// It does not play in the window.
    private func showWhatIf(_ name: String, _ params: WireObject, _ client: Implementation?) throws(MethodError) -> WireJSON {
        try Self.part(params)
        for key in ["step", "at", "bounds", "reduceMotion", "goal"] where params[key] != nil {
            throw MethodError(code: Studio.RPCError.invalidParams, "\(key) does not go with part \"whatIf\": its picture is of the bound value, given by value.")
        }
        var wantsImage = true
        if let i = params["image"] {
            guard let b = i.bool else { throw MethodError(code: Studio.RPCError.invalidParams, "image must be true or false.") }
            wantsImage = b
        }
        var ratio: Double?
        if let r = params["ratio"] {
            guard let n = r.double, n > 0, n.isFinite else {
                throw MethodError(code: Studio.RPCError.invalidParams, "ratio must be a number greater than 0, the area's width over its height.")
            }
            ratio = n
        }
        var appearance: Appearance?
        if let a = params["appearance"] {
            guard let asked = a.string.flatMap(Appearance.init(rawValue:)) else {
                throw MethodError(code: Studio.RPCError.invalidParams, "appearance must be light or dark.")
            }
            appearance = asked
        }
        var asked: Double?
        if let v = params["value"] {
            guard let n = v.double, n.isFinite else { throw MethodError(code: Studio.RPCError.invalidParams, "value must be a number: the bound value to show.") }
            asked = n
        }
        let d = try existing(name)
        guard let doc = d.document else { throw MethodError.unreadable(d) }
        let problem = try whatIfProblem(name, doc, params)
        let trial: WhatIfTrial
        do throws(GuidedTrial.Refusal) { trial = try WhatIfTrial.open(document: doc, problem: problem, goal: 0) } catch {
            throw MethodError(code: Studio.ErrorCode.failed, error.message)
        }
        let o = trial.opening
        let value = asked ?? o.began
        guard value >= o.lo, value <= o.hi else {
            throw MethodError(code: Studio.RPCError.invalidParams,
                              "value \(Canonical.number(value)) is outside the range of \(o.value), \(Canonical.number(o.lo)) to \(Canonical.number(o.hi)).")
        }
        let shape = ratio ?? shownRatio ?? Double(Scene.stage.width / Scene.stage.height)
        guard let view = StepPicture.whatIf(trial.guided, value: value, ratio: shape) else {
            throw MethodError(code: Studio.ErrorCode.failed, "What if? cannot be drawn on this problem.")
        }
        var reply: WireObject = [
            "part": .string("whatIf"), "step": .string("What if?"), "name": .string(o.value), "value": .number(Canonical.number(value)),
            "range": .array([Self.rounded(o.lo, 10_000), Self.rounded(o.hi, 10_000)]), "snap": Self.rounded(o.snap, 10_000),
            "texts": .array(view.texts.map { .object(["id": .string($0.id), "text": .string($0.text)]) }),
        ]
        reply["values"] = .object([o.value: Self.rounded(value, 10_000)])
        reply["layout"] = .string(view.layout)
        if wantsImage, let picture = StepPicture.png(view, ratio: shape, appearance: appearance ?? previewAppearance) {
            reply["image"] = .object(["data": .string(picture.png.base64EncodedString()), "mimeType": .string("image/png")])
            reply["ratio"] = .number(Canonical.number((picture.ratio * 100).rounded() / 100))
            if let drawn = picture.drawn { reply["drawn"] = .number(Canonical.number((drawn * 100).rounded() / 100)) }
            reply["appearance"] = .string(picture.appearance.used.rawValue)
            if picture.appearance.differs { reply["notMadeFor"] = .string(picture.appearance.asked.rawValue) }
        }
        note("show \(name) whatIf", client: client)
        return .object(reply)
    }

    /// The most marks one call makes.
    static let markLimit = 24

    /// A problem as the wire gives it: an object of numbers, truth values and strings.
    private static func problemValues(_ p: WireJSON) throws(MethodError) -> [String: DocumentValue] {
        guard let o = p.object else { throw MethodError(code: Studio.RPCError.invalidParams, "problem must be an object of parameter values.") }
        var values: [String: DocumentValue] = [:]
        for m in o.members {
            guard let j = Bridge.doc(m.value), let v = DocumentValue(json: j) else {
                throw MethodError(code: Studio.RPCError.invalidParams, "The value of \(m.key) must be a number, true, false or a string.")
            }
            values[m.key] = v
        }
        return values
    }

    /// What one entry of `marks` asks for.
    enum MarkRequest {
        case mark(GuidedTrial.Aim)
        case drag(GuidedTrial.DragAim)
        case release
        case adjust(Int)
        case activate
        case map(on: String?, at: [Double]?)
        /// The instruction that the marks are being made during ends here.
        case lineEnds
        /// What if?'s Show me.
        case showMe

        var isShowMe: Bool { if case .showMe = self { true } else { false } }
    }

    static let markForms =
        "A mark is {\"tap\": [x, y]} or {\"tap\": \"ten[0]\"}, or {\"stroke\": [[x, y], ...]} or {\"stroke\": \"ten[0]\"} or {\"stroke\": [\"one[1]\", \"one[2]\"]}, in the drawing's units; "
        + "for a drag, {\"drag\": [[x, y], ...]} or {\"drag\": {\"on\": \"hourHand\", \"to\": 480}} or {\"drag\": {\"from\": [x, y], \"to\": [x, y]}}, "
        + "{\"release\": true}, {\"adjust\": 2}, {\"activate\": true} or {\"map\": true}; with early, {\"lineEnds\": true} ends the instruction."

    /// A mark of the `mark` call: `{"tap": [x, y]}`, `{"tap": "ten[0]"}`, `{"stroke": [[x, y], ...]}`,
    /// `{"stroke": "ten[0]"}` or `{"stroke": ["one[1]", "one[2]"]}`; or, for a drag, `{"drag": [[x, y], ...]}`,
    /// `{"drag": {"on": "hourHand", "to": 480}}`, `{"release": true}`, `{"adjust": 2}`, `{"activate": true}` or `{"map": true}`.
    private static func request(_ mark: WireJSON) throws(MethodError) -> MarkRequest {
        let bad = MethodError(code: Studio.RPCError.invalidParams, Self.markForms)
        func point(_ v: WireJSON) -> CGPoint? {
            guard let p = v.array, p.count == 2, let x = p[0].double, let y = p[1].double, x.isFinite, y.isFinite else { return nil }
            return CGPoint(x: x, y: y)
        }
        guard let o = mark.object, o.members.count == 1 else { throw bad }
        if let drag = o["drag"] {
            if let list = drag.array {
                let points = list.compactMap(point)
                guard points.count == list.count, points.count >= 2 else { throw bad }
                return .drag(GuidedTrial.DragAim(.path(points)))
            }
            guard let d = drag.object else { throw bad }
            let known: Set<String> = ["on", "from", "to", "path", "back", "hold", "lift"]
            guard d.members.allSatisfy({ known.contains($0.key) }) else { throw bad }
            func flag(_ key: String) throws(MethodError) -> Bool {
                guard let v = d[key] else { return false }
                guard let b = v.bool else { throw MethodError(code: Studio.RPCError.invalidParams, "\(key) of a drag is true or false.") }
                return b
            }
            let back = try flag("back"), hold = try flag("hold")
            var lift: Double?
            if let l = d["lift"] {
                guard let f = l.double, f > 0, f < 1 else {
                    throw MethodError(code: Studio.RPCError.invalidParams, "lift of a drag is a fraction above 0 and below 1, where it lets go and takes hold again.")
                }
                lift = f
            }
            if let path = d["path"] {
                guard d.members.allSatisfy({ ["path", "back", "hold", "lift"].contains($0.key) }), let list = path.array else { throw bad }
                let points = list.compactMap(point)
                guard points.count == list.count, points.count >= 2 else { throw bad }
                return .drag(GuidedTrial.DragAim(.path(points), back: back, hold: hold, lift: lift))
            }
            guard let to = d["to"] else { throw bad }
            let start: GuidedTrial.DragAim.Start
            if let from = d["from"] {
                guard d["on"] == nil, let p = point(from) else { throw bad }
                start = .point(p)
            } else {
                if let on = d["on"] {
                    guard let name = on.string, !name.isEmpty else { throw bad }
                    start = .handle(name)
                } else {
                    start = .handle(nil)
                }
            }
            let end: GuidedTrial.DragAim.End
            if let x = to.double, x.isFinite {
                guard d["from"] == nil else { throw MethodError(code: Studio.RPCError.invalidParams, "A drag to a value goes on the handle: give on, not from.") }
                end = .value(x)
            } else if let p = point(to) {
                end = .point(p)
            } else {
                throw bad
            }
            return .drag(GuidedTrial.DragAim(.between(start, end), back: back, hold: hold, lift: lift))
        }
        if let adjust = o["adjust"] {
            guard let n = adjust.int, n != 0, abs(n) <= 1000 else { throw bad }
            return .adjust(n)
        }
        if let activate = o["activate"] {
            guard activate.bool == true else { throw bad }
            return .activate
        }
        if let ends = o["lineEnds"] {
            guard ends.bool == true else { throw bad }
            return .lineEnds
        }
        if let show = o["showMe"] {
            guard show.bool == true else { throw bad }
            return .showMe
        }
        if let release = o["release"] {
            guard release.bool == true else { throw bad }
            return .release
        }
        if let map = o["map"] {
            if map.bool == true { return .map(on: nil, at: nil) }
            if let list = map.array {
                let values = list.compactMap(\.double).filter(\.isFinite)
                guard values.count == list.count, !values.isEmpty, values.count <= 60 else { throw bad }
                return .map(on: nil, at: values)
            }
            if let m = map.object, m.members.allSatisfy({ $0.key == "on" || $0.key == "at" }) {
                var values: [Double]?
                if let at = m["at"] {
                    guard let list = at.array else { throw bad }
                    let v = list.compactMap(\.double).filter(\.isFinite)
                    guard v.count == list.count, !v.isEmpty, v.count <= 60 else { throw bad }
                    values = v
                }
                var on: String?
                if let name = m["on"] {
                    guard let s = name.string, !s.isEmpty else { throw bad }
                    on = s
                }
                return .map(on: on, at: values)
            }
            throw bad
        }
        if let tap = o["tap"] {
            if let name = tap.string, !name.isEmpty { return .mark(.tapOn(name)) }
            guard let p = point(tap) else { throw bad }
            return .mark(.tap(p))
        }
        if let stroke = o["stroke"] {
            if let name = stroke.string, !name.isEmpty { return .mark(.strokeOn([name])) }
            guard let list = stroke.array, !list.isEmpty else { throw bad }
            let names = list.compactMap(\.string).filter { !$0.isEmpty }
            if names.count == list.count { return .mark(.strokeOn(names)) }
            let points = list.compactMap(point)
            guard points.count == list.count, points.count >= 2 else { throw bad }
            return .mark(.stroke(points))
        }
        throw bad
    }

    private static func rounded(_ x: Double, _ places: Double) -> ChalkScriptMCP.JSONValue {
        .number(Canonical.number((x * places).rounded() / places + 0))
    }

    /// The values a step changes, to four decimals; nil when it changes none.
    private static func valuesObject(_ values: [String: Double]) -> WireObject? {
        guard !values.isEmpty else { return nil }
        var object = WireObject()
        for (key, v) in values.sorted(by: { $0.key < $1.key }) { object[key] = rounded(v, 10_000) }
        return object
    }

    /// What the camera shows in a picture (section 6.6 of the helper protocol).
    private static func cameraObject(_ c: DocumentExplainer.CameraReport) -> WireObject {
        var camera = WireObject()
        if let shot = c.shot { camera["shot"] = .string(shot) }
        if let follows = c.follows { camera["follows"] = .string(follows) }
        if let v = c.view {
            camera["view"] = .array([v.minX, v.minY, v.width, v.height].map { rounded(Double($0), 10) })
        }
        if let scale = c.scale { camera["scale"] = rounded(scale, 100) }
        if c.up != 0 { camera["up"] = rounded(c.up, 10) }
        if let slid = c.slid { camera["slid"] = .array([rounded(Double(slid.dx), 10), rounded(Double(slid.dy), 10)]) }
        camera["fills"] = rounded(c.fills, 100)
        // A shot seen in space: where the camera stands and looks, and what it shows.
        if let space = c.space {
            func point(_ v: Vec3) -> ChalkScriptMCP.JSONValue { .array([v.x, v.y, v.z].map { rounded($0, 10) }) }
            camera["tilt"] = rounded(space.tilt, 10)
            if let plane = space.plane { camera["plane"] = .string(plane) }
            camera["eye"] = point(space.eye)
            camera["looksAt"] = point(space.looksAt)
            camera["lens"] = rounded(space.lens, 10)
            // Where the shot says it stands, and the colour it fills the picture with behind its planes.
            if let from = space.from { camera["from"] = .array([rounded(Double(from.x), 10), rounded(Double(from.y), 10)]) }
        }
        if let backdrop = c.backdrop { camera["backdrop"] = .string(backdrop) }
        if let seen = c.seen {
            camera["texts"] = .array(seen.texts.map { .object(["id": .string($0.id), "size": rounded($0.size, 10)]) })
            camera["hidden"] = hiddenObject(seen.hidden)
        }
        return camera
    }

    /// How many entries of what a tilted shot does not see `hidden` names (section 6.6 of the helper protocol).
    static let hiddenNamed = 4
    /// From how many instances of one element that cannot be seen they are named as one entry.
    static let hiddenGroupedFrom = 3

    /// What a shot seen in space does not see, short: the number of instances, how many of them are hidden behind a
    /// plane or the camera and how many are out of shot, and a few entries, a group of
    /// instances of one element named by the element where several of it are not seen. A grid behind the camera
    /// is one entry, not a line for each of its lines.
    static func hiddenObject(_ hidden: [SpaceReport.Hidden]) -> WireJSON {
        func why(_ h: SpaceReport.Hidden) -> String {
            switch h.why {
            case let .behindPlane(plane, by): "behind \(plane.map { "the plane \($0)" } ?? "the ground"), under \(by)"
            case .outsideThePicture: "outside the picture"
            case .behindTheCamera: "behind the camera"
            }
        }
        /// `grid.3` is of the element `grid`, as `grid[3]` is.
        func element(_ id: String) -> String {
            if id.hasSuffix("]"), let open = id.lastIndex(of: "["), id[id.index(after: open)...].dropLast().allSatisfy(\.isNumber) {
                return String(id[..<open])
            }
            if let dot = id.lastIndex(of: "."), id[id.index(after: dot)...].allSatisfy(\.isNumber), id.index(after: dot) < id.endIndex {
                return String(id[..<dot])
            }
            return id
        }
        // Instances of one element not seen for the same reason, in the order the first of each is drawn.
        var groups: [(key: String, element: String, why: String, ids: [String], dimming: Double)] = []
        for h in hidden {
            let name = element(h.id), reason = why(h), key = name + "\n" + reason
            if let k = groups.firstIndex(where: { $0.key == key }) {
                groups[k].ids.append(h.id)
                groups[k].dimming = max(groups[k].dimming, h.dimming)
            } else {
                groups.append((key, name, reason, [h.id], h.dimming))
            }
        }
        // The groups first, the larger first, then the other instances in the order drawn.
        func entry(_ id: String, count: Int?, _ reason: String, _ dimming: Double) -> WireObject {
            var object: WireObject = ["id": .string(id)]
            if let count { object["count"] = .number(String(count)) }
            object["why"] = .string(reason)
            if dimming >= 0.05 { object["dimmed"] = rounded(dimming, 100) }
            return object
        }
        let grouped = groups.filter { $0.ids.count >= hiddenGroupedFrom }.enumerated()
            .sorted { ($0.element.ids.count, $1.offset) > ($1.element.ids.count, $0.offset) }.map(\.element)
        let singles = hidden.filter { h in !grouped.contains { $0.key == element(h.id) + "\n" + why(h) } }
        let named = grouped.map { entry($0.element, count: $0.ids.count, $0.why, $0.dimming) }
            + singles.map { entry($0.id, count: nil, why($0), $0.dimming) }
        let outOfShot = hidden.filter { if case .outsideThePicture = $0.why { true } else { false } }.count
        return .object([
            "count": .number(String(hidden.count)), "behind": .number(String(hidden.count - outOfShot)), "outOfShot": .number(String(outOfShot)),
            "named": .array(named.prefix(hiddenNamed).map { .object($0) }),
        ])
    }

    private static func string(_ params: WireObject, _ key: String, required: Bool = true) throws(MethodError) -> String? {
        guard let v = params[key] else {
            if required { throw MethodError(code: Studio.RPCError.invalidParams, "The parameter \(key) is required.") }
            return nil
        }
        guard let s = v.string else { throw MethodError(code: Studio.RPCError.invalidParams, "The parameter \(key) must be a string.") }
        return s
    }

    private static func string(_ params: WireObject, _ key: String) throws(MethodError) -> String {
        guard let s = try string(params, key, required: true) else {
            throw MethodError(code: Studio.RPCError.invalidParams, "The parameter \(key) is required.")
        }
        return s
    }

    /// Error 4, naming the deepest value the pointer does reach.
    private static func noValue(_ pointer: String, in json: DocJSON, _ name: String) -> MethodError {
        var reached = pointer
        while !reached.isEmpty, json.value(at: reached) == nil {
            reached = reached.lastIndex(of: "/").map { String(reached[..<$0]) } ?? ""
        }
        var hint = ""
        if let o = json.value(at: reached)?.object {
            hint = "; the deepest part that exists is \(reached.isEmpty ? "the document" : reached), which holds \(o.keys.joined(separator: ", "))"
        }
        return MethodError(code: Studio.ErrorCode.noValue, "The pointer \(pointer) names no value in \(name)\(hint).")
    }
}
#endif

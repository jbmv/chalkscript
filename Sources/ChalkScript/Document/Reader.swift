import Foundation

/// What reading a document gives (EXP-19): the document, unless it could not be read as one,
/// and every finding of section 21 that reading makes.
public struct DocumentReading: Sendable {
    public var document: ExplainerDocument?
    public var findings: [DocumentFinding]

    /// Whether the document conforms: it was read and has no error.
    public var conforms: Bool { document != nil && !findings.hasErrors }
}

extension ExplainerDocument {
    /// Reads an explainer document (EXP-19): parses it, checks its structure, names, references,
    /// capabilities, expressions and wording against the format's reference, and reports every
    /// finding with its code and JSON Pointer. It never traps on malformed input.
    ///
    /// - Parameter capabilities: the capabilities the player that will play it implements.
    public static func read(_ data: Data, capabilities: Set<String> = ExplainerDocument.capabilities) -> DocumentReading {
        let json: JSONValue
        do {
            json = try JSONValue.parse(data)
        } catch {
            return DocumentReading(document: nil, findings: [.error(.json, error.path, error.description)])
        }
        guard let root = json.object else {
            return DocumentReading(document: nil, findings: [.error(.json, "", "the document is \(json.typeName), not an object")])
        }
        guard root["format"] == .string(format) else {
            let msg = root["format"] == nil ? "format is missing" : "format is not \"\(format)\""
            return DocumentReading(document: nil, findings: [.error(.format, "/format", msg)])
        }
        guard case let .string(v)? = root["version"] else {
            return DocumentReading(document: nil, findings: [.error(.schema, "/version", root["version"] == nil ? "version is missing" : "version is not a string")])
        }
        let parts = v.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let major = Int(parts[0]), let minor = Int(parts[1]), String(major) == parts[0], String(minor) == parts[1] else {
            return DocumentReading(document: nil, findings: [.error(.schema, "/version", "version \"\(v)\" is not MAJOR.MINOR")])
        }
        guard major == readerVersion.major else {
            return DocumentReading(document: nil, findings: [.error(.version, "/version", "version \(v) is not implemented: this reader reads \(readerVersion.major).x")])
        }
        let checker = DocumentChecker(root, capabilities: capabilities)
        if minor > readerVersion.minor {
            checker.findings.append(.warning(.version, "/version", "version \(v) is newer than this reader's \(readerVersion.major).\(readerVersion.minor)"))
        }
        checker.check()
        var doc = ExplainerDocument(json: json, findings: checker.findings, coverage: checker.coverage, expressions: checker.expressions)
        // The declaration is compared with the layouts only in a document that has no error,
        // since the layouts' `suits` are evaluated.
        if root["areas"] != nil, !checker.findings.hasErrors {
            checker.findings += doc.areaFindings()
            doc = ExplainerDocument(json: json, findings: checker.findings, coverage: checker.coverage, expressions: checker.expressions)
        }
        // A drag's handle, and the targets of a tap or a stroke, are judged in each sample, which needs the document resolved for it.
        if !checker.findings.hasErrors {
            let dragged = doc.dragFindings() + doc.markFindings()
            if !dragged.isEmpty {
                checker.findings += dragged
                doc = ExplainerDocument(json: json, findings: checker.findings, coverage: checker.coverage, expressions: checker.expressions)
            }
        }
        return DocumentReading(document: doc, findings: checker.findings)
    }

    public static func read(contentsOf url: URL, capabilities: Set<String> = ExplainerDocument.capabilities) -> DocumentReading {
        guard let data = try? Data(contentsOf: url) else {
            return DocumentReading(document: nil, findings: [.error(.json, "", "the file \(url.lastPathComponent) cannot be read")])
        }
        return read(data, capabilities: capabilities)
    }
}

/// What the player says when it refuses a document for what it does not draw (section 2.3). The
/// reader finds these from the document alone, and the film's construction says them again for what
/// only a problem's values show, so both use these words.
enum PlayerRefusal {
    static func inkRole(_ role: String) -> String { "this player does not draw the role '\(role)' yet" }
    static func hue(_ kind: String, _ role: String) -> String {
        let article = "aeiou".contains(kind.first ?? "x") ? "an" : "a"
        return "this player draws \(article) \(kind) only in an operation role or a colour of the document's named alone, not '\(role)'"
    }
    static let equation = "this player draws an equation centred and in the text role only"
    static let total = "this player draws a total centred and in the result role only"
    static let runInk = "this player draws a run's own role only in an equation, and only the result role or a colour of the document's"
    static func outlineInk(_ style: String) -> String { "this player draws a \(style) outline only in its own role" }
    /// A step that reads a touch (`act`) in a shot seen in space; `why` says how the shot is.
    static func actInSpace(step: String, shot: String, why: String) -> String {
        "step \(step) has an act, and its shot \(shot) \(why); a touch is read on the flat drawing only (EXP-18), so give the step a shot that is on the ground and not tilted, or remove the act"
    }
    static func followInSpace(shot: String, why: String) -> String {
        "shot \(shot) follows a value and \(why); a shot that follows a value is framed on the flat drawing only (EXP-18), so remove follow, or the tilt and plane"
    }
    static let tintNeedsRun = "this player tints only a run of a text element, not "
    static let tintHue = "this player tints only in an operation role or a colour of the document's named alone"
    static let tintEquation = "this player tints a run only in an equation"
    static let tagHue = "this player draws a tag only in an operation role or a colour of the document's named alone"
}

/// What a slot of the document holds where an expression may stand (section 6.1).
enum SlotType {
    case number, truth, value, selection
}

/// The names an expression at one place may use (section 6.5).
struct SlotScope {
    enum Values: Equatable {
        /// A parameter's bounds: other parameters only.
        case params
        /// `vars`, `kind`, `band` and an element's `repeat` and `when`: parameters and the `let` values
        /// that name no `vars` value.
        case paramsAndLets
        /// A document `let`'s own expression: parameters, other `let` values and `vars` values, which it
        /// then follows (section 5.2).
        case lets
        /// One layout's `let`: the document's values and that layout's own added names.
        case layout(String)
        /// Everywhere else: parameters, `let`, `vars` and elements.
        case all
    }

    var values: Values
    var locals: Set<String> = []
    /// The actions `start()` and `end()` may name; nil where they are not available.
    var actions: Set<String>?
    /// The layout whose `let` replaces the document's, for names a layout adds.
    var layoutNames: Set<String> = []
    /// Names that follow a value a `set` changes, which a key fixed for a problem must not use.
    var unchanging: Set<String> = []
}

/// Where an entry is said or shown, and what is in scope there.
struct EntryUse {
    var name: String
    var path: String
    var locals: Set<String>
    var part: WordingCoverage.Part
    /// The text element showing it, whose runs may fill its placeholders.
    var element: String?
}

/// Reads one document's tree and records its findings.
final class DocumentChecker {
    let root: JSONObject
    let capabilities: Set<String>
    var findings: [DocumentFinding] = []
    var expressions: [String: DocumentExpression] = [:]
    var coverage: [WordingCoverage] = []
    var entryUses: [EntryUse] = []
    /// Capabilities used, with where.
    var used: [(capability: String, path: String)] = []

    // The names of the document, gathered before anything is checked against them.
    var params: [String: JSONObject] = [:]
    var lets: [String: JSONValue] = [:]
    var vars: Set<String> = []
    /// The `vars` values a `set` with `value` changes (section 9.7).
    var changing: Set<String> = []
    /// The document `let` names that name a `vars` value, directly or through another `let`, and the
    /// subset that name a value a `set` changes.
    var varLets: Set<String> = []
    var changingLets: Set<String> = []
    /// The values of elements' `let` that follow a changing value, written `element.name` (section 6.3).
    var changingElementLets: Set<String> = []
    /// What a key fixed while a value changes must not name: the changing values and the `let`s that follow them,
    /// and the values of other elements' `let` that follow one.
    var steadyNames: Set<String> { changing.union(changingLets).union(changingElementLets) }
    var elements: [String: JSONObject] = [:]
    /// The elements that follow each `vars` value a drag changes, found once.
    var dragFollowers: [String: Set<String>] = [:]
    var layoutAdded: [String: Set<String>] = [:]
    var parts: Set<String> = []
    var shots: Set<String> = []
    var planes: Set<String> = []
    var steps: [String: JSONObject] = [:]
    var roles: Set<String> = []
    var easings: Set<String> = []
    var wordingNames: Set<String> = []
    /// The profile the document is made for, when the reader has it.
    var profile: ExplainerStyle?
    /// The appearances the document is made for (EXP-20); both when it declares none or declares
    /// them wrongly, which is an error.
    var madeFor: Set<Appearance> = Appearance.both
    /// The document's own colours that could be read, by name.
    var ownColours: [String: DocumentColour] = [:]
    /// The operations whose colour the document changes (EXP-6) that could be read, by role.
    var overridden: [String: DocumentColour] = [:]

    static let neutralRoles: Set<String> = ["paper", "sheet", "text", "muted", "line", "pencil", "onResult"]
    static let coreOperationRoles: Set<String> = ["result"]
    static let arithmeticRoles: Set<String> = ["subtract", "trade", "add", "multiply", "divide"]
    /// Every role the style gives, which a colour of the document's own may not be named.
    static let styleRoles: Set<String> = neutralRoles.union(coreOperationRoles).union(arithmeticRoles)
    static let pieceKinds: Set<String> = ["ten", "one", "stick", "circle"]
    static let coreKinds: Set<String> = ["text", "line", "arrow", "outline", "shape", "group"]
    static let strokedKinds: Set<String> = ["line", "arrow", "outline", "shape"]
    static let verbs: Set<String> = ["appear", "fade", "draw", "cross", "tint", "move", "gather", "look", "set", "tag", "pulse", "turn", "say", "each", "frame"]
    /// The kinds of element that have a `pivot`, which they grow and pulse about, and a `turn`, which
    /// needs the capability `drawing.turn`.
    static let turnableKinds: Set<String> = ["line", "arrow", "shape", "group"]
    /// The kinds a group may turn: those that have geometry that turns.
    static let turningMembers: Set<String> = ["line", "arrow", "shape"]
    static let instantVerbs: Set<String> = ["look", "set", "say"]

    init(_ root: JSONObject, capabilities: Set<String>) {
        self.root = root
        self.capabilities = capabilities
    }

    func error(_ code: DocumentFinding.Code, _ path: String, at: Int? = nil, _ message: String) {
        findings.append(.error(code, path, at: at, message))
    }

    func warning(_ code: DocumentFinding.Code, _ path: String, at: Int? = nil, _ message: String) {
        findings.append(.warning(code, path, at: at, message))
    }

    // MARK: structure helpers

    /// `value` as an object, reporting a wrong type, every unknown key as a warning and every
    /// missing required key as an error.
    @discardableResult
    func object(_ value: JSONValue?, _ path: String, known: [String], required: [String] = []) -> JSONObject? {
        guard let value else { return nil }
        guard case let .object(o) = value else {
            error(.schema, path, "\(last(path)) is \(value.typeName), not an object")
            return nil
        }
        for k in o.keys where !known.contains(k) {
            warning(.unknown, DocumentPath.join(path, k), "'\(k)' is not a key of \(last(path)); it is ignored")
        }
        for k in required where o[k] == nil {
            error(.schema, path, "\(last(path)) has no '\(k)', which it requires")
        }
        return o
    }

    func last(_ path: String) -> String {
        let token = path.split(separator: "/").last.map(String.init) ?? "the document"
        return token.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
    }

    /// `value` as an object whose keys are names, each checked against `isKey`.
    func map(_ value: JSONValue?, _ path: String, keys: (String) -> Bool = { DocumentNames.isName($0) }, what: String = "name")
        -> [(String, JSONValue, String)]
    {
        guard let value else { return [] }
        guard case let .object(o) = value else {
            error(.schema, path, "\(last(path)) is \(value.typeName), not an object")
            return []
        }
        var out: [(String, JSONValue, String)] = []
        for (k, v) in o.entries {
            let p = DocumentPath.join(path, k)
            if !keys(k) { error(.schema, p, "'\(k)' is not a valid \(what)") }
            out.append((k, v, p))
        }
        return out
    }

    func bool(_ o: JSONObject, _ key: String, _ path: String) {
        guard let v = o[key] else { return }
        if case .bool = v { return }
        error(.schema, DocumentPath.join(path, key), "\(key) is \(v.typeName), not true or false")
    }

    func string(_ o: JSONObject, _ key: String, _ path: String) -> String? {
        guard let v = o[key] else { return nil }
        guard case let .string(s) = v else {
            error(.schema, DocumentPath.join(path, key), "\(key) is \(v.typeName), not a string")
            return nil
        }
        return s
    }

    func oneOf(_ o: JSONObject, _ key: String, _ path: String, _ allowed: [String]) -> String? {
        guard let s = string(o, key, path) else { return nil }
        if !allowed.contains(s) {
            error(.schema, DocumentPath.join(path, key), "\(key) '\(s)' is not one of \(allowed.joined(separator: ", "))")
            return nil
        }
        return s
    }

    func plainNumber(_ o: JSONObject, _ key: String, _ path: String, min: Double? = nil) {
        guard let v = o[key] else { return }
        guard case let .number(n) = v else {
            error(.schema, DocumentPath.join(path, key), "\(key) is \(v.typeName), not a number")
            return
        }
        if let min, n < min { error(.schema, DocumentPath.join(path, key), "\(key) is \(Canonical.number(n)), less than \(Canonical.number(min))") }
    }

    /// A reference by name, checked later against `names`.
    func nameRef(_ o: JSONObject, _ key: String, _ path: String, in names: Set<String>, what: String) {
        guard let s = string(o, key, path) else { return }
        if !names.contains(s) { error(.ref, DocumentPath.join(path, key), "there is no \(what) '\(s)'") }
    }

    /// A wording entry named at `path`, said or shown in `part`.
    func entry(_ o: JSONObject, _ key: String, _ path: String, part: WordingCoverage.Part, locals: Set<String> = [], element: String? = nil) {
        guard let s = string(o, key, path) else { return }
        let p = DocumentPath.join(path, key)
        guard DocumentNames.isEntryName(s) else {
            error(.schema, p, "'\(s)' is not a valid entry name")
            return
        }
        entryUses.append(EntryUse(name: s, path: p, locals: locals, part: part, element: element))
    }

    /// A role named at `key`; the name when it is a role the document can use, else nil, with the
    /// finding that says why.
    @discardableResult
    func role(_ o: JSONObject, _ key: String, _ path: String) -> String? {
        guard let s = string(o, key, path) else { return nil }
        let p = DocumentPath.join(path, key)
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let base = parts[0]
        guard DocumentNames.isName(base), parts.count == 1 || (parts.count == 2 && ["fill", "ink", "soft"].contains(parts[1])) else {
            error(.schema, p, "'\(s)' is not a role")
            return nil
        }
        if parts.count == 2 && Self.neutralRoles.contains(base) {
            error(.schema, p, "'\(base)' is a neutral role, which has no \(parts[1])")
            return nil
        }
        if Self.arithmeticRoles.contains(base) { used.append(("components.arithmetic", p)) }
        if !roles.contains(base) && !Self.arithmeticRoles.contains(base) {
            error(.ref, p, "there is no role '\(base)'")
            return nil
        }
        return s
    }

    /// The roles the player draws, as the stage's inks, for the colours the document has read.
    var playerRoles: DocumentRoles { DocumentRoles(colours: ownColours) }

    /// Whether the player draws a colour as a role, for a role the document can use. A colour of
    /// the document's that could not be read is not judged here: it has a finding of its own.
    private func judged(_ role: String) -> Bool {
        let base = role.split(separator: ".").first.map(String.init) ?? role
        return Self.styleRoles.contains(base) || ownColours[base] != nil
    }

    /// Refuses, as the player would (section 2.3), a role it draws no ink for (EXP-19).
    func refuseInk(_ role: String?, fill: Bool = false, _ path: String) {
        guard let role, judged(role), playerRoles.ink(role, fill: fill) == nil else { return }
        error(.capability, path, PlayerRefusal.inkRole(role))
    }

    /// Refuses, as the player would, a role it draws as an operation role or a colour named alone only.
    func refuseHue(_ role: String?, _ path: String, _ message: (String) -> String) {
        guard let role, judged(role), playerRoles.hue(role) == nil else { return }
        error(.capability, path, message(role))
    }

    func ease(_ o: JSONObject, _ key: String, _ path: String) {
        guard let s = string(o, key, path) else { return }
        if s != "linear" && !easings.contains(s) { error(.ref, DocumentPath.join(path, key), "there is no curve '\(s)' in the style") }
    }

    // MARK: expressions

    /// The expression slot at `path`: a JSON literal of the right type, or a string parsed as an
    /// expression and checked against `scope`.
    func slot(_ value: JSONValue?, _ path: String, _ type: SlotType, _ scope: SlotScope) {
        guard let value else { return }
        let literal: DocumentValue?
        switch (value, type) {
        case let (.number(n), .number), let (.number(n), .value): literal = .number(n)
        case let (.bool(b), .truth), let (.bool(b), .value): literal = .truth(b)
        case let (.string(s), _):
            if s.isEmpty {
                error(.schema, path, "\(last(path)) is an empty string, not an expression")
                return
            }
            literal = nil
        default:
            let want = ["a number or an expression", "true, false or an expression", "a number, a truth value or an expression", "a selection"]
            let k = [SlotType.number, .truth, .value, .selection].firstIndex(of: type)!
            error(.schema, path, "\(last(path)) is \(value.typeName), not \(want[k])")
            return
        }
        if let literal {
            expressions[path] = DocumentExpression(literal: literal)
            return
        }
        guard case let .string(source) = value else { return }
        do {
            let e = try DocumentExpression(source)
            expressions[path] = e
            checkNames(e.root, path, scope)
        } catch {
            self.error(.expr, path, at: error.at, error.message)
        }
    }

    /// A stroke's `width` (section 9.3): a number above 0, or an expression. An expression that
    /// gives another number is an error when the document is evaluated.
    func width(_ value: JSONValue?, _ path: String, _ scope: SlotScope) {
        guard let value else { return }
        slot(value, path, .number, scope)
        if case let .number(n) = value, !(n > 0 && n.isFinite) {
            error(.schema, path, "width is \(Canonical.number(n)), not a number above 0")
        }
    }

    func point(_ value: JSONValue?, _ path: String, _ scope: SlotScope) {
        guard let value else { return }
        guard case let .array(a) = value, a.count == 2 else {
            error(.schema, path, "\(last(path)) is not a point [x, y]")
            return
        }
        for (k, v) in a.enumerated() { slot(v, path + "/\(k)", .number, scope) }
    }

    /// An arc entry of a shape's `points` (section 9.3): `arc` is `[cx, cy, r]` or `[cx, cy, rx, ry]`,
    /// with `from` and `to`, and nothing else.
    func arc(_ value: JSONValue, _ path: String, _ scope: SlotScope) {
        guard case let .object(o) = value else { return }
        for k in o.keys where !["arc", "from", "to"].contains(k) {
            error(.schema, DocumentPath.join(path, k), "'\(k)' is not a key of an arc, which has arc, from and to")
        }
        for k in ["arc", "from", "to"] where o[k] == nil { error(.schema, path, "an arc has no '\(k)', which it requires") }
        if let shape = o["arc"] {
            if case let .array(a) = shape, a.count == 3 || a.count == 4 {
                for (k, v) in a.enumerated() { slot(v, path + "/arc/\(k)", .number, scope) }
            } else {
                error(.schema, path + "/arc", "arc is not [cx, cy, r] or [cx, cy, rx, ry]")
            }
        }
        slot(o["from"], path + "/from", .number, scope)
        slot(o["to"], path + "/to", .number, scope)
    }

    func rect(_ value: JSONValue?, _ path: String, _ scope: SlotScope) {
        guard let value else { return }
        guard case let .array(a) = value, a.count == 4 else {
            error(.schema, path, "\(last(path)) is not a rectangle [x, y, width, height]")
            return
        }
        for (k, v) in a.enumerated() { slot(v, path + "/\(k)", .number, scope) }
    }

    /// The document's values an expression at `scope` may name, and why another is refused.
    func refusal(_ name: String, _ scope: SlotScope) -> String? {
        if scope.unchanging.contains(name) {
            return changing.contains(name)
                ? "'\(name)' is a vars value that a set changes, which this key must not depend on"
                : "'\(name)' is computed from a vars value that a set changes, which this key must not depend on"
        }
        if scope.locals.contains(name) { return nil }
        if varLets.contains(name) {
            switch scope.values {
            case .paramsAndLets, .layout: return "'\(name)' is computed from a vars value, which this value must not depend on"
            case .params, .lets, .all: break
            }
        }
        let isParam = params[name] != nil
        let isLet = lets[name] != nil
        let isVar = vars.contains(name)
        let isElement = elements[name] != nil
        let isLayoutAdded = layoutAdded.values.contains { $0.contains(name) } && !isLet
        switch scope.values {
        case .params:
            if isParam { return nil }
            if isLet || isVar || isElement { return "a parameter's bounds may name only other parameters, not '\(name)'" }
        case .lets:
            if isParam || isLet || isVar { return nil }
            if isElement { return "'\(name)' is an element, which a let must not name" }
            if isLayoutAdded { return "'\(name)' exists only in a layout's let, and only that layout's let may name it" }
        case .paramsAndLets:
            if isParam || isLet { return nil }
            if isVar { return "'\(name)' is a vars value, which this value must not depend on" }
            if isElement { return "'\(name)' is an element, which this value must not name" }
            if isLayoutAdded { return "'\(name)' exists only in a layout's let, and only that layout's let may name it" }
        case let .layout(l):
            if isParam || isLet || layoutAdded[l]?.contains(name) == true { return nil }
            if isVar { return "'\(name)' is a vars value, which a let must not name" }
            if isElement { return "'\(name)' is an element, which a let must not name" }
            if isLayoutAdded { return "'\(name)' exists only in another layout's let" }
        case .all:
            if isParam || isLet || isVar || isElement { return nil }
            if isLayoutAdded { return "'\(name)' exists only in a layout's let, and only that layout's let may name it" }
        }
        if DocumentNames.reserved.contains(name) { return "'\(name)' is not in scope here" }
        return "unknown name '\(name)'" + suggestion(name, scope)
    }

    func suggestion(_ name: String, _ scope: SlotScope) -> String {
        let pool = Array(params.keys) + Array(lets.keys) + Array(vars) + Array(elements.keys) + Array(scope.locals)
        if let near = pool.sorted().first(where: { $0.lowercased() == name.lowercased() || editDistance($0, name) == 1 }) {
            return " (did you mean '\(near)'?)"
        }
        return ""
    }

    func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if abs(x.count - y.count) > 1 { return 2 }
        // Optimal string alignment: an edit, or two neighbouring letters swapped, counts 1.
        var d = Array(repeating: Array(repeating: 0, count: y.count + 1), count: x.count + 1)
        for i in 0...x.count { d[i][0] = i }
        for j in 0...y.count { d[0][j] = j }
        for i in stride(from: 1, through: x.count, by: 1) {
            for j in stride(from: 1, through: y.count, by: 1) {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[x.count][y.count]
    }

    func checkNames(_ n: ExpressionNode, _ path: String, _ scope: SlotScope) {
        switch n.kind {
        case let .name(name):
            if let why = refusal(name, scope) { error(.expr, path, at: n.at, why) }
        case let .call(f, args):
            guard let arity = ExpressionFunction.arity[f] else {
                error(.expr, path, at: n.at, "unknown function '\(f)'")
                for a in args { checkNames(a, path, scope) }
                return
            }
            if !arity.contains(args.count) {
                error(.expr, path, at: n.at, ExpressionFunction.wrongCount(f, arity, args.count))
            }
            if let cap = ExpressionFunction.capability[f] { used.append((cap, path)) }
            if f == "start" || f == "end" {
                guard let actions = scope.actions else {
                    error(.expr, path, at: n.at, "\(f)() is available only in an action's at, outside an each's then")
                    return
                }
                guard args.count == 1, case let .name(a) = args[0].kind else {
                    if let a = args.first { error(.expr, path, at: a.at, "\(f)() takes an action's name, not an expression") }
                    return
                }
                if !actions.contains(a) { error(.ref, path, at: args[0].at, "there is no action '\(a)' in this step") }
                return
            }
            for a in args { checkNames(a, path, scope) }
        case let .member(base, m):
            checkNames(base, path, scope)
            if let (e, _) = n.memberOfName, !scope.locals.contains(e), let el = elements[e], case let .string(kind)? = el["kind"],
                el["let"]?.object?[m] != nil
            {
                // The value `m` of one instance's `let` (section 6.3).
                if kind == "text" && runs(of: e).contains(m) {
                    error(.expr, path, at: n.at, "'\(m)' is both a run of \(e) and a name of its let, so '\(e).\(m)' could mean either")
                }
                if scope.unchanging.contains(e + "." + m) {
                    error(.expr, path, at: n.at, "'\(e).\(m)' is computed from a vars value that a set changes, which this key must not depend on")
                }
            } else if case let .name(e) = base.kind, !scope.locals.contains(e), let el = elements[e], case let .string(kind)? = el["kind"] {
                if m == "cross" {
                    if !Self.pieceKinds.contains(kind) { error(.ref, path, at: n.at, "\(e) is not a piece, so it has no cross-out") }
                } else if kind != "text" {
                    error(.ref, path, at: n.at, "\(e) is not a text element, so it has no run '\(m)'")
                } else if !runs(of: e).contains(m) {
                    error(.ref, path, at: n.at, "\(e) has no run '\(m)': its entry has no placeholder {\(m)}")
                }
            }
        default:
            for c in n.children { checkNames(c, path, scope) }
        }
    }

    /// The names `n` refers to as values, for finding cycles.
    func dependencies(_ path: String) -> Set<String> {
        guard let e = expressions[path] else { return [] }
        var out = Set<String>()
        func visit(_ n: ExpressionNode) {
            switch n.kind {
            case let .name(x): out.insert(x)
            case let .call(f, args): if f != "start" && f != "end" { args.forEach(visit) }
            case let .member(base, m):
                // `s.m` of another element's `let` depends on that value, written `s.m`.
                if let (s, _) = n.memberOfName, elements[s]?["let"]?.object?[m] != nil { out.insert(s + "." + m) }
                visit(base)
            default: n.children.forEach(visit)
            }
        }
        visit(e.root)
        return out
    }

    /// The actions an action's `at` names through `start()` and `end()`.
    func timeDependencies(_ path: String) -> Set<String> {
        guard let e = expressions[path] else { return [] }
        var out = Set<String>()
        e.root.walk { n in
            if case let .call(f, args) = n.kind, f == "start" || f == "end", args.count == 1, case let .name(a) = args[0].kind {
                out.insert(a)
            }
        }
        return out
    }

    /// The values of elements' `let` that name one another through `s.m` (section 6.3), which one
    /// element's `let` alone cannot form: a cycle among the names of one element is reported with it.
    func checkElementLetCycles() {
        var graph: [String: Set<String>] = [:]
        for (name, el) in elements {
            let own = Set(el["let"]?.object?.keys ?? [])
            for key in own {
                let used = dependencies(DocumentPath.join("/elements", name, "let", key))
                graph[name + "." + key] = Set(used.compactMap { $0.contains(".") ? $0 : own.contains($0) ? name + "." + $0 : nil })
            }
        }
        reportCycle(graph, what: "the values of the elements' let", accept: { cycle in Set(cycle.map { $0.split(separator: ".")[0] }).count > 1 }) {
            let parts = $0.split(separator: ".", maxSplits: 1)
            return DocumentPath.join("/elements", String(parts[0]), "let", String(parts[1]))
        }
    }

    /// Reports the first cycle in `graph` (name to the names it depends on), at `path(name)`. A
    /// cycle that `accept` refuses is left to be reported where it is found.
    func reportCycle(_ graph: [String: Set<String>], what: String, accept: (([String]) -> Bool)? = nil, path: (String) -> String) {
        var state: [String: Int] = [:]
        var stack: [String] = []
        var reported = false
        func visit(_ v: String) {
            if reported { return }
            state[v] = 1
            stack.append(v)
            for w in (graph[v] ?? []).sorted() where graph[w] != nil {
                if state[w] == 1 {
                    let cycle = Array(stack[stack.firstIndex(of: w)!...]) + [w]
                    guard accept?(cycle) ?? true else { continue }
                    error(.expr, path(w), "\(what) form a cycle: \(cycle.joined(separator: " → "))")
                    reported = true
                    return
                }
                if state[w] == nil { visit(w) }
                if reported { return }
            }
            stack.removeLast()
            state[v] = 2
        }
        for v in graph.keys.sorted() where state[v] == nil { visit(v) }
    }

    /// The runs of text element `e`: the placeholders of its entry in every locale and section.
    func runs(of e: String) -> Set<String> {
        guard let entry = elements[e]?["text"]?.string else { return [] }
        var out = Set<String>()
        for (_, loc) in root["wording"]?.object?.entries ?? [] {
            for (_, section) in loc.object?.entries ?? [] {
                guard let v = section[entry] else { continue }
                for t in texts(of: v) { out.formUnion(PlaceholderText(t.text).placeholders.map(\.run)) }
            }
        }
        return out
    }

    /// Every text of an entry, with the key it is under: `text`, `spoken`, each form and each case.
    func texts(of entry: JSONValue) -> [(key: String, text: String)] {
        switch entry {
        case let .string(s): return [("", s)]
        case let .object(o):
            var out: [(String, String)] = []
            for k in ["text", "spoken"] { if let s = o[k]?.string { out.append((k, s)) } }
            for (k, v) in o["forms"]?.object?.entries ?? [] { if let s = v.string { out.append(("forms/" + k, s)) } }
            for (k, v) in o["cases"]?.object?.entries ?? [] { if let s = v.string { out.append(("cases/" + DocumentPath.escape(k), s)) } }
            return out
        default: return []
        }
    }

    // MARK: the document

    func check() {
        object(.object(root), "", known: [
            "format", "version", "requires", "id", "title", "about", "sourceLocale", "params", "let", "vars", "samples", "kind",
            "appearances", "areas", "layouts", "elements", "parts", "shots", "opening", "intro", "sequence", "steps", "try", "whatIf", "style", "plays",
            "wording", "extensions", "profile", "colours", "planes",
        ], required: ["format", "version", "id", "title", "sourceLocale", "params", "samples", "elements", "sequence", "steps", "wording"])
        gatherNames()
        checkHeader()
        checkProfile()
        checkAppearances()
        checkColours()
        checkParams()
        checkValues()
        checkLayouts()
        checkAreas()
        checkPlanes()
        checkElements()
        checkElementLetCycles()
        checkPartsAndShots()
        checkSteps()
        checkInteraction()
        checkStyle()
        checkWording()
        checkCapabilities()
        checkSamples()
        checkColourSeen()
    }

    /// The document `let` names that name a `vars` value, and those that name a value a `set` changes,
    /// directly or through other `let` names (section 5.2).
    func followingLets() -> (anyVar: Set<String>, changing: Set<String>) {
        var names: [String: Set<String>] = [:]
        for (k, v) in lets {
            guard let source = v.string, let e = try? DocumentExpression(source) else { continue }
            var found = Set<String>()
            e.root.walk { if case let .name(n) = $0.kind { found.insert(n) } }
            names[k] = found
        }
        func closure(over seeds: Set<String>) -> Set<String> {
            var out = Set<String>()
            var grew = !seeds.isEmpty
            while grew {
                grew = false
                for (k, used) in names where !out.contains(k) && !used.isDisjoint(with: seeds.union(out)) {
                    out.insert(k)
                    grew = true
                }
            }
            return out
        }
        return (closure(over: vars), closure(over: changing))
    }

    func gatherNames() {
        for (k, v, _) in map(root["params"], "/params") { if let o = v.object { params[k] = o } else { params[k] = JSONObject() } }
        for (k, v, _) in map(root["let"], "/let") { lets[k] = v }
        for (k, _, _) in map(root["vars"], "/vars") { vars.insert(k) }
        changing = FollowAnalysis.changing(in: root)
        (varLets, changingLets) = followingLets()
        for (k, v, p) in map(root["elements"], "/elements") {
            if let o = v.object { elements[k] = o } else { error(.schema, p, "element \(k) is \(v.typeName), not an object") }
        }
        changingElementLets = FollowAnalysis.followingElementLets(
            root: root, expression: { [json = JSONValue.object(root)] path in json.value(at: path)?.string.flatMap { try? DocumentExpression($0) } },
            steady: changing.union(changingLets))
        if let layouts = root["layouts"]?.object {
            for (name, l) in layouts.entries {
                let added = Set((l["let"]?.object?.keys ?? []).filter { lets[$0] == nil })
                layoutAdded[name] = added
            }
        }
        parts = Set(root["parts"]?.object?.keys ?? [])
        shots = Set(root["shots"]?.object?.keys ?? [])
        planes = Set(root["planes"]?.object?.keys ?? [])
        for (k, v) in root["steps"]?.object?.entries ?? [] { steps[k] = v.object ?? JSONObject() }
        roles = Self.neutralRoles.union(Self.coreOperationRoles)
        if capabilities.contains("components.arithmetic") || (root["requires"]?.array ?? []).contains(.string("components.arithmetic")) {
            roles.formUnion(Self.arithmeticRoles)
        }
        for (k, _) in root["colours"]?.object?.entries ?? [] where DocumentNames.isName(k) && !Self.styleRoles.contains(k) { roles.insert(k) }
        easings = Set(ExplainerStyle.standard.easings.keys).union(root["style"]?["easings"]?.object?.keys ?? [])
        for (_, loc) in root["wording"]?.object?.entries ?? [] {
            for k in loc.object?.keys ?? [] where k != "shared" { wordingNames.insert(k) }
        }

        // The first namespace: parameters, let, vars and elements are distinct, and none is reserved.
        var seen: [String: String] = [:]
        let groups: [(String, [String])] = [
            ("params", root["params"]?.object?.keys ?? []), ("let", root["let"]?.object?.keys ?? []),
            ("vars", root["vars"]?.object?.keys ?? []), ("elements", root["elements"]?.object?.keys ?? []),
        ]
        for (group, names) in groups {
            for n in names {
                let p = DocumentPath.join("/" + group, n)
                if DocumentNames.reserved.contains(n) { error(.schema, p, "'\(n)' is reserved and cannot name a value or an element") }
                if let other = seen[n] { error(.schema, p, "'\(n)' is already a name in \(other); parameters, let, vars and elements share one namespace") }
                seen[n] = group
            }
        }
        for (layout, added) in layoutAdded {
            for n in added.sorted() {
                let p = DocumentPath.join("/layouts", layout, "let", n)
                if DocumentNames.reserved.contains(n) { error(.schema, p, "'\(n)' is reserved and cannot name a value") }
                if let other = seen[n] { error(.schema, p, "'\(n)' is already a name in \(other)") }
            }
        }
    }

    func checkHeader() {
        if let reqs = root["requires"] {
            if case let .array(a) = reqs {
                var seen = Set<String>()
                for (k, v) in a.enumerated() {
                    let p = "/requires/\(k)"
                    guard case let .string(s) = v else {
                        error(.schema, p, "a capability is \(v.typeName), not a string")
                        continue
                    }
                    if !DocumentNames.isCapability(s) { error(.schema, p, "'\(s)' is not a capability name") }
                    if !seen.insert(s).inserted { error(.schema, p, "'\(s)' is listed twice") }
                    if !capabilities.contains(s) { error(.capability, p, "the capability '\(s)' is not implemented") }
                }
            } else {
                error(.schema, "/requires", "requires is \(reqs.typeName), not an array")
            }
        }
        if let id = string(root, "id", ""), !DocumentNames.isID(id) { error(.schema, "/id", "id '\(id)' does not match ^[a-z][a-z0-9-]{0,63}$") }
        if let t = string(root, "title", ""), t.isEmpty { error(.schema, "/title", "title is empty") }
        if let a = root["about"], a.object == nil { error(.schema, "/about", "about is \(a.typeName), not an object") }
        if let l = string(root, "sourceLocale", "") {
            if !DocumentNames.isLocale(l) { error(.schema, "/sourceLocale", "'\(l)' is not a BCP 47 language tag") }
            if root["wording"]?[l] == nil, root["wording"]?.object != nil { error(.ref, "/sourceLocale", "wording has no locale '\(l)'") }
        }
        _ = map(root["extensions"], "/extensions", keys: DocumentNames.isExtensionKey, what: "extension key (vendor.feature)")
    }

    func checkParams() {
        var graph: [String: Set<String>] = [:]
        for (name, v, p) in map(root["params"], "/params") {
            guard let o = v.object else {
                error(.schema, p, "parameter \(name) is \(v.typeName), not an object")
                continue
            }
            let type = o["type"]?.string
            switch type {
            case "int", "number":
                object(v, p, known: ["type", "min", "max"], required: ["min", "max"])
                slot(o["min"], p + "/min", .number, SlotScope(values: .params))
                slot(o["max"], p + "/max", .number, SlotScope(values: .params))
                graph[name] = dependencies(p + "/min").union(dependencies(p + "/max"))
            case "bool":
                object(v, p, known: ["type"])
            case "choice":
                object(v, p, known: ["type", "values"], required: ["values"])
                if let vals = o["values"] {
                    if case let .array(a) = vals, !a.isEmpty {
                        for (k, x) in a.enumerated() {
                            switch x {
                            case .string, .number: if a[..<k].contains(x) { error(.schema, p + "/values/\(k)", "a choice's values are distinct") }
                            default: error(.schema, p + "/values/\(k)", "a choice's value is \(x.typeName), not a string or a number")
                            }
                        }
                    } else {
                        error(.schema, p + "/values", "values is not a non-empty array")
                    }
                }
            case nil:
                object(v, p, known: ["type", "min", "max", "values"], required: ["type"])
            default:
                error(.schema, p + "/type", "type '\(type!)' is not int, number, bool or choice")
            }
        }
        reportCycle(graph, what: "the parameters' bounds") { "/params/\($0)" }
    }

    func checkValues() {
        var graph: [String: Set<String>] = [:]
        for (name, v, p) in map(root["let"], "/let") {
            slot(v, p, .value, SlotScope(values: .lets))
            graph[name] = dependencies(p)
            if !dependencies(p).isDisjoint(with: vars) { used.append(("drawing.follow", p)) }
        }
        reportCycle(graph, what: "the let values") { "/let/\($0)" }
        for (_, v, p) in map(root["vars"], "/vars") { slot(v, p, .value, SlotScope(values: .paramsAndLets)) }
        if let kind = object(root["kind"], "/kind", known: ["search", "same", "differ", "near"]) {
            for (name, v, p) in map(kind["search"], "/kind/search") {
                if params[name] == nil { error(.ref, p, "there is no parameter '\(name)'") }
                guard case let .array(a) = v, a.count == 2 else {
                    error(.schema, p, "a search range is not [min, max]")
                    continue
                }
                slot(a[0], p + "/0", .number, SlotScope(values: .params))
                slot(a[1], p + "/1", .number, SlotScope(values: .params))
            }
            for key in ["same", "differ"] {
                guard let list = kind[key] else { continue }
                guard case let .array(a) = list else {
                    error(.schema, "/kind/" + key, "\(key) is not an array")
                    continue
                }
                for (k, x) in a.enumerated() { slot(x, "/kind/\(key)/\(k)", key == "same" ? .truth : .value, SlotScope(values: .paramsAndLets)) }
            }
            for (name, v, p) in map(kind["near"], "/kind/near") {
                if params[name] == nil && lets[name] == nil { error(.ref, p, "there is no parameter or let '\(name)'") }
                if case let .number(n) = v, n >= 0 { continue }
                error(.schema, p, "a near distance is not a number of at least 0")
            }
            let types = params.values.compactMap { $0["type"]?.string }
            if types.contains("number") { error(.schema, "/kind", "kind may be used only when every parameter is int, bool or choice") }
        }
    }

    func checkLayouts() {
        for (name, v, p) in map(root["layouts"], "/layouts") {
            let required = name == "stage" ? [] : ["suits", "size"]
            guard let o = object(v, p, known: ["size", "suits", "camera", "band", "let"], required: required) else { continue }
            if name == "stage", o["suits"] != nil { warning(.unknown, p + "/suits", "the stage is the default layout and has no suits") }
            let area = SlotScope(values: .all, locals: ["areaW", "areaH"], unchanging: steadyNames)
            slot(o["suits"], p + "/suits", .truth, area)
            point(o["size"], p + "/size", area)
            bool(o, "camera", p)
            slot(o["band"], p + "/band", .number, SlotScope(values: .paramsAndLets))
            var graph: [String: Set<String>] = [:]
            for (k, _) in lets { graph[k] = dependencies("/let/" + k) }
            for (k, x, lp) in map(o["let"], p + "/let") {
                slot(x, lp, .value, SlotScope(values: .layout(name)))
                graph[k] = dependencies(lp)
            }
            reportCycle(graph, what: "layout \(name)'s let values") { k in
                o["let"]?[k] != nil ? DocumentPath.join(p, "let", k) : "/let/" + k
            }
        }
    }

    /// The declaration of the areas the document is made for (section 8.2): its structure and
    /// the layouts it names. What it says about the layouts' `suits` is checked once the
    /// document has been read (`ExplainerDocument.areaFindings`).
    func checkAreas() {
        guard let value = root["areas"] else { return }
        guard case let .array(entries) = value, !entries.isEmpty else {
            error(.schema, "/areas", "areas is not a non-empty array of entries")
            return
        }
        let layouts = Set(root["layouts"]?.object?.keys ?? []).union(["stage"])
        for (k, e) in entries.enumerated() {
            let p = "/areas/\(k)"
            guard let o = object(e, p, known: ["layout", "ratio"], required: ["layout", "ratio"]) else { continue }
            nameRef(o, "layout", p, in: layouts, what: "layout")
            guard let ratio = o["ratio"] else { continue }
            let rp = p + "/ratio"
            guard case let .array(bounds) = ratio, bounds.count == 2 else {
                error(.schema, rp, "ratio is not [min, max], two numbers")
                continue
            }
            var numbers: [Double] = []
            for (i, b) in bounds.enumerated() {
                guard case let .number(n) = b else {
                    error(.schema, "\(rp)/\(i)", "the \(i == 0 ? "least" : "greatest") ratio is \(b.typeName), not a number")
                    continue
                }
                if n <= 0 { error(.schema, "\(rp)/\(i)", "the \(i == 0 ? "least" : "greatest") ratio is \(Canonical.number(n)), not more than 0") }
                numbers.append(n)
            }
            if numbers.count == 2, numbers[0] > 0, numbers[0] > numbers[1] {
                error(.schema, rp, "the least ratio \(Canonical.number(numbers[0])) is more than the greatest \(Canonical.number(numbers[1]))")
            }
        }
    }

    func checkElements() {
        for (name, el) in elements.sorted(by: { $0.key < $1.key }) {
            let p = DocumentPath.join("/elements", name)
            guard let kind = string(el, "kind", p) else {
                if el["kind"] == nil { error(.schema, p, "element \(name) has no 'kind', which it requires") }
                continue
            }
            let common = ["kind", "repeat", "when", "z", "fixed", "start", "let", "plane", "opacity"]
            let byKind: [String: (known: [String], required: [String])] = [
                "text": (["at", "text", "runs", "style", "ink", "size", "anchor", "vanchor"], ["at"]),
                "line": (["from", "to", "style", "ink", "width", "turn", "pivot"], ["from", "to"]),
                "arrow": (["from", "to", "y", "ink", "width", "turn", "pivot"], ["from", "to", "ink"]),
                "outline": (["rect", "around", "pad", "style", "ink", "width"], ["style"]),
                "shape": (["rect", "corner", "ellipse", "points", "closed", "fill", "ink", "width", "turn", "pivot"], []),
                "group": (["members", "turn", "pivot"], ["members"]),
                "ten": (["rect", "look"], ["rect"]), "one": (["rect", "look"], ["rect"]),
                "stick": (["rect", "look"], ["rect"]), "circle": (["rect", "look"], ["rect"]),
            ]
            guard let spec = byKind[kind] else {
                error(.schema, p + "/kind", "'\(kind)' is not an element kind")
                continue
            }
            if Self.pieceKinds.contains(kind) { used.append(("components.arithmetic", p + "/kind")) }
            object(.object(el), p, known: common + spec.known, required: spec.required)
            // Text, outlines and pieces do not turn: a numeral stays upright and a piece's drawing is
            // fixed, so a `turn` or `pivot` on one is an error, not a key to ignore.
            if !Self.turnableKinds.contains(kind) {
                for key in ["turn", "pivot"] where el[key] != nil {
                    error(.schema, DocumentPath.join(p, key), "'\(key)' is for a line, arrow, shape or group, and \(name) is a \(kind)")
                }
            }
            let fixedScope = SlotScope(values: .paramsAndLets)
            // The element's own `let` names are locals of every key but `repeat` and `when`, which
            // fix how many instances there are and so cannot depend on one.
            let letNames = Set(el["let"]?.object?.keys ?? [])
            var scope = SlotScope(values: .all, locals: el["repeat"] != nil ? ["i"] : [])
            if el["let"] != nil { checkElementLet(el, p, scope) }
            scope.locals.formUnion(letNames)
            // The names that follow a value a `set` changes: it, and the `let` names computed from it.
            var firm = scope
            firm.unchanging = steadyNames
            var grew = !steadyNames.isEmpty
            while grew {
                grew = false
                for k in letNames where !firm.unchanging.contains(k) && !dependencies(DocumentPath.join(p, "let", k)).isDisjoint(with: firm.unchanging) {
                    firm.unchanging.insert(k)
                    grew = true
                }
            }
            slot(el["repeat"], p + "/repeat", .number, fixedScope)
            slot(el["when"], p + "/when", .truth, fixedScope)
            slot(el["z"], p + "/z", .number, scope)
            // A `z` that names a changing value is drawn in the order it gives at each moment (section 9.7).
            if !dependencies(p + "/z").isDisjoint(with: firm.unchanging) { used.append(("drawing.follow", p + "/z")) }
            // An element's own opacity, fixed or following a changing value, belongs to `drawing.follow` (section 9.7).
            if let opacity = el["opacity"] {
                slot(opacity, p + "/opacity", .number, scope)
                if case let .number(n) = opacity, !(n >= 0 && n <= 1) {
                    error(.schema, p + "/opacity", "opacity is \(Canonical.number(n)), not a number from 0 to 1")
                }
                used.append(("drawing.follow", p + "/opacity"))
            }
            if Self.turnableKinds.contains(kind) {
                slot(el["turn"], p + "/turn", .number, scope)
                point(el["pivot"], p + "/pivot", scope)
                if el["turn"] != nil { used.append(("drawing.turn", p + "/turn")) }
            }
            bool(el, "fixed", p)
            if let plane = string(el, "plane", p) {
                used.append(("drawing.planes", p + "/plane"))
                if plane != PlaneSpace.ground && !planes.contains(plane) { error(.ref, p + "/plane", "there is no plane '\(plane)'") }
                if el["fixed"] == .bool(true) {
                    error(.schema, p + "/plane", "\(name) is fixed, outside the camera, and lies on no plane")
                }
            }
            if Self.strokedKinds.contains(kind) { width(el["width"], p + "/width", scope) }
            if let start = object(el["start"], p + "/start", known: kind == "group" ? ["opacity"] : ["opacity", "progress"]) {
                slot(start["opacity"], p + "/start/opacity", .number, scope)
                slot(start["progress"], p + "/start/progress", .number, scope)
            }
            switch kind {
            case "text":
                point(el["at"], p + "/at", scope)
                entry(el, "text", p, part: .watch, locals: scope.locals, element: name)
                let style = oneOf(el, "style", p, ["equation", "total", "label", "note", "body"])
                let styleName = el["style"] == nil ? "body" : style
                for (run, v, rp) in map(el["runs"], p + "/runs") {
                    guard let r = object(v, rp, known: ["ink", "text"]) else { continue }
                    if let ri = role(r, "ink", rp), judged(ri), styleName != "equation" || (ri != "result" && ri != "text" && ownColours[ri] == nil) {
                        error(.capability, DocumentPath.join(rp, "ink"), PlayerRefusal.runInk)
                    }
                    entry(r, "text", rp, part: .watch, locals: scope.locals)
                    if !runs(of: name).contains(run) { error(.ref, rp, "\(name)'s entry has no placeholder {\(run)}") }
                }
                slot(el["size"], p + "/size", .number, scope)
                let anchor = oneOf(el, "anchor", p, ["start", "middle", "end"])
                _ = oneOf(el, "vanchor", p, ["baseline", "middle"])
                let ink = role(el, "ink", p)
                refuseInk(ink, p + "/ink")
                // What the player draws of a style, by the style's own anchor and ink where the element gives none.
                if let styleName, let (_, anchor0, ink0) = DocumentFilm.textDefaults[styleName],
                    let anchorNow = el["anchor"] == nil ? anchor0 : anchor, let inkNow = el["ink"] == nil ? ink0 : ink
                {
                    if styleName == "equation" && (anchorNow != "middle" || inkNow != "text") { error(.capability, p, PlayerRefusal.equation) }
                    if styleName == "total" && (anchorNow != "middle" || inkNow != "result") { error(.capability, p, PlayerRefusal.total) }
                }
            case "group":
                slot(el["members"], p + "/members", .selection, firm)
                // A group's members are the same for every state of the film, which `whole` is not.
                expressions[p + "/members"]?.root.walk { node in
                    if case let .call(f, _) = node.kind, f == "whole" {
                        error(.schema, p + "/members", "a group's members do not depend on the state, so they must not use whole()")
                    }
                }
            case "line":
                point(el["from"], p + "/from", scope)
                point(el["to"], p + "/to", scope)
                _ = oneOf(el, "style", p, ["rule", "divider"])
                refuseInk(role(el, "ink", p), p + "/ink")
            case "arrow":
                for key in ["from", "to"] {
                    if case .string = el[key] { slot(el[key], p + "/" + key, .selection, firm) } else { point(el[key], p + "/" + key, scope) }
                }
                slot(el["y"], p + "/y", .number, scope)
                refuseHue(role(el, "ink", p), p + "/ink") { PlayerRefusal.hue("arrow", $0) }
            case "outline":
                if el["rect"] == nil && el["around"] == nil { error(.schema, p, "an outline has rect or around") }
                if el["rect"] != nil && el["around"] != nil { error(.schema, p, "an outline has rect or around, not both") }
                rect(el["rect"], p + "/rect", scope)
                slot(el["around"], p + "/around", .selection, firm)
                slot(el["pad"], p + "/pad", .number, scope)
                let style = oneOf(el, "style", p, ["box", "ring", "hint", "target"])
                let ink = role(el, "ink", p)
                switch style {
                case "box", "ring": refuseHue(ink, p + "/ink") { PlayerRefusal.hue("outline", $0) }
                case let other?: if el["ink"] != nil { error(.capability, p + "/ink", PlayerRefusal.outlineInk(other)) }
                case nil: break
                }
                if (style == "box" || style == "ring") && el["ink"] == nil { error(.schema, p, "a \(style!) outline has no 'ink', which it requires") }
            case "shape":
                let geometry = ["rect", "ellipse", "points"].filter { el[$0] != nil }
                if geometry.count != 1 { error(.schema, p, "a shape has exactly one of rect, ellipse and points") }
                rect(el["rect"], p + "/rect", scope)
                rect(el["ellipse"], p + "/ellipse", scope)
                slot(el["corner"], p + "/corner", .number, scope)
                if let pts = el["points"] {
                    if case let .array(a) = pts {
                        for (k, x) in a.enumerated() {
                            if case .object = x { arc(x, p + "/points/\(k)", scope) } else { point(x, p + "/points/\(k)", scope) }
                        }
                    } else {
                        error(.schema, p + "/points", "points is not an array of points")
                    }
                }
                bool(el, "closed", p)
                refuseInk(role(el, "fill", p), fill: true, p + "/fill")
                refuseInk(role(el, "ink", p), p + "/ink")
                if el["fill"] == nil && el["ink"] == nil { error(.schema, p, "a shape has at least one of fill and ink") }
            default:
                rect(el["rect"], p + "/rect", scope)
                _ = oneOf(el, "look", p, ["pencil", "traded", "counted"])
            }
        }
    }

    /// An element's `let` (section 9.1): names for values computed for each instance, with `i`
    /// in scope when the element repeats. A name must not be any other name of the first
    /// namespace, so that a reader that does not know the key reports each use as an unknown
    /// name and never reads a document value of the same name.
    func checkElementLet(_ el: JSONObject, _ p: String, _ scope: SlotScope) {
        let names = Set(el["let"]?.object?.keys ?? [])
        var graph: [String: Set<String>] = [:]
        for (name, x, lp) in map(el["let"], p + "/let") {
            if DocumentNames.reserved.contains(name) {
                error(.schema, lp, "'\(name)' is reserved and cannot name a local")
            } else if params[name] != nil || lets[name] != nil || vars.contains(name) || elements[name] != nil {
                error(.schema, lp, "'\(name)' is already a name of the document; an element's let must not reuse a parameter, let, vars value or element")
            }
            var inner = scope
            inner.locals.formUnion(names)
            slot(x, lp, .value, inner)
            graph[name] = dependencies(lp).intersection(names)
        }
        reportCycle(graph, what: "the element's let values") { DocumentPath.join(p, "let", $0) }
    }

    private func shotName(_ path: String) -> String { String(path.split(separator: "/").last ?? "") }

    /// The steps of the sequence that play in shot `shot`: those that name it, through `like` or not, and
    /// those after one that does without a shot of their own (a step keeps the shot of the one before it).
    private func stepsPlaying(in shot: String) -> [String] {
        var holding = root["opening"]?.string
        var out: [String] = []
        for case let .string(name) in root["sequence"]?.array ?? [] {
            let own = root["steps"]?[name]
            let base = own?["like"]?.string.flatMap { root["steps"]?[$0] }
            let named = own?["shot"]?.string ?? base?["shot"]?.string
            holding = named ?? holding
            if holding == shot { out.append(name) }
        }
        return out
    }

    /// Whether step `name`, or the step it is `like`, has a `set` of `value`.
    private func changes(_ name: String, _ value: String) -> Bool {
        func visit(_ actions: JSONValue?) -> Bool {
            (actions?.object?.entries ?? []).contains { _, a in
                (a["do"] == .string("set") && a["value"] == .string(value)) || visit(a["then"])
            }
        }
        let own = root["steps"]?[name]
        let base = own?["like"]?.string.flatMap { root["steps"]?[$0] }
        return visit(own?["actions"] ?? base?["actions"])
    }

    func checkPartsAndShots() {
        let steady = SlotScope(values: .all, unchanging: steadyNames)
        for (_, v, p) in map(root["parts"], "/parts") { slot(v, p, .selection, steady) }
        for (_, v, p) in map(root["shots"], "/shots") {
            guard let o = object(v, p, known: ["frame", "region", "margin", "up", "follow", "tilt", "plane", "from", "backdrop"]) else { continue }
            checkSpace(of: o, p)
            if let f = o["follow"] {
                if let name = f.string {
                    if root["vars"]?[name] == nil {
                        error(.ref, p + "/follow", "there is no vars value '\(name)'")
                    } else if !stepsPlaying(in: shotName(p)).contains(where: { changes($0, name) }) {
                        warning(.ref, p + "/follow", "\(name) is followed by \(shotName(p)), but no step that plays in it changes \(name), so the camera follows nothing")
                    }
                } else {
                    error(.schema, p + "/follow", "follow is \(f.typeName), not the name of a vars value")
                }
            }
            if let f = o["frame"] {
                if case let .array(a) = f {
                    for (k, x) in a.enumerated() {
                        if case let .string(s) = x {
                            if !parts.contains(s) { error(.ref, p + "/frame/\(k)", "there is no part '\(s)'") }
                        } else {
                            error(.schema, p + "/frame/\(k)", "a part name is \(x.typeName), not a string")
                        }
                    }
                } else {
                    error(.schema, p + "/frame", "frame is not an array of part names")
                }
            }
            rect(o["region"], p + "/region", steady)
            slot(o["margin"], p + "/margin", .number, steady)
            slot(o["up"], p + "/up", .number, steady)
        }
        nameRef(root, "opening", "", in: shots, what: "shot")
    }

    /// The step `name` with `like` applied (section 11): every key of the named step except
    /// `when`, replaced by the step's own.
    func effectiveStep(_ name: String) -> JSONObject {
        guard let s = steps[name] else { return JSONObject() }
        guard let like = s["like"]?.string, let base = steps[like] else { return s }
        var out = base
        out["when"] = nil
        out["like"] = nil
        for (k, v) in s.entries { out[k] = v }
        return out
    }

    func checkSteps() {
        let seq = root["sequence"]
        var inSequence = Set<String>()
        if let seq {
            if case let .array(a) = seq, !a.isEmpty {
                for (k, x) in a.enumerated() {
                    let p = "/sequence/\(k)"
                    guard case let .string(s) = x else {
                        error(.schema, p, "a step name is \(x.typeName), not a string")
                        continue
                    }
                    if !inSequence.insert(s).inserted { error(.schema, p, "step '\(s)' is in the sequence twice") }
                    if steps[s] == nil { error(.ref, p, "there is no step '\(s)'") }
                }
            } else {
                error(.schema, "/sequence", "sequence is not a non-empty array of step names")
            }
        }
        if let st = root["steps"], st.object == nil { error(.schema, "/steps", "steps is \(st.typeName), not an object") }
        for (name, v, p) in map(root["steps"], "/steps") {
            if seq != nil && !inSequence.contains(name) { error(.ref, p, "step '\(name)' is not in the sequence") }
            guard let s = object(v, p, known: ["when", "shot", "camera", "doShot", "say", "actions", "duration", "hold", "counts", "like", "act", "why"])
            else { continue }
            if let like = string(s, "like", p) {
                if steps[like] == nil {
                    error(.ref, p + "/like", "there is no step '\(like)'")
                } else if steps[like]?["like"] != nil {
                    error(.schema, p + "/like", "step '\(like)' itself has like")
                }
            }
            let eff = effectiveStep(name)
            let actionNames = Set(eff["actions"]?.object?.keys ?? [])
            let scope = SlotScope(values: .all)
            slot(s["when"], p + "/when", .truth, scope)
            nameRef(s, "shot", p, in: shots, what: "shot")
            nameRef(s, "doShot", p, in: shots, what: "shot")
            _ = oneOf(s, "camera", p, ["cut"])
            if eff["say"] == nil { error(.schema, p, "step \(name) has no 'say', here or through like") }
            entry(s, "say", p, part: .watch)
            slot(s["duration"], p + "/duration", .number, scope)
            slot(s["hold"], p + "/hold", .number, scope)
            bool(s, "counts", p)
            actions(s["actions"], p + "/actions", names: actionNames, part: .watch)
            if let why = object(s["why"], p + "/why", known: ["say", "actions", "hold"], required: ["say"]) {
                entry(why, "say", p + "/why", part: .guided)
                actions(why["actions"], p + "/why/actions", names: Set(why["actions"]?.object?.keys ?? []), part: .guided)
                slot(why["hold"], p + "/why/hold", .number, scope)
            }
        }
    }

    /// The planes the document places (`drawing.planes`): each one's name and placement.
    func checkPlanes() {
        guard let value = root["planes"] else { return }
        used.append(("drawing.planes", "/planes"))
        for (name, v, p) in map(value, "/planes") {
            if name == PlaneSpace.ground { error(.schema, p, "'\(name)' is the ground, which every drawing lies on, and cannot name a plane") }
            guard let o = object(v, p, known: ["origin", "at", "height", "toward", "tilt", "scale"], required: ["at"]) else { continue }
            for key in ["origin", "at"] {
                guard let point = o[key] else { continue }
                guard case let .array(a) = point, a.count == 2, a.allSatisfy({ if case .number = $0 { true } else { false } }) else {
                    error(.schema, DocumentPath.join(p, key), "\(key) is not a point [x, y] of numbers")
                    continue
                }
            }
            for key in ["height", "toward"] { plainNumber(o, key, p) }
            plainNumber(o, "tilt", p, min: 0)
            if case let .number(t)? = o["tilt"], t > 90 {
                error(.schema, p + "/tilt", "tilt is \(Canonical.number(t)), and a plane is raised from 0 (lying flat) to 90 (standing upright)")
            }
            plainNumber(o, "scale", p)
            if case let .number(s)? = o["scale"], !(s > 0 && s.isFinite) {
                error(.schema, p + "/scale", "scale is \(Canonical.number(s)), not a number above 0")
            }
        }
    }

    /// Whether a shot is seen in space: it is on a plane, or its `tilt` is not the number 0.
    func isSeenInSpace(_ shot: JSONObject) -> String? {
        if let plane = shot["plane"]?.string, plane != PlaneSpace.ground { return "is on the plane \(plane)" }
        if let tilt = shot["tilt"], tilt != .number(0) { return "is tilted" }
        return nil
    }

    /// A shot's `tilt` and `plane` (`drawing.planes`), and why a shot that follows a value has neither.
    func checkSpace(of o: JSONObject, _ p: String) {
        if o["tilt"] != nil {
            used.append(("drawing.planes", p + "/tilt"))
            slot(o["tilt"], p + "/tilt", .number, SlotScope(values: .all, unchanging: steadyNames))
            if case let .number(t)? = o["tilt"], !(0...90).contains(t) {
                error(.schema, p + "/tilt", "tilt is \(Canonical.number(t)), and a tilt is from 0 (looking down) to 90 (looking level)")
            }
        }
        if let plane = string(o, "plane", p) {
            used.append(("drawing.planes", p + "/plane"))
            if plane != PlaneSpace.ground && !planes.contains(plane) { error(.ref, p + "/plane", "there is no plane '\(plane)'") }
        }
        if o["follow"] != nil, let why = isSeenInSpace(o) {
            error(.capability, p + "/follow", PlayerRefusal.followInSpace(shot: shotName(p), why: why))
        }
        if o["from"] != nil {
            used.append(("drawing.planes", p + "/from"))
            point(o["from"], p + "/from", SlotScope(values: .all, unchanging: steadyNames))
            if o["tilt"] == nil || o["tilt"] == .number(0) {
                error(.schema, p + "/from", "shot \(shotName(p)) says where its camera stands and looks straight down, so it has no line of sight to what it frames; give it a tilt above 0, or remove from")
            }
        }
        if o["backdrop"] != nil {
            used.append(("drawing.planes", p + "/backdrop"))
            refuseInk(role(o, "backdrop", p), fill: true, p + "/backdrop")
        }
    }

    /// A step's actions. `names` are the actions of the step as played (after `like`).
    func actions(_ value: JSONValue?, _ path: String, names: Set<String>, part: WordingCoverage.Part) {
        var graph: [String: Set<String>] = [:]
        for (name, v, p) in map(value, path) {
            action(v, p, scope: SlotScope(values: .all, actions: names), inner: false, part: part)
            graph[name] = timeDependencies(p + "/at")
        }
        reportCycle(graph, what: "the actions' start() and end()") { DocumentPath.join(path, $0, "at") }
    }

    /// One action. `inner` is true for an action in an `each`'s `then` or an `act`'s `then`.
    func action(_ value: JSONValue, _ p: String, scope: SlotScope, inner: Bool, part: WordingCoverage.Part) {
        guard let o = value.object else {
            error(.schema, p, "\(last(p)) is \(value.typeName), not an action")
            return
        }
        guard let verb = o["do"]?.string else {
            if o["do"] == nil { error(.schema, p, "\(last(p)) has no 'do', which it requires") } else { _ = string(o, "do", p) }
            return
        }
        guard Self.verbs.contains(verb) else {
            error(.schema, p + "/do", "'\(verb)' is not a verb")
            return
        }
        if inner && verb == "each" {
            error(.schema, p + "/do", "an each's then must not hold an each")
            return
        }
        let timing = ["dur", "each", "reverse", "ease"]
        // A `set` with `value` changes a `vars` value over `dur` (section 13.9); it has no target.
        let setsValue = verb == "set" && o["value"] != nil
        // A `frame` moves the camera to a shot within the step (section 13.15): among a step's own
        // actions only, with no target, and not a mark.
        if verb == "frame" {
            frameAction(o, p, inner: inner, part: part, scope: scope)
            return
        }
        var known = ["do", "target", "at", "when", "mark"] + (inner ? [] : ["wait"])
        let params: [String: [String]] = [
            "appear": ["rise", "grow", "place", "text", "from"], "fade": ["to"], "draw": [], "cross": ["fade"], "tint": ["ink"],
            "move": ["to", "via"], "gather": ["from"], "look": ["value"], "set": setsValue ? ["value", "to"] : ["text"], "tag": ["text", "ink"], "pulse": [], "turn": ["to"],
            "say": ["line", "count", "caption"], "each": ["gap", "let", "then"],
        ]
        known += params[verb]!
        if setsValue {
            known += ["dur", "ease"]
        } else if !Self.instantVerbs.contains(verb) && verb != "each" {
            known += timing
        }
        if verb == "say" || setsValue { known.removeAll { $0 == "target" } }
        let required: [String: [String]] = [
            "fade": ["to"], "tint": ["ink"], "gather": ["from"], "look": ["value"], "set": setsValue ? ["value", "to"] : ["text"], "tag": ["text"],
            "say": ["line"], "each": ["target", "gap", "then"],
        ]
        object(value, p, known: known, required: required[verb] ?? [])
        let atScope = inner ? SlotScope(values: .all, locals: scope.locals) : scope
        var plain = scope
        plain.actions = nil
        var perInstance = plain
        perInstance.locals.insert("i")
        slot(o["target"], p + "/target", .selection, plain)
        slot(o["at"], p + "/at", .number, atScope)
        slot(o["when"], p + "/when", .truth, plain)
        slot(o["dur"], p + "/dur", .number, plain)
        slot(o["each"], p + "/each", .number, plain)
        bool(o, "reverse", p)
        bool(o, "mark", p)
        ease(o, "ease", p)
        if !inner { wait(o, p, verb: verb) }
        switch verb {
        case "appear":
            slot(o["rise"], p + "/rise", .number, perInstance)
            slot(o["grow"], p + "/grow", .number, perInstance)
            slot(o["place"], p + "/place", .value, plain)
            if case .string = o["from"] { slot(o["from"], p + "/from", .selection, perInstance) } else { point(o["from"], p + "/from", perInstance) }
            if o["from"] != nil && o["rise"] != nil { error(.schema, p, "an appear has from or rise, not both") }
            entry(o, "text", p, part: part, locals: plain.locals)
        case "fade":
            if o["to"] != .string("ghost") { slot(o["to"], p + "/to", .number, perInstance) }
        case "cross":
            slot(o["fade"], p + "/fade", .number, plain)
        case "tint":
            refuseHue(role(o, "ink", p), p) { _ in PlayerRefusal.tintHue }
            checkTintTarget(o["target"], p, scope: plain)
        case "move":
            point(o["to"], p + "/to", perInstance)
            if let via = o["via"] {
                guard case let .array(frames) = via, !frames.isEmpty else {
                    error(.schema, p + "/via", "via is not a non-empty array of [offset, x, y]")
                    break
                }
                var last = 0.0
                var keyScope = perInstance
                keyScope.locals.formUnion(["x0", "y0"])
                for (k, f) in frames.enumerated() {
                    let fp = p + "/via/\(k)"
                    guard case let .array(a) = f, a.count == 3, case let .number(off) = a[0] else {
                        error(.schema, fp, "a keyframe is not [offset, x, y] with a number offset")
                        continue
                    }
                    if !(off > last && off < 1) { error(.schema, fp + "/0", "keyframe offsets are strictly between 0 and 1, in increasing order") }
                    last = off
                    slot(a[1], fp + "/1", .number, keyScope)
                    slot(a[2], fp + "/2", .number, keyScope)
                }
            }
        case "gather":
            slot(o["from"], p + "/from", .selection, plain)
        case "turn":
            slot(o["to"], p + "/to", .number, perInstance)
            used.append(("drawing.turn", p + "/do"))
        case "look":
            _ = oneOf(o, "value", p, ["pencil", "traded", "counted"])
        case "set" where setsValue:
            nameRef(o, "value", p, in: vars, what: "vars value")
            slot(o["to"], p + "/to", .number, plain)
            used.append(("drawing.follow", p + "/value"))
            for k in ["target", "text"] where o[k] != nil {
                error(.schema, DocumentPath.join(p, k), "a set with a value has no \(k): it changes the value, not a text")
            }
            if part != .watch { error(.schema, p, "a set with a value changes a vars value in the watched part, and this action is not in it") }
            if case let .string(name)? = o["value"], case let .bool(b)? = root["vars"]?[name] {
                error(.schema, DocumentPath.join("/vars", name), "\(name) is changed by a set, so it must start as a number, and it is \(b)")
            }
        case "set", "tag":
            entry(o, "text", p, part: part, locals: plain.locals)
            if verb == "tag" { refuseHue(role(o, "ink", p), p) { _ in PlayerRefusal.tagHue } }
        case "say":
            entry(o, "line", p, part: part, locals: plain.locals)
            bool(o, "count", p)
            bool(o, "caption", p)
        case "each":
            var local = plain
            local.locals.formUnion(["i", "index"])
            slot(o["gap"], p + "/gap", .number, local)
            var graph: [String: Set<String>] = [:]
            let letNames = Set(o["let"]?.object?.keys ?? [])
            for (name, x, lp) in map(o["let"], p + "/let") {
                if DocumentNames.reserved.contains(name) && name != "n" { error(.schema, lp, "'\(name)' is reserved and cannot name a local") }
                if params[name] != nil || lets[name] != nil || vars.contains(name) || elements[name] != nil {
                    error(.schema, lp, "'\(name)' is already a name of the document")
                }
                var ls = local
                ls.locals.formUnion(letNames)
                slot(x, lp, .value, ls)
                graph[name] = dependencies(lp).intersection(letNames)
            }
            reportCycle(graph, what: "the each's let values") { DocumentPath.join(p, "let", $0) }
            local.locals.formUnion(letNames)
            for (_, x, tp) in map(o["then"], p + "/then") {
                action(x, tp, scope: local, inner: true, part: part)
            }
        default:
            break
        }
    }

    /// A `frame` (section 13.15): `shot`, required, and the timing keys of a camera move.
    func frameAction(_ o: JSONObject, _ p: String, inner: Bool, part: WordingCoverage.Part, scope: SlotScope) {
        if inner {
            error(.schema, p + "/do", "a frame moves the camera among a step's own actions, not in an each's or an act's then")
            return
        }
        if part != .watch {
            error(.schema, p + "/do", "a frame moves the camera among a step's own actions, and this action is not one of them")
            return
        }
        for (k, why) in [
            ("target", "it moves the camera, not an element"), ("mark", "the camera's move is not undone, so it is not a mark"),
            ("cut", "give it \"dur\": 0 to cut"), ("camera", "\"camera\": \"cut\" is a step's key; give the frame \"dur\": 0 to cut"),
        ] where o[k] != nil {
            error(.schema, DocumentPath.join(p, k), "a frame has no \(k): \(why)")
        }
        // The keys named above are not reported again as unknown keys.
        object(.object(o), p, known: ["do", "shot", "at", "when", "wait", "dur", "ease", "target", "mark", "cut", "camera"], required: ["shot"])
        nameRef(o, "shot", p, in: shots, what: "shot")
        var plain = scope
        plain.actions = nil
        slot(o["at"], p + "/at", .number, scope)
        slot(o["when"], p + "/when", .truth, plain)
        slot(o["dur"], p + "/dur", .number, plain)
        ease(o, "ease", p)
        wait(o, p, verb: "frame")
    }

    /// An action's `wait` (section 12.6): `"voice"`, or a mark written `"@name"`, which an `each` does not wait for.
    func wait(_ o: JSONObject, _ p: String, verb: String) {
        guard let w = o["wait"] else { return }
        if w == .string("voice") { return }
        if case let .string(s) = w, s.hasPrefix("@"), DocumentNames.isName(String(s.dropFirst())) {
            if verb == "each" { error(.schema, p + "/wait", "an each waits for the voice at each iteration, not for a mark") }
            return
        }
        error(.schema, p + "/wait", "wait is \"voice\", a mark such as \"@earth\", or absent")
    }

    /// What a `tint` can be told of its target before any problem: a bare element that does not
    /// repeat is no run, and a run of a text element that is not an equation is not tinted. Any
    /// other target is judged when it is evaluated.
    func checkTintTarget(_ target: JSONValue?, _ path: String, scope: SlotScope) {
        guard let e = expressions[path + "/target"] else { return }
        func element(_ n: ExpressionNode) -> String? {
            if case let .index(base, _) = n.kind { return element(base) }
            guard case let .name(name) = n.kind, !scope.locals.contains(name), elements[name] != nil else { return nil }
            return name
        }
        switch e.root.kind {
        case let .name(name) where !scope.locals.contains(name):
            if let el = elements[name], el["repeat"] == nil, el["kind"]?.string != nil {
                error(.capability, path, PlayerRefusal.tintNeedsRun + name)
            }
        case let .member(base, run):
            if let name = element(base), let el = elements[name], el["kind"] == .string("text"), run != "cross",
                (el["style"] == nil ? "body" : el["style"]?.string).map({ $0 != "equation" }) == true
            {
                error(.capability, path, PlayerRefusal.tintEquation)
            }
        default: break
        }
    }

    /// The shots each step plays in, by step: the one it names or the one the step before held, and
    /// the shots its own `frame`s move to; and the shots the camera may hold when the step ends.
    func shotsPlayed() -> [String: [String]] {
        var out: [String: [String]] = [:]
        var holding = (root["opening"]?.string).map { [$0] } ?? []
        for case let .string(name) in root["sequence"]?.array ?? [] {
            let eff = effectiveStep(name)
            var playing = (eff["shot"]?.string).map { [$0] } ?? holding
            var framed: [String] = []
            for (_, a) in eff["actions"]?.object?.entries ?? [] where a["do"] == .string("frame") {
                if let shot = a["shot"]?.string { framed.append(shot) }
            }
            if let doShot = eff["doShot"]?.string { playing.append(doShot) }
            out[name] = playing + framed
            holding = framed.isEmpty ? (eff["shot"]?.string).map { [$0] } ?? holding : framed
        }
        return out
    }

    func checkInteraction() {
        let played = shotsPlayed()
        for (name, s) in steps.sorted(by: { $0.key < $1.key }) {
            let p = DocumentPath.join("/steps", name)
            guard let actObject = s["act"] else { continue }
            for shot in played[name] ?? [] {
                if let spec = root["shots"]?[shot]?.object, let why = isSeenInSpace(spec) {
                    error(.capability, p + "/act", PlayerRefusal.actInSpace(step: name, shot: shot, why: why))
                    break
                }
            }
            if actObject.object?["input"] == .string("drag") {
                checkDragAct(step: name, actObject, p + "/act")
                continue
            }
            guard let act = object(actObject, p + "/act", known: [
                "input", "say", "targets", "need", "many", "order", "bind", "keep", "ink", "tally", "pad", "begin", "then", "done",
                "interrupts", "misses",
            ] + Self.dragOnlyKeys, required: ["input", "targets"]) else { continue }
            let ap = p + "/act"
            let eff = effectiveStep(name)
            let actionNames = Set(eff["actions"]?.object?.keys ?? [])
            let scope = SlotScope(values: .all)
            _ = oneOf(act, "input", ap, ["stroke", "tap", "drag"])
            for k in Self.dragOnlyKeys where act[k] != nil {
                error(.schema, DocumentPath.join(ap, k), "\(k) is a key of an act with input \"drag\", and this act's input is not")
            }
            entry(act, "say", ap, part: .guided)
            slot(act["targets"], ap + "/targets", .selection, scope)
            slot(act["need"], ap + "/need", .number, scope)
            for k in ["many", "keep", "interrupts"] { bool(act, k, ap) }
            if let order = act["order"] {
                if case let .array(a) = order, !a.isEmpty {
                    for (k, x) in a.enumerated() { slot(x, ap + "/order/\(k)", .selection, scope) }
                } else {
                    error(.schema, ap + "/order", "order is not a non-empty array of selections")
                }
            }
            nameRef(act, "bind", ap, in: vars, what: "vars value")
            role(act, "ink", ap)
            role(act, "tally", ap)
            slot(act["pad"], ap + "/pad", .number, scope)
            checkActOutcome(act, ap, actionNames: actionNames, scope: scope, drag: false)
        }
        if let t = object(root["try"], "/try", known: ["question", "say", "note"], required: ["question", "say"]) {
            entry(t, "question", "/try", part: .tryOne)
            entry(t, "say", "/try", part: .tryOne)
            entry(t, "note", "/try", part: .tryOne)
        }
        if let i = object(root["intro"], "/intro", known: ["watch", "guided"], required: ["watch"]) {
            entry(i, "watch", "/intro", part: .watch)
            entry(i, "guided", "/intro", part: .guided)
        }
        // With the capability `input.drag`, `axis` and `per` may be left out together, and the drag is read from the
        // drawing as an act's is (section 15.6).
        let readsDrag = (root["requires"]?.array ?? []).contains(.string("input.drag"))
        if let w = object(root["whatIf"], "/whatIf", known: ["say", "handle", "bind", "range", "axis", "per", "snap", "goals", "done"],
                          required: ["say", "handle", "bind", "range", "goals"] + (readsDrag ? [] : ["axis", "per"])) {
            let scope = SlotScope(values: .all)
            entry(w, "say", "/whatIf", part: .whatIf)
            slot(w["handle"], "/whatIf/handle", .selection, scope)
            nameRef(w, "bind", "/whatIf", in: vars, what: "vars value")
            if readsDrag, w["axis"] == nil || w["per"] == nil {
                if w["axis"] != nil || w["per"] != nil {
                    error(.schema, "/whatIf", "a What if? gives axis and per together, or neither, when it is read from the drawing")
                } else {
                    used.append(("drawing.follow", "/whatIf/bind"))
                    if case let .string(v)? = w["bind"], vars.contains(v), let handle = expressions["/whatIf/handle"] {
                        var named = Set<String>()
                        handle.root.walk { if case let .name(n) = $0.kind, elements[n] != nil { named.insert(n) } }
                        if !named.isEmpty && named.isDisjoint(with: dragFollowing(v)) {
                            error(.ref, "/whatIf/handle", "\(named.sorted().joined(separator: ", ")) does not follow \(v): none of its keys names \(v), directly or through a let, so a drag would move nothing")
                        }
                    }
                }
            }
            if let r = w["range"] {
                if case let .array(a) = r, a.count == 2 {
                    slot(a[0], "/whatIf/range/0", .number, scope)
                    slot(a[1], "/whatIf/range/1", .number, scope)
                } else {
                    error(.schema, "/whatIf/range", "range is not [min, max]")
                }
            }
            _ = oneOf(w, "axis", "/whatIf", ["x", "y"])
            slot(w["per"], "/whatIf/per", .number, scope)
            slot(w["snap"], "/whatIf/snap", .number, scope)
            if let goals = w["goals"] {
                if case let .array(a) = goals, !a.isEmpty {
                    for (k, g) in a.enumerated() {
                        let gp = "/whatIf/goals/\(k)"
                        guard let go = object(g, gp, known: ["when", "say", "show"], required: ["when", "say", "show"]) else { continue }
                        slot(go["when"], gp + "/when", .truth, scope)
                        entry(go, "say", gp, part: .whatIf)
                        slot(go["show"], gp + "/show", .value, scope)
                    }
                } else {
                    error(.schema, "/whatIf/goals", "goals is not a non-empty array")
                }
            }
            entry(w, "done", "/whatIf", part: .whatIf)
        }
        if let plays = object(root["plays"], "/plays", known: ["paced", "skippable"]) {
            nameRef(plays, "paced", "/plays", in: wordingNames, what: "wording")
            nameRef(plays, "skippable", "/plays", in: wordingNames, what: "wording")
        }
    }

    /// The keys of an act that belong to `input: "drag"` alone (section 15.2).
    static let dragOnlyKeys = ["handle", "value", "range", "wrap", "snap", "right", "label", "reads", "early"]
    /// The keys of an act that a drag does not have, with why.
    static let notDragKeys: [(String, String)] = [
        ("targets", "it takes no instance, it moves a handle"), ("need", "a drag is done when it is right, once"),
        ("many", "a drag takes no instances"), ("order", "a drag takes no instances"),
        ("bind", "a drag changes the value that value names"), ("keep", "a drag leaves no stroke"),
        ("ink", "a drag leaves no stroke"), ("tally", "a drag takes no targets to count"),
        ("interrupts", "a drag says nothing on a mark"),
    ]

    /// The keys of an act that say what happens once the viewer has done it: `begin`, `then`, `done` and
    /// `misses` (sections 15.3 and 15.4).
    func checkActOutcome(_ act: JSONObject, _ ap: String, actionNames: Set<String>, scope: SlotScope, drag: Bool) {
        let missKinds: Set<String> = drag ? ["tap", "nothing", "short", "place"] : ["tap", "stroke", "nothing", "tooMany", "order", "slip"]
        nameRef(act, "begin", ap, in: actionNames, what: "action in this step")
        if let then = act["then"] {
            switch then {
            case let .string(t):
                if t != "watch" && !actionNames.contains(t) { error(.ref, ap + "/then", "there is no action '\(t)' in this step") }
            case .object:
                action(then, ap + "/then", scope: SlotScope(values: .all), inner: true, part: .guided)
            default:
                error(.schema, ap + "/then", "then is \(then.typeName), not \"watch\", an action's name or an action")
            }
        }
        if let done = act["done"] {
            switch done {
            case .string: entry(act, "done", ap, part: .guided)
            case let .array(a) where !a.isEmpty:
                for (k, x) in a.enumerated() {
                    if case let .string(n) = x {
                        if !actionNames.contains(n) { error(.ref, ap + "/done/\(k)", "there is no action '\(n)' in this step") }
                    } else {
                        error(.schema, ap + "/done/\(k)", "an action's name is \(x.typeName), not a string")
                    }
                }
            default:
                error(.schema, ap + "/done", "done is an entry's name or a non-empty array of action names")
            }
        }
        for (key, x, mp) in map(act["misses"], ap + "/misses", keys: { !$0.isEmpty }, what: "miss") {
            if drag, ["stroke", "tooMany", "order", "slip"].contains(key) {
                error(.schema, mp, "a drag has no \(key) miss: that is a miss of a stroke or a tap")
            } else if !missKinds.contains(key) {
                // Any other key is a selection.
                do {
                    let e = try DocumentExpression(key)
                    expressions[mp] = e
                    checkNames(e.root, mp, scope)
                } catch {
                    self.error(.expr, mp, at: error.at, error.message)
                }
            }
            guard case let .string(line) = x else {
                error(.schema, mp, "a miss's line is \(x.typeName), not an entry's name")
                continue
            }
            entryUses.append(EntryUse(name: line, path: mp, locals: key == "tooMany" ? ["left"] : key == "slip" ? ["taken"] : [], part: .guided))
        }
    }

    /// An act with `input: "drag"` (section 15.2): the keys it has and those it lacks, the value it changes
    /// and the handle that follows it, and what can be told of it before any problem. What needs a
    /// problem's values is `ExplainerDocument.dragFindings`.
    func checkDragAct(step name: String, _ value: JSONValue, _ ap: String) {
        let eff = effectiveStep(name)
        let actionNames = Set(eff["actions"]?.object?.keys ?? [])
        let scope = SlotScope(values: .all)
        guard let act = object(value, ap, known: [
            "input", "say", "pad", "begin", "then", "done", "misses",
        ] + Self.dragOnlyKeys + Self.notDragKeys.map(\.0), required: ["input", "handle", "value", "range", "label", "reads"]) else { return }
        used.append(("input.drag", ap + "/input"))
        for (k, why) in Self.notDragKeys where act[k] != nil {
            error(.schema, DocumentPath.join(ap, k), "an act with input \"drag\" has no \(k): \(why)")
        }
        entry(act, "say", ap, part: .guided)
        entry(act, "label", ap, part: .guided)
        entry(act, "reads", ap, part: .guided)
        slot(act["handle"], ap + "/handle", .selection, scope)
        slot(act["pad"], ap + "/pad", .number, scope)
        slot(act["snap"], ap + "/snap", .number, scope)
        slot(act["right"], ap + "/right", .truth, scope)
        bool(act, "wrap", ap)
        bool(act, "early", ap)
        if let r = act["range"] {
            if case let .array(a) = r, a.count == 2 {
                slot(a[0], ap + "/range/0", .number, scope)
                slot(a[1], ap + "/range/1", .number, scope)
            } else {
                error(.schema, ap + "/range", "range is not [min, max]")
            }
        }
        // The value the drag changes: a `vars` value that starts as a number.
        if let v = string(act, "value", ap) {
            nameRef(act, "value", ap, in: vars, what: "vars value")
            used.append(("drawing.follow", ap + "/value"))
            if vars.contains(v) {
                if case let .bool(b)? = root["vars"]?[v] {
                    error(.ref, ap + "/value", "\(v) is changed by a drag, so it must start as a number, and it is \(b)")
                }
                // The handle must follow it.
                if let handle = expressions[ap + "/handle"] {
                    var named = Set<String>()
                    handle.root.walk { if case let .name(n) = $0.kind, elements[n] != nil { named.insert(n) } }
                    let following = dragFollowing(v)
                    if !named.isEmpty && named.isDisjoint(with: following) {
                        error(.ref, ap + "/handle", "\(named.sorted().joined(separator: ", ")) does not follow \(v): none of its keys names \(v), directly or through a let, so a drag would move nothing")
                    }
                }
                // Which `set` gives the right value, or `right` does.
                let sets = Self.sets(of: v, in: eff["actions"])
                if sets.isEmpty && act["right"] == nil {
                    error(.schema, ap, "step \(name) has no set of \(v) and its act has no right, so nothing says which value is right")
                } else if sets.count > 1 {
                    error(.schema, ap, "step \(name) has \(sets.count) sets of \(v) (\(sets.joined(separator: ", "))); the right value is the to of one")
                }
                if act["right"] != nil { checkLooseRight(step: name, value: v, ap: ap) }
            }
        }
        checkActOutcome(act, ap, actionNames: actionNames, scope: scope, drag: true)
    }

    /// The elements that follow the `vars` value `name`, as the film follows them.
    func dragFollowing(_ name: String) -> Set<String> {
        if let known = dragFollowers[name] { return known }
        let found = FollowAnalysis(root: root, expressions: expressions, only: [name]).following
        dragFollowers[name] = found
        return found
    }

    /// The paths of the `set`s of `value` among `actions`, including those an `each` holds.
    static func sets(of value: String, in actions: JSONValue?, path: String = "") -> [String] {
        var out: [String] = []
        for (name, action) in actions?.object?.entries ?? [] {
            let p = DocumentPath.join(path, name)
            if action["do"] == .string("set"), action["value"] == .string(value) { out.append(name) }
            out += sets(of: value, in: action["then"], path: p)
        }
        return out
    }

    /// A drag whose `right` admits values other than the `set`'s `to`, while a later step's `set` of the
    /// same value goes to a number that names a parameter the step's own `set` names and `right` does not:
    /// the later step would go on from the value the viewer left and arrive at the one the parameter gives
    /// (section 15.3).
    func checkLooseRight(step name: String, value v: String, ap: String) {
        func reach(_ path: String) -> Set<String> {
            var seen = Set<String>()
            var todo = Array(dependencies(path))
            while let n = todo.popLast() {
                guard seen.insert(n).inserted else { continue }
                if lets[n] != nil { todo += dependencies(DocumentPath.join("/let", n)) }
            }
            return seen
        }
        let fixed = reach(ap + "/right")
        var own = Set<String>()
        for action in Self.sets(of: v, in: effectiveStep(name)["actions"]) {
            own.formUnion(reach(DocumentPath.join("/steps", name, "actions", action, "to")).filter { params[$0] != nil })
        }
        let order = (root["sequence"]?.array ?? []).compactMap(\.string)
        guard let at = order.firstIndex(of: name) else { return }
        var reported = Set<String>()
        for later in order[(at + 1)...] {
            for action in Self.sets(of: v, in: effectiveStep(later)["actions"]) {
                let to = DocumentPath.join("/steps", later, "actions", action, "to")
                for param in reach(to).filter({ own.contains($0) }).sorted() where !fixed.contains(param) && reported.insert(param).inserted {
                    warning(.eval, ap + "/right", "right admits values other than the set's to, and step \(later) sets \(v) to a number that names the parameter \(param), which right does not; step \(later) would go on from the value the viewer left")
                }
            }
        }
    }

    func checkStyle() {
        guard let style = object(root["style"], "/style", known: ["palette", "overrides", "easings", "motion"]) else { return }
        if style["palette"] != nil {
            error(.schema, "/style/palette", "a document does not give a palette; name its own colours under colours")
        }
        checkOverrides(style["overrides"])
        for (name, v, p) in map(style["easings"], "/style/easings") {
            if name == "linear" { error(.schema, p, "linear cannot be redefined") }
            guard case let .array(a) = v, a.count == 4, a.allSatisfy({ if case .number = $0 { true } else { false } }) else {
                error(.schema, p, "a curve is [x1, y1, x2, y2] of numbers")
                continue
            }
            for k in [0, 2] {
                if case let .number(x) = a[k], !(0...1).contains(x) { error(.schema, p + "/\(k)", "a curve's x is from 0 to 1") }
            }
        }
        if let motion = object(style["motion"], "/style/motion", known: ["durations", "easings", "camera"]) {
            if let d = object(motion["durations"], "/style/motion/durations", known: ["appear", "draw", "fade", "travel", "lag", "hold"]) {
                for k in d.keys { plainNumber(d, k, "/style/motion/durations", min: 0) }
            }
            if let e = object(motion["easings"], "/style/motion/easings", known: ["appear", "draw", "fade", "travel"]) {
                for k in e.keys { ease(e, k, "/style/motion/easings") }
            }
            if let c = object(motion["camera"], "/style/motion/camera", known: ["at", "duration", "easing", "margin", "dim", "lens"]) {
                for k in ["at", "duration", "margin", "dim"] { plainNumber(c, k, "/style/motion/camera", min: 0) }
                if c["lens"] != nil {
                    used.append(("drawing.planes", "/style/motion/camera/lens"))
                    plainNumber(c, "lens", "/style/motion/camera")
                    if case let .number(l)? = c["lens"], !(10...120).contains(l) {
                        error(.schema, "/style/motion/camera/lens", "lens is \(Canonical.number(l)), and a lens is a vertical angle of view from 10 to 120 degrees")
                    }
                }
                ease(c, "easing", "/style/motion/camera")
            }
        }
    }

    static func isColour(_ s: String) -> Bool {
        let u = Array(s.unicodeScalars)
        return u.count == 7 && u[0] == "#" && u.dropFirst().allSatisfy { $0.properties.isASCIIHexDigit }
    }

    func checkCapabilities() {
        let declared = Set(root["requires"]?.array?.compactMap(\.string) ?? [])
        var reported = Set<String>()
        for (cap, path) in used where !declared.contains(cap) && !reported.contains(cap) {
            reported.insert(cap)
            error(.capability, path, "this uses the capability '\(cap)', and the document's requires does not list it")
        }
    }

    func checkSamples() {
        guard let samples = root["samples"] else { return }
        guard case let .array(a) = samples, !a.isEmpty else {
            error(.schema, "/samples", "samples is not a non-empty array of problems")
            return
        }
        for (k, s) in a.enumerated() {
            let p = "/samples/\(k)"
            if a[..<k].contains(s) { error(.schema, p, "this sample is given twice") }
            guard let o = s.object else {
                error(.schema, p, "a sample is \(s.typeName), not an object")
                continue
            }
            var values: [String: DocumentValue] = [:]
            for (key, v) in o.entries {
                guard let value = DocumentValue(json: v) else {
                    error(.schema, DocumentPath.join(p, key), "a problem's value is \(v.typeName), not a number, truth value or string")
                    continue
                }
                values[key] = value
            }
            // A sample is checked against parameters that can themselves be read.
            if findings.contains(where: { $0.severity == .error && $0.path.hasPrefix("/params") }) { continue }
            for f in ProblemCheck.check(values, params: root["params"]?.object ?? JSONObject(), expressions: expressions) {
                findings.append(DocumentFinding(.error, .range, f.path.isEmpty ? p : DocumentPath.join(p, f.path), values: values, f.message))
            }
        }
    }
}

// MARK: what a problem's values show of a drag (section 21)

/// A drag's handle as a polygon at a value, and what is measured of it. Lengths are in the drawing's units.
private enum DragShape {
    /// The points of the drawn instance's outline, turned as it is drawn; the corners of its bounds for
    /// what has no outline of its own.
    static func outline(_ d: DrawnInstance) -> [CGPoint] {
        var points: [CGPoint]
        switch d.shape {
        case let .shape(outline, _, _):
            switch outline {
            case let .lines(p, _): points = p
            case let .rect(r, _): points = corners(r)
            case let .ellipse(r):
                points = (0..<24).map { k in
                    let a = Double(k) * .pi / 12
                    return CGPoint(x: r.midX + r.width / 2 * cos(a), y: r.midY + r.height / 2 * sin(a))
                }
            case let .path(segments): points = OutlineEntry.entries(of: segments)?.map(\.start) ?? corners(d.bounds)
            }
        case let .line(from, to, _, _): points = [from, to]
        case let .arrow(p, _): points = p
        default: return corners(d.bounds)
        }
        if d.start.turn != 0 { points = points.map { Turning.turn($0, by: d.start.turn, about: d.pivot) } }
        return points
    }

    static func corners(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }

    /// The point of `points` furthest from `pivot`: the far end of a hand.
    static func far(_ points: [CGPoint], from pivot: CGPoint) -> CGPoint {
        points.max { hypot($0.x - pivot.x, $0.y - pivot.y) < hypot($1.x - pivot.x, $1.y - pivot.y) } ?? pivot
    }

    /// The least width of the polygon: the least, over the directions of its convex hull's edges, of its
    /// extent across that direction.
    static func width(_ points: [CGPoint]) -> Double {
        let hull = convexHull(points)
        guard hull.count >= 3 else { return 0 }
        var least = Double.infinity
        for k in hull.indices {
            let a = hull[k]
            let b = hull[(k + 1) % hull.count]
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 1e-9 else { continue }
            var across = 0.0
            for q in hull {
                let cross: Double = (b.x - a.x) * (a.y - q.y) - (a.x - q.x) * (b.y - a.y)
                across = max(across, abs(cross) / length)
            }
            least = min(least, across)
        }
        return least.isFinite ? least : 0
    }

    static func convexHull(_ input: [CGPoint]) -> [CGPoint] {
        let p = input.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard p.count > 2 else { return p }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        var lower: [CGPoint] = []
        for q in p {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], q) <= 0 { lower.removeLast() }
            lower.append(q)
        }
        var upper: [CGPoint] = []
        for q in p.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], q) <= 0 { upper.removeLast() }
            upper.append(q)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }

    /// The distance from `p` to the polygon's outline (a polyline, closed when it has three points or more).
    static func distance(from p: CGPoint, to polygon: [CGPoint]) -> Double {
        guard polygon.count > 1 else { return polygon.first.map { hypot(p.x - $0.x, p.y - $0.y) } ?? .infinity }
        var least = Double.infinity
        for k in 0..<(polygon.count > 2 ? polygon.count : 1) {
            let a = polygon[k]
            let b = polygon[(k + 1) % polygon.count]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let l2 = dx * dx + dy * dy
            let t = l2 > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2)) : 0
            least = min(least, hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy)))
        }
        return least
    }

    /// Points along the outline, at most `spacing` apart.
    static func along(_ polygon: [CGPoint], spacing: Double) -> [CGPoint] {
        guard polygon.count > 1 else { return polygon }
        var out: [CGPoint] = []
        for k in 0..<(polygon.count > 2 ? polygon.count : 1) {
            let a = polygon[k]
            let b = polygon[(k + 1) % polygon.count]
            let steps = max(1, Int((hypot(b.x - a.x, b.y - a.y) / spacing).rounded(.up)))
            for j in 0..<steps {
                let t = Double(j) / Double(steps)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return out
    }

    /// The greatest distance between corresponding points of two outlines; infinite when they differ in length.
    static func difference(_ a: [CGPoint], _ b: [CGPoint]) -> Double {
        guard a.count == b.count else { return .infinity }
        return zip(a, b).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
    }
}

extension ExplainerDocument {
    /// The longer side, in points, of the narrowest drawing area a drag's handle is judged at.
    static let dragReferenceSide = 800.0
    /// The width in points of a target a finger takes hold of (EXP-18).
    static let touchTarget = 44.0
    /// How far from a handle's pivot a touch changes nothing, in drawing units (section 15.3).
    static let dragDeadRadius = 40.0
    /// What a drag's `pad` is without one, in drawing units (section 15.2).
    static let dragDefaultPad = 24.0

    /// The drag acts of the steps, with the paths of their acts. A step's `like` is followed.
    func dragActs() -> [(step: String, path: String, act: JSONObject)] {
        var out: [(String, String, JSONObject)] = []
        let steps = root["steps"]?.object
        for name in steps?.keys ?? [] {
            guard var step = steps?[name]?.object else { continue }
            var owner = name
            if step["act"] == nil, let like = step["like"]?.string, let base = steps?[like]?.object, let act = base["act"] {
                step["act"] = act
                owner = name
            }
            if let act = step["act"]?.object, act["input"] == .string("drag") {
                out.append((owner, DocumentPath.join("/steps", name, "act"), act))
            }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    /// What reading the document's drag acts finds in each of its samples (section 21): the findings of
    /// `dragFindings(problem:)` for each, each reported once.
    func dragFindings() -> [DocumentFinding] {
        let acts = dragActs()
        guard !acts.isEmpty else { return [] }
        var out: [DocumentFinding] = []
        var seen = Set<String>()
        for values in samples {
            for f in dragFindings(problem: values, acts: acts) where seen.insert(f.code.rawValue + " " + f.path + " " + f.message).inserted {
                out.append(f)
            }
        }
        return out
    }

    /// What evaluating the document's drag acts for one problem finds: the right value out of reach, a wrap that
    /// would jump, a step already done as it opens, a handle that folds back, a handle too narrow to take hold
    /// of, and what a miss or a reading cannot tell apart. A problem the document cannot be played for gives none,
    /// since playing it reports why.
    public func dragFindings(problem values: [String: DocumentValue]) -> [DocumentFinding] {
        dragFindings(problem: values, acts: dragActs())
    }

    func dragFindings(problem values: [String: DocumentValue], acts: [(step: String, path: String, act: JSONObject)]) -> [DocumentFinding] {
        guard !acts.isEmpty, !findings.hasErrors else { return [] }
        // The narrowest area the document is made for, which the handle's size is judged at.
        let area = areaEntries.map(\.min).min().map { Self.area(ratio: $0, longerSide: Self.dragReferenceSide) }
        guard let resolved = try? resolve(problem: values, area: area) else { return [] }
        let film = Resolver(self, problem: values, layout: resolved.layout, area: area, wording: resolved.wording, locale: resolved.locale, playback: DocumentPlayback())
        guard let built = try? DocumentFilm(resolved, resolver: film) else { return [] }
        let g = Resolver(self, problem: values, layout: resolved.layout, area: area, wording: resolved.wording, locale: resolved.locale, playback: DocumentPlayback())
        let roles = DocumentRoles(colours: colours, overrides: overridingColours)
        let scale = area.map { Double(min($0.width / resolved.size.width, $0.height / resolved.size.height)) }
            ?? Self.dragReferenceSide / Double(max(resolved.size.width, resolved.size.height))
        var out: [DocumentFinding] = []

        func report(_ severity: DocumentFinding.Severity, _ code: DocumentFinding.Code, _ path: String, _ message: String) {
            out.append(DocumentFinding(severity, code, path, values: values, message))
        }
        func points(_ n: Double) -> String { Canonical.number((n * 10).rounded() / 10) }

        for (step, ap, act) in acts {
            guard let k = resolved.steps.firstIndex(where: { $0.name == step }), case let .string(v)? = act["value"] else { continue }
            func number(_ key: String, default d: Double? = nil) -> Double? { try? g.number(ap + "/" + key, default: d, what: key) }
            guard let lo = number("range/0"), let hi = number("range/1"), let snap = number("snap", default: 1),
                  let pad = number("pad", default: Self.dragDefaultPad), let handles = try? g.selection(ap + "/handle").instances.map(\.whole), !handles.isEmpty
            else { continue }
            if !(hi > lo) {
                report(.error, .eval, ap + "/range", "range [\(Canonical.number(lo)), \(Canonical.number(hi))] has no length")
                continue
            }
            if !(snap > 0) {
                report(.error, .eval, ap + "/snap", "snap is \(Canonical.number(snap)), not more than 0")
                continue
            }
            let wraps = act["wrap"] == .bool(true)

            /// The handle, as drawn with the value at `x`.
            func drawn(_ i: DocumentInstance, at x: Double) -> DrawnInstance? {
                let kept = (g.varValues, g.state)
                defer { (g.varValues, g.state) = kept }
                g.state = [:]
                g.varValues[v] = .number(x)
                return try? DocumentFilm.drawn(i, g, roles)
            }
            /// The elements' instances that follow the value, which wrap and fold judge.
            let followers: [DocumentInstance] = FollowAnalysis(root: root, expressions: expressions, only: [v]).following.sorted().flatMap { name -> [DocumentInstance] in
                guard let n = try? g.instanceCount(name) else { return [] }
                let repeated = root["elements"]?[name]?["repeat"] != nil
                return (0..<(repeated ? n : 1)).map { DocumentInstance(name, repeated ? $0 : nil) }
            }

            // The right value is reachable: the `set`'s `to` lies in the range, on a place of the snap.
            let tracks = built.valueTracks[k].filter { $0.name == v }
            for t in tracks {
                if t.to < lo - 1e-9 || t.to > hi + 1e-9 {
                    report(.error, .eval, t.path + "/to", "step \(step): the set takes \(v) to \(Canonical.number(t.to)), outside the drag's range [\(Canonical.number(lo)), \(Canonical.number(hi))] at \(ap), so the right value cannot be reached")
                } else {
                    let places = (t.to - lo) / snap
                    if abs(places - places.rounded()) > 1e-9 {
                        report(.error, .eval, t.path + "/to", "step \(step): the set takes \(v) to \(Canonical.number(t.to)), which is not \(Canonical.number(lo)) plus a multiple of the drag's snap \(Canonical.number(snap)) at \(ap), so the right value cannot be reached")
                    }
                }
            }

            // Where the step starts.
            let start: Double? = built.carriedValues[k][v] ?? { if case let .number(n)? = try? g.value(of: v) { return n } else { return nil } }()
            if let x0 = start {
                let kept = (g.varValues, g.state)
                g.varValues[v] = .number(x0)
                let right: Bool? = act["right"] != nil ? try? g.truth(ap + "/right") : tracks.first.map { abs($0.to - x0) < 1e-9 }
                (g.varValues, g.state) = kept
                if right == true {
                    report(.warning, .eval, ap, "step \(step): \(v) is \(Canonical.number(x0)) as the step begins, which is already right, so the step is done before the viewer has moved anything")
                }
            }

            // A reference to what the handle is: the instances it may be, as drawn at the start.
            let x0 = start ?? lo
            for h in handles {
                guard let at = drawn(h, at: x0) else { continue }
                let name = h.description

                // Wrap: the drawing is the same at both ends.
                if wraps {
                    var worst: (Double, DocumentInstance)?
                    for f in followers {
                        guard let a = drawn(f, at: lo), let b = drawn(f, at: hi) else { continue }
                        let d = DragShape.difference(DragShape.outline(a), DragShape.outline(b))
                        if d > 0.05, d > (worst?.0 ?? 0) { worst = (d, f) }
                    }
                    if let (d, f) = worst {
                        report(.error, .eval, ap + "/wrap", "step \(step): wrap is true, and \(f) is drawn \(d.isFinite ? Canonical.number((d * 10).rounded() / 10) + " units" : "differently") apart at \(v) \(Canonical.number(lo)) and at \(Canonical.number(hi)), so going round would jump")
                    }
                }

                // The path of the handle's far end over the range: it must not double back on itself.
                let pivot = at.pivot
                let count = min(1440, max(360, Int(((hi - lo) / (snap / 4)).rounded(.up))))
                var path: [(x: Double, p: CGPoint)] = []
                for j in 0...count {
                    let x = lo + (hi - lo) * Double(j) / Double(count)
                    if let d = drawn(h, at: x) { path.append((x, DragShape.far(DragShape.outline(d), from: d.pivot))) }
                }
                var foldedAt: Double?
                var last: CGVector?
                for j in 1..<max(path.count, 1) {
                    let d = CGVector(dx: path[j].p.x - path[j - 1].p.x, dy: path[j].p.y - path[j - 1].p.y)
                    guard hypot(d.dx, d.dy) > 1e-6 else { continue }
                    if let l = last, (l.dx * d.dx + l.dy * d.dy) / (hypot(l.dx, l.dy) * hypot(d.dx, d.dy)) < -0.5 {
                        foldedAt = path[j - 1].x
                        break
                    }
                    last = d
                }
                if let x = foldedAt {
                    report(.warning, .eval, ap + "/range", "step \(step): the far end of \(name) doubles back on its own path near \(v) \(Canonical.number((x * 100).rounded() / 100)), where two values draw it at the same place, so a drag cannot tell them apart")
                }

                // Size: the handle's capsule, and the places the far end rests at.
                let width = max(DragShape.width(DragShape.outline(at)), 2)
                let capsule = (width + 2 * pad) * scale
                let areaText = "a drawing area \(Canonical.number(Self.dragReferenceSide)) points on its longer side" + (area == nil ? "" : " at the narrowest shape declared")
                if capsule < Self.touchTarget {
                    let needed = ((Self.touchTarget / scale - width) / 2).rounded(.up)
                    report(.warning, .touch, ap + "/pad", "step \(step): the capsule round \(name) is \(points(capsule)) points across in \(areaText), under \(Canonical.number(Self.touchTarget)); give it a pad of \(Canonical.number(needed)) or more")
                }
                let places = Int(((hi - lo) / snap).rounded())
                if places >= 2, places <= 2000 {
                    let count = wraps ? places : places + 1
                    var ends: [(x: Double, p: CGPoint, outline: [CGPoint])] = []
                    for j in 0..<count {
                        let x = lo + snap * Double(j)
                        if let d = drawn(h, at: x) {
                            let o = DragShape.outline(d)
                            ends.append((x, DragShape.far(o, from: d.pivot), o))
                        }
                    }
                    var nearest: (Double, Double)?
                    for j in ends.indices where j + 1 < ends.count || wraps {
                        let a = ends[j]
                        let b = ends[(j + 1) % ends.count]
                        let d = hypot(a.p.x - b.p.x, a.p.y - b.p.y) * scale
                        if d > 1e-9, d < (nearest?.0 ?? .infinity) { nearest = (d, a.x) }
                    }
                    if let (d, x) = nearest, d < Self.touchTarget {
                        report(.warning, .touch, ap + "/snap", "step \(step): the far end of \(name) rests \(points(d)) points from the next place of the snap at \(v) \(Canonical.number(x)), in \(areaText), under \(Canonical.number(Self.touchTarget)) points")
                    }

                    // The line that reads the value says something different where the handle is drawn differently.
                    if let reads = act["reads"]?.string {
                        var first: [String: (x: Double, outline: [CGPoint])] = [:]
                        search: for e in ends {
                            let kept = (g.varValues, g.state)
                            g.state = [:]
                            g.varValues[v] = .number(e.x)
                            let text = try? g.fill(reads, at: ap + "/reads").shown
                            (g.varValues, g.state) = kept
                            guard let text else { continue }
                            if let was = first[text] {
                                if DragShape.difference(was.outline, e.outline) > 0.05 {
                                    report(.warning, .wording, ap + "/reads", "step \(step): reads says \"\(text)\" for \(name) at \(v) \(Canonical.number(was.x)) and at \(Canonical.number(e.x)), where it is drawn differently, so a person who hears it cannot tell the two places apart")
                                    break search
                                }
                            } else {
                                first[text] = (e.x, e.outline)
                            }
                        }
                    }
                }

                // A miss's selection must not select the handle, and what it selects must not lie under the handle's capsule.
                for (key, _) in act["misses"]?.object?.entries ?? [] where !["tap", "nothing", "short", "place"].contains(key) {
                    let mp = DocumentPath.join(ap, "misses", key)
                    guard let others = try? g.selection(mp).instances.map(\.whole) else { continue }
                    if others.contains(h) {
                        report(.error, .eval, mp, "step \(step): the miss '\(key)' selects \(name), the handle, so a touch on it would be both a drag and a miss")
                        continue
                    }
                    let handleOutline = DragShape.outline(at)
                    let hub = Self.dragDeadRadius + pad
                    for other in others {
                        guard let o = drawn(other, at: x0) else { continue }
                        let polygon = DragShape.outline(o)
                        let overlaps = DragShape.along(handleOutline, spacing: 4).contains {
                            hypot($0.x - pivot.x, $0.y - pivot.y) > hub && DragShape.distance(from: $0, to: polygon) < 2 * pad
                        }
                        if overlaps {
                            report(.warning, .touch, mp, "step \(step): the capsule round \(other) overlaps \(name)'s as the step begins, away from the hub, so a touch there takes hold of one by the rule that the handle wins, and the viewer may not mean it")
                            break
                        }
                    }
                }
            }
        }
        return out
    }
}

// MARK: what a reader finds in a tap or a stroke (section 15.11)

extension ExplainerDocument {
    /// The width in drawing units that a stroke's reading grows a target's bounds by (section 15.3).
    static let strokeReach = 4.0

    /// The tap and stroke acts of the steps, with the paths of their acts. A step's `like` is followed.
    func markActs() -> [(step: String, path: String, act: JSONObject)] {
        var out: [(String, String, JSONObject)] = []
        let steps = root["steps"]?.object
        for name in steps?.keys ?? [] {
            guard let step = steps?[name]?.object else { continue }
            var owner = name
            var act = step["act"]?.object
            if act == nil, let like = step["like"]?.string, let base = steps?[like]?.object?["act"]?.object {
                act = base
                owner = like
            }
            if let act, act["input"] != .string("drag") { out.append((name, DocumentPath.join("/steps", owner, "act"), act)) }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    /// The most samples whose acts are judged: each needs the document resolved for every step the viewer
    /// does, which costs more than the rest of reading it.
    static let markSamples = 3

    /// At most `count` of `items`, the first and the last and the rest evenly between them, in order.
    static func spread<T>(_ items: [T], _ count: Int) -> [T] {
        guard items.count > count, count > 1 else { return items }
        return (0..<count).map { items[$0 * (items.count - 1) / (count - 1)] }
    }

    /// What reading the document's tap and stroke acts finds in some of its samples (section 21): the
    /// findings of `markFindings(problem:)` for each, each reported once.
    func markFindings() -> [DocumentFinding] {
        guard !markActs().isEmpty else { return [] }
        var out: [DocumentFinding] = []
        var seen = Set<String>()
        var probes: [OrderProbe] = []
        for values in Self.spread(samples, Self.markSamples) {
            // One finding for each place, from the first sample that has it: the targets and their sizes differ
            // from sample to sample, and the place is what the author edits.
            let read = markReading(problem: values)
            for f in read.findings where seen.insert(f.code.rawValue + " " + f.path).inserted {
                out.append(f)
            }
            probes += read.orders
        }
        // An `order` selection that is empty for one sample and not for another, under an instruction that reads
        // the same for both: the instruction very likely names pieces that are not there.
        for emptied in probes where emptied.count == 0 {
            guard let named = probes.first(where: { $0.path == emptied.path && $0.index == emptied.index && $0.count > 0 && $0.text == emptied.text }) else { continue }
            let path = DocumentPath.join(emptied.path, "order", String(emptied.index))
            guard seen.insert(DocumentFinding.Code.wording.rawValue + " " + path).inserted else { continue }
            func at(_ v: [String: DocumentValue]) -> String { v.keys.sorted().map { "\($0) = \(v[$0]!)" }.joined(separator: ", ") }
            out.append(DocumentFinding(
                .warning, .wording, path, values: emptied.values,
                "step \(emptied.step): the order names \(emptied.selection), which selects nothing at \(at(emptied.values)), where the instruction says \"\(emptied.text)\" as it does at \(at(named.values)), where it selects \(named.count); give the instruction entry a case that leaves it out"))
        }
        return out
    }

    /// What one sample shows of an act's `order`: how many instances a selection of it selects, and the
    /// instruction the act says, for the reader to compare between samples.
    struct OrderProbe {
        var step: String
        /// The JSON Pointer of the act.
        var path: String
        var index: Int
        var selection: String
        var count: Int
        var text: String
        var values: [String: DocumentValue]
    }

    /// What evaluating the document's tap and stroke acts for one problem finds, each step opened after the
    /// steps before it that the viewer does are done right: a target too small for a finger to take, targets a
    /// tap cannot tell apart, a `need` the targets cannot meet, and a miss that selects a target. A problem
    /// that do it with me cannot be played on gives none, since playing it reports why.
    public func markFindings(problem values: [String: DocumentValue]) -> [DocumentFinding] {
        markReading(problem: values).findings
    }

    /// The findings of `markFindings(problem:)`, and what each act's `order` selects for the problem.
    func markReading(problem values: [String: DocumentValue]) -> (findings: [DocumentFinding], orders: [OrderProbe]) {
        let acts = markActs()
        guard !acts.isEmpty, !findings.hasErrors else { return ([], []) }
        // The narrowest area the document is made for, which a target's size is judged at.
        let area = areaEntries.map(\.min).min().map { Self.area(ratio: $0, longerSide: Self.dragReferenceSide) }
        // Resolving an act turns its `need` into a whole number, which cannot be done for one beyond the range of
        // an integer, so a `need` that is not a number of a size a step could use is left to the play to refuse.
        if let watched = try? resolve(problem: values, area: area) {
            let r = Resolver(self, problem: values, layout: watched.layout, area: area, wording: watched.wording, locale: watched.locale, playback: DocumentPlayback())
            for (_, path, _) in acts where hasExpression(path + "/need") {
                guard let asked = try? r.number(path + "/need", what: "need"), asked.isFinite, abs(asked) < 1e9 else { return ([], []) }
            }
        }
        /// The document resolved with `record`, for the guided parts.
        func resolution(_ record: GuidedRecord) -> DocumentExplainer? {
            try? DocumentExplainer(
                document: self, problem: values, wording: nil, locale: nil, playback: DocumentPlayback(), area: area, guided: record)
        }
        let dragged = Set(dragActs().map(\.step))
        guard let first = resolution(GuidedRecord()) else { return ([], []) }
        let resolved = first.resolved
        let scale = area.map { Double(min($0.width / resolved.size.width, $0.height / resolved.size.height)) }
            ?? Self.dragReferenceSide / Double(max(resolved.size.width, resolved.size.height))
        let areaText = "a drawing area \(Canonical.number(Self.dragReferenceSide)) points on its longer side" + (area == nil ? "" : " at the narrowest shape declared")
        var out: [DocumentFinding] = []
        var orders: [OrderProbe] = []
        let actObjects = Dictionary(acts.map { ($0.path, $0.act) }, uniquingKeysWith: { a, _ in a })
        func report(_ severity: DocumentFinding.Severity, _ code: DocumentFinding.Code, _ path: String, _ message: String) {
            out.append(DocumentFinding(severity, code, path, values: values, message))
        }
        func points(_ n: Double) -> String { Canonical.number((n * 10).rounded() / 10) }
        func list(_ names: [String]) -> String {
            names.prefix(3).joined(separator: ", ") + (names.count > 3 ? ", and \(names.count - 3) more" : "")
        }

        // Each step the viewer does is opened after the steps before it that the viewer does, done right.
        var record = GuidedRecord()
        for (k, step) in resolved.steps.enumerated() where step.act != nil && !dragged.contains(step.name) {
            let before = record
            record.steps[step.name] = StepRecord()
            guard let opened = resolution(record), let act = opened.resolved.steps[k].act else { break }
            record.steps[step.name] = GuidedDocument.rightMarks(act)
            let ap = act.path
            let name = step.name
            let boxes = act.targets.compactMap { t in act.bounds[t].map { (t, $0) } }

            // Size: a target is taken by a tap within its `pad` of it, and by a stroke that runs through it grown by 4,
            // as the camera draws it where the viewer marks (the shot enlarges what it frames).
            let shown = (area.map { Double($0.width / $0.height) } ?? Double(resolved.size.width / resolved.size.height))
            let enlarged = scale * (opened.cameraReport(step: k, at: act.segments.first ?? act.lead, areaRatio: shown).scale ?? 1)
            let grow = act.input == .tap ? act.pad : Self.strokeReach
            let small = boxes.map { (target: $0.0, side: Double(min($0.1.width, $0.1.height))) }.filter { ($0.side + 2 * grow) * enlarged < Self.touchTarget }
            if let least = small.min(by: { $0.side < $1.side }) {
                let across = (least.side + 2 * grow) * enlarged
                let others = small.count > 1 ? " and \(small.count - 1) more" : ""
                if act.input == .tap {
                    let needed = ((Self.touchTarget / enlarged - least.side) / 2).rounded(.up)
                    report(.warning, .touch, ap + "/pad", "step \(name): the target \(least.target)\(others) is \(points(across)) points across with its pad in \(areaText), under \(Canonical.number(Self.touchTarget)); give the act a pad of \(Canonical.number(needed)) or more, or draw it larger")
                } else {
                    report(.warning, .touch, ap + "/targets", "step \(name): the target \(least.target)\(others) is \(points(across)) points across for a stroke to reach in \(areaText), under \(Canonical.number(Self.touchTarget)); draw it larger")
                }
            }

            // Overlap: a tap inside two targets takes the one whose middle is nearer.
            if act.input == .tap {
                var pairs: [(DocumentInstance, DocumentInstance, CGRect)] = []
                for (i, a) in boxes.enumerated() {
                    for b in boxes[(i + 1)...] {
                        let shared = a.1.intersection(b.1)
                        if !shared.isNull, shared.width > 1e-6, shared.height > 1e-6 { pairs.append((a.0, b.0, shared)) }
                    }
                }
                if let first = pairs.first {
                    let more = pairs.count > 1 ? ", and \(pairs.count - 1) more pair\(pairs.count > 2 ? "s" : "") do" : ""
                    report(.warning, .touch, ap + "/targets", "step \(name): the targets \(first.0) and \(first.1) overlap by \(points(Double(first.2.width))) by \(points(Double(first.2.height))) units as the step opens\(more), so a tap where they overlap takes the nearer middle, which the viewer may not mean")
                }
            }

            // Need: the number the act asks for before it is held to the number of targets.
            if hasExpression(ap + "/need") {
                let r = Resolver(self, problem: values, layout: resolved.layout, area: area, wording: resolved.wording, locale: resolved.locale, playback: DocumentPlayback())
                r.guided = before
                if let asked = try? r.number(ap + "/need", what: "need"), asked == asked.rounded(), asked > Double(act.targets.count) {
                    report(.warning, .eval, ap + "/need", "step \(name): need is \(Canonical.number(asked)) and the act has \(act.targets.count) target\(act.targets.count == 1 ? "" : "s"), so the step is done at \(act.targets.count)")
                }
            }

            // Misses: a selection that holds a target is never met by a mark that takes it.
            for miss in act.misses {
                guard let instances = miss.instances else { continue }
                let shared = instances.filter { act.targets.contains($0) }
                if !shared.isEmpty {
                    report(.warning, .eval, DocumentPath.join(ap, "misses", miss.key), "step \(name): the miss '\(miss.key)' selects \(list(shared.map(\.description))), which \(shared.count == 1 ? "is" : "are") also a target, so a mark on \(shared.count == 1 ? "it" : "them") takes the target and never falls under the miss")
                }
            }

            // Order: what each selection of `order` selects, kept for the reader to compare between samples.
            let named = actObjects[ap]?["order"]?.array ?? []
            for (k, group) in act.order.enumerated() where k < named.count {
                orders.append(OrderProbe(step: name, path: ap, index: k, selection: named[k].string ?? "", count: group.count, text: act.instruction.display, values: values))
            }
        }
        return (out, orders)
    }

    /// Whether the document has an expression at `path`.
    private func hasExpression(_ path: String) -> Bool { expressions[path] != nil }
}

// MARK: profiles and colours (EXP-20)

/// A role a document draws with, in the form it is drawn in.
struct DrawnRole: Hashable {
    var base: String
    /// `fill`, `ink` or `soft`.
    var form: String
}

extension DocumentChecker {
    /// The profile the document declares, which defaults to `open`. An unknown one is a `ref`
    /// error, so a player never draws a document under a profile it does not have.
    func checkProfile() {
        guard let v = root["profile"] else {
            profile = ExplainerStyle.profiles[ExplainerStyle.defaultProfile]
            return
        }
        guard case let .string(id) = v else {
            error(.schema, "/profile", "profile is \(v.typeName), not a string")
            return
        }
        if let p = ExplainerStyle.profiles[id] {
            profile = p
        } else {
            let known = ExplainerStyle.profiles.keys.sorted().joined(separator: ", ")
            error(.ref, "/profile", "there is no profile '\(id)'; this reader has \(known)")
        }
    }

    var profileID: String { root["profile"]?.string ?? ExplainerStyle.defaultProfile }

    /// The appearances the document is made for, as an array of unique names from `light` and
    /// `dark` (section 16.6).
    func checkAppearances() {
        guard let v = root["appearances"] else { return }
        guard case let .array(entries) = v, !entries.isEmpty else {
            error(.schema, "/appearances", "appearances is not a non-empty array of light and dark")
            return
        }
        var declared: Set<Appearance> = []
        var sound = true
        for (k, e) in entries.enumerated() {
            let p = "/appearances/\(k)"
            guard case let .string(name) = e else {
                error(.schema, p, "an appearance is \(e.typeName), not light or dark")
                sound = false
                continue
            }
            guard let a = Appearance(rawValue: name) else {
                error(.schema, p, "'\(name)' is not an appearance; the appearances are light and dark")
                sound = false
                continue
            }
            if !declared.insert(a).inserted {
                error(.schema, p, "\(name) is listed more than once")
                sound = false
            }
        }
        if sound { madeFor = declared }
    }

    /// The document's own colours: each gives a value for each appearance the document is made
    /// for, or names one of its profile's suggested colours, and says what tells its marks apart
    /// without colour.
    func checkColours() {
        for (name, v, p) in map(root["colours"], "/colours") {
            if Self.styleRoles.contains(name) {
                error(.schema, p, "'\(name)' is a role of the style; a colour of the document's own has another name")
                continue
            }
            guard let o = object(v, p, known: ["light", "dark", "suggested", "cue"]) else { continue }
            if let cue = string(o, "cue", p), cue.trimmingCharacters(in: .whitespaces).isEmpty {
                warning(.colour, p, "\(name) has no cue. Say what tells its marks apart without colour, such as length, width or place.")
            } else if o["cue"] == nil {
                warning(.colour, p, "\(name) has no cue. Say what tells its marks apart without colour, such as length, width or place.")
            }
            let values = o["light"] != nil || o["dark"] != nil
            if values && o["suggested"] != nil {
                error(.schema, p, "\(name) gives values or a suggested colour, not both")
                continue
            }
            if !values && o["suggested"] == nil {
                error(.schema, p, "\(name) gives a value for each appearance the document is made for, or the name of a suggested colour")
                continue
            }
            if values {
                var read: [String: RGB] = [:]
                for k in ["light", "dark"] {
                    guard let s = string(o, k, p) else {
                        if o[k] == nil, madeFor.contains(Appearance(rawValue: k)!) {
                            error(.schema, p, "\(name) has no \(k) value, and the document is made for \(k)")
                        }
                        continue
                    }
                    if Self.isColour(s), let c = RGB(hexString: s) { read[k] = c } else {
                        error(.schema, DocumentPath.join(p, k), "'\(s)' is not a colour #RRGGBB")
                    }
                }
                if read["light"] != nil || read["dark"] != nil { ownColours[name] = DocumentColour(name: name, light: read["light"], dark: read["dark"]) }
            } else if let s = string(o, "suggested", p), let profile {
                if let l = profile.light.suggested[s], let d = profile.dark.suggested[s] {
                    ownColours[name] = DocumentColour(name: name, light: l, dark: d)
                } else {
                    let offered = profile.light.suggested.keys.sorted()
                    let list = offered.isEmpty ? "offers no suggested colours" : "offers \(offered.joined(separator: ", "))"
                    error(.ref, DocumentPath.join(p, "suggested"), "the profile '\(profileID)' has no suggested colour '\(s)'; it \(list)")
                }
            }
        }
    }

    /// The operations whose colour the document changes (section 16.7), each with a value for
    /// each appearance the document is made for. A profile that fixes the operations has the
    /// request of the person who asked, and each change is reported as a warning, so that whoever
    /// checks the document is told of it; a profile that fixes no colour takes the change as it is.
    func checkOverrides(_ value: JSONValue?) {
        guard let value else { return }
        let base = "/style/overrides"
        // A profile the reader does not have is already an error, and says nothing of what it fixes.
        guard let fixes = profile?.profile else { return }
        let explained = fixes.overrides == .explained
        let changeable = ExplainerOperation.allCases.map(\.rawValue).filter { !explained || fixes.fixed[$0] != nil }
        for (name, v, p) in map(value, base, keys: { _ in true }) {
            guard changeable.contains(name) else {
                let what = explained ? "a colour the \(fixes.id) profile fixes" : "an operation"
                error(.schema, p, "'\(name)' is not \(what); an override changes one of \(changeable.joined(separator: ", "))")
                continue
            }
            guard let o = object(v, p, known: ["light", "dark", "asked"]) else { continue }
            if explained {
                if o["asked"] == nil {
                    error(.schema, p, "the override of \(name) has no 'asked', which it requires: the request of the person who asked for the change")
                } else if let asked = string(o, "asked", p), asked.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    error(.schema, DocumentPath.join(p, "asked"), "asked is empty; it holds the request of the person who asked for the change")
                }
            } else if o["asked"] != nil {
                _ = string(o, "asked", p)
            }
            var read: [String: RGB] = [:]
            for k in ["light", "dark"] {
                guard let s = string(o, k, p) else {
                    if o[k] == nil, madeFor.contains(Appearance(rawValue: k)!) {
                        error(.schema, p, "the override of \(name) has no \(k) value, and the document is made for \(k)")
                    }
                    continue
                }
                if Self.isColour(s), let c = RGB(hexString: s) { read[k] = c } else {
                    error(.schema, DocumentPath.join(p, k), "'\(s)' is not a colour #RRGGBB")
                }
            }
            if read["light"] != nil || read["dark"] != nil { overridden[name] = DocumentColour(name: name, light: read["light"], dark: read["dark"]) }
            guard explained else { continue }
            let meaning = fixes.fixed[name] ?? name
            warning(.override, p, "This explainer changes the colour for \(meaning) (\(name)). \(OperationOverride.reason) An app that plays the explainer may show the standard colour instead.")
        }
    }

    // MARK: what is drawn

    /// The role `s` as drawn in a key that gives `defaultForm`.
    private func drawn(_ s: String, form defaultForm: String, into out: inout Set<DrawnRole>) {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard let base = parts.first, DocumentNames.isName(base) else { return }
        out.insert(DrawnRole(base: base, form: parts.count == 2 ? parts[1] : defaultForm))
    }

    /// The roles the document draws with, by what its elements and actions name and by the roles
    /// the format gives by default (section 9).
    func drawnRoles() -> Set<DrawnRole> {
        var out = Set<DrawnRole>()
        let textDefaults = ["equation": "text", "total": "result", "label": "muted", "note": "muted", "body": "text"]
        for (_, el) in elements {
            let ink = el["ink"]?.string
            switch el["kind"]?.string {
            case "text":
                drawn(ink ?? textDefaults[el["style"]?.string ?? "body"] ?? "text", form: "ink", into: &out)
                for (_, run) in el["runs"]?.object?.entries ?? [] { if let r = run["ink"]?.string { drawn(r, form: "ink", into: &out) } }
            case "line": drawn(ink ?? (el["style"]?.string == "divider" ? "line" : "pencil"), form: "ink", into: &out)
            case "arrow": if let ink { drawn(ink, form: "ink", into: &out) }
            case "outline":
                switch el["style"]?.string ?? "box" {
                case "hint": drawn("muted", form: "ink", into: &out)
                case "target": drawn("result", form: "fill", into: &out)
                default: if let ink { drawn(ink, form: "ink", into: &out) }
                }
            case "shape":
                if let f = el["fill"]?.string { drawn(f, form: "fill", into: &out) }
                if let ink { drawn(ink, form: "ink", into: &out) }
            default: drawn("pencil", form: "ink", into: &out)
            }
        }
        func walk(_ actions: JSONValue?) {
            for (_, a) in actions?.object?.entries ?? [] {
                switch a["do"]?.string {
                case "tint": if let r = a["ink"]?.string { drawn(r, form: "ink", into: &out) }
                case "tag": drawn(a["ink"]?.string ?? "result", form: "ink", into: &out)
                case "cross": drawn("subtract", form: "ink", into: &out)
                case "look":
                    if a["value"] == .string("traded") { drawn("trade", form: "ink", into: &out) }
                    if a["value"] == .string("counted") { drawn("result", form: "ink", into: &out) }
                case "each": walk(a["then"])
                default: break
                }
            }
        }
        for (_, s) in steps {
            walk(s["actions"])
            walk(s["why"]?["actions"])
            if let act = s["act"] {
                if let r = act["ink"]?.string { drawn(r, form: "ink", into: &out) }
                if let r = act["tally"]?.string { drawn(r, form: "ink", into: &out) }
                if case .object = act["then"] { walk(.object(JSONObject([("then", act["then"]!)]))) }
            }
        }
        // A shot's backdrop is drawn in place of the sheet, behind everything (section 10.3).
        for (_, shot) in root["shots"]?.object?.entries ?? [] {
            if let r = shot["backdrop"]?.string { drawn(r, form: "backdrop", into: &out) }
        }
        return out
    }

    /// The value of a role drawn, in one appearance, or nil for a role that is not a colour drawn
    /// on the sheet.
    private func value(_ role: DrawnRole, dark: Bool) -> RGB? {
        let palette = ExplainerStyle.standard.palette(dark: dark)
        if let own = ownColours[role.base] ?? overridden[role.base] { return own.value(dark: dark) }
        switch role.base {
        case "text": return palette.ink
        case "muted": return palette.muted
        case "line": return palette.line
        case "pencil": return palette.pencil
        default:
            guard let op = ExplainerOperation(rawValue: role.base) else { return nil }
            return role.form == "fill" || role.form == "backdrop" ? palette.colors(op).fill : palette.colors(op).ink
        }
    }

    // MARK: what is seen

    /// Reports, as warnings, a colour a person may not see or tell from another: an ink under 3:1
    /// with the sheet or on its own soft form, two colours drawn together under 20 apart with
    /// normal vision or a simulated deficiency, and, in the maths profile, a colour close to an
    /// operation's. The colours judged are the document's own and those it gives an operation in
    /// place of the style's (section 16.7). None stops the document playing.
    func checkColourSeen() {
        // An operation role is not a name a colour of the document's own may have, so the two do not meet.
        let given = ownColours.merging(overridden) { own, _ in own }
        guard !given.isEmpty else { return }
        func pathOf(_ name: String) -> String { DocumentPath.join(overridden[name] != nil ? "/style/overrides" : "/colours", name) }
        let used = drawnRoles()
        let names = given.keys.sorted()
        func appearance(_ dark: Bool) -> String { dark ? "dark" : "light" }
        // The checks are made in each appearance the document is made for, and in no other.
        let checked = [false, true].filter { madeFor.contains($0 ? .dark : .light) }
        // The appearances in which a colour is too faint to see, which its other checks leave out.
        var faint: Set<String> = []
        let tinted = namedInTints()
        for name in names {
            let c = given[name]!
            let path = pathOf(name)
            // A colour drawn only as a fill is held to its distance from the sheet; any other is a stroke
            // or text, held to 3:1 with the sheet, and to 3:1 on its own soft form where a tint puts text in
            // it over that form (EXP-20).
            let forms = used.filter { $0.base == name }.map(\.form)
            // A colour drawn only as a backdrop takes the sheet's place, so it is not held to the sheet.
            if !forms.isEmpty && forms.allSatisfy({ $0 == "backdrop" }) { continue }
            let use: ColourChecks.Use = !forms.isEmpty && forms.allSatisfy { $0 == "fill" || $0 == "backdrop" } ? .fill : tinted.contains(name) ? .tinted : .strokeOrText
            for dark in checked {
                guard let ink = c.value(dark: dark) else { continue }
                let sheet = ExplainerStyle.standard.palette(dark: dark).sheet
                var message: String
                if use == .fill {
                    let w = ColourVision.worst(ink, sheet)
                    guard w.distance < ColourChecks.minimumDistance else { continue }
                    message = "\(name) (\(ink.hex)) is drawn only as a fill, and is close to the \(appearance(dark)) sheet (\(ratio(w.distance)) apart with \(w.seenWith == .normal ? "normal vision" : w.seenWith.description); under 20), so what is drawn in it will be hard to see."
                } else {
                    let k = ColourChecks.contrasts(ink, sheet: sheet, dark: dark)
                    let softFails = use == .tinted && k.soft < ColourChecks.minimumContrast
                    guard k.sheet < ColourChecks.minimumContrast || softFails else { continue }
                    if k.sheet < ColourChecks.minimumContrast {
                        let how = dark ? "very dark" : "very pale"
                        message = "\(name) (\(ink.hex)) is \(how) on the \(appearance(dark)) sheet (\(ratio(k.sheet)):1; thin lines and text need 3:1), so what is drawn in it will be hard to see."
                    } else {
                        message = "text in \(name) (\(ink.hex)) on its own tint is hard to read on the \(appearance(dark)) sheet (\(ratio(k.soft)):1, under 3:1)."
                    }
                }
                faint.insert(name + (dark ? "/dark" : "/light"))
                let refs = used.compactMap { value($0, dark: dark) }.filter { $0 != ink }
                let near = ColourChecks.nearestPassing(to: ink, sheet: sheet, dark: dark, apart: refs, use: use)
                message += near.map { " The nearest colour that is easy to see is \($0.hex)." } ?? " No colour near it shows beside the others in the document; choose another."
                warning(.colour, path, message)
            }
        }

        // Pairs drawn together: each colour of the document's own with every other colour drawn.
        let drawnNames = names.filter { n in used.contains { $0.base == n } }
        // A colour is compared once however many forms of it are drawn (text as ink and as fill is
        // one colour), taking the closest of its forms in each appearance.
        var others: [(label: String, roles: [DrawnRole])] = []
        for r in used.sorted(by: { ($0.base, $0.form) < ($1.base, $1.form) }) where r.form != "soft" && given[r.base] == nil {
            guard value(r, dark: false) != nil else { continue }
            if let i = others.firstIndex(where: { $0.label == r.base }) { others[i].roles.append(r) } else { others.append((r.base, [r])) }
        }
        for (k, name) in drawnNames.enumerated() {
            let path = pathOf(name)
            var candidates: [(label: String, roles: [DrawnRole])] = others
            for later in drawnNames[(k + 1)...] { candidates.append((later, [DrawnRole(base: later, form: "ink")])) }
            for other in candidates {
                var worst: (distance: Double, dark: Bool, seenWith: ColourVision, a: RGB, b: RGB)?
                var compared = 0
                var same = 0
                for dark in checked {
                    if faint.contains(name + (dark ? "/dark" : "/light")) || faint.contains(other.label + (dark ? "/dark" : "/light")) { continue }
                    guard let a = value(DrawnRole(base: name, form: "ink"), dark: dark) else { continue }
                    // One colour has one value in an appearance, whichever form of the other it is compared with.
                    var equal = true
                    var found = false
                    for role in other.roles {
                        guard let b = value(role, dark: dark) else { continue }
                        found = true
                        if a != b { equal = false }
                        let w = ColourVision.worst(a, b)
                        if w.distance < (worst?.distance ?? .infinity) { worst = (w.distance, dark, w.seenWith, a, b) }
                    }
                    if found { compared += 1 }
                    if found, equal { same += 1 }
                }
                // Equal in every appearance checked: one colour with two names, whatever the viewer sees.
                if compared > 0, same == compared {
                    warning(.colour, path, sameColour(name, other.label, given: given))
                    continue
                }
                guard let w = worst, w.distance < ColourChecks.minimumDistance else { continue }
                let measured = "in \(appearance(w.dark)), \(name) \(w.a.hex) and \(other.label) \(w.b.hex) are \(ratio(w.distance)) apart with \(w.seenWith == .normal ? "normal vision" : w.seenWith.description); under 20"
                if w.seenWith == .normal {
                    warning(.colour, path, "\(name) and \(other.label) look alike (\(measured)).")
                } else {
                    warning(.colour, path, "\(name) and \(other.label) may look like one colour to some colour-blind viewers (\(measured)).")
                }
            }
        }

        standInForOperations(ownColours.keys.sorted(), pathOf: pathOf)

        // In the maths profile, a colour near an operation's may be read as that operation.
        guard profileID == "maths" else { return }
        for name in drawnNames {
            let path = pathOf(name)
            // An operation whose colour the document changes no longer has the colour every
            // explainer uses, and an operation is not compared with itself.
            for op in ExplainerOperation.allCases where overridden[op.rawValue] == nil {
                var worst: (distance: Double, dark: Bool, a: RGB, b: RGB)?
                for dark in checked {
                    let palette = ExplainerStyle.standard.palette(dark: dark)
                    guard let a = value(DrawnRole(base: name, form: "ink"), dark: dark) else { continue }
                    for b in [palette.colors(op).ink, palette.colors(op).fill] {
                        let d = ColourVision.normal.distance(a, b)
                        if d < (worst?.distance ?? .infinity) { worst = (d, dark, a, b) }
                    }
                }
                guard let w = worst, w.distance < ColourChecks.minimumDistance else { continue }
                warning(.colour, path, "\(name) (\(w.a.hex)) looks like the colour every maths explainer uses for \(profile?.profile?.fixed[op.rawValue] ?? op.rawValue), so a learner may read it as that (in \(appearance(w.dark)), \(ratio(w.distance)) apart from \(op.rawValue) with normal vision; under 20).")
            }
        }
    }

    private func ratio(_ x: Double) -> String { String(format: "%.1f", x) }

    /// What the format draws an operation's colour for, as far as a message about it needs.
    private static let operationMeaning: [String: String] = [
        "subtract": "taking away", "trade": "trading", "add": "adding", "multiply": "multiplying", "divide": "dividing",
    ]

    /// The message for two names that are one colour in every appearance, which says which of the two the
    /// format also draws: an operation's colour that the document changes, or a colour of the style.
    private func sameColour(_ name: String, _ other: String, given: [String: DocumentColour]) -> String {
        let format = overridden[name] != nil || given[name] == nil ? name : overridden[other] != nil || given[other] == nil ? other : nil
        guard let format else { return "\(name) and \(other) are the same colour under two names. If they mean the same thing, name one of them." }
        let mine = format == name ? other : name
        let draws = ExplainerOperation(rawValue: format) == .subtract ? " for the cross-outs" : ""
        return "\(mine) and \(format) are the same colour under two names. If they mean the same thing, name one of them; \(format) is the one the format draws\(draws)."
    }

    /// The colours named as the ink of a `tint`, which draws text in them over their soft form.
    func namedInTints() -> Set<String> {
        var out = Set<String>()
        for (_, s) in steps {
            eachAction(of: s) { a in
                if a["do"] == .string("tint"), let r = a["ink"]?.string, let base = r.split(separator: ".").first { out.insert(String(base)) }
            }
        }
        return out
    }

    /// Calls `visit` with every action of step `s`, those of an `each`'s `then` and of an `act`'s too.
    func eachAction(of s: JSONObject, _ visit: (JSONObject) -> Void) {
        func walk(_ actions: JSONValue?) {
            for (_, a) in actions?.object?.entries ?? [] {
                if let o = a.object { visit(o) }
                walk(a["then"])
            }
        }
        walk(s["actions"])
        walk(s["why"]?["actions"])
        if case .object = s["act"]?["then"] { walk(s["act"]?["then"]) }
    }

    /// Warns of a step that names one of the document's own colours and also draws an arithmetic operation's
    /// colour that the document does not change, since the colour is then likely to stand for the operation
    /// while its other marks keep the operation's own (section 16.7).
    func standInForOperations(_ own: [String], pathOf: (String) -> String) {
        guard !own.isEmpty else { return }
        let arithmetic = ["subtract", "trade", "add", "multiply", "divide"]
        func base(_ s: String?) -> String? { s?.split(separator: ".").first.map(String.init) }
        for (name, _, _) in map(root["steps"], "/steps") {
            let step = effectiveStep(name)
            var named = Set<String>()
            var drawn = Set<String>()
            func use(_ role: String?) {
                guard let b = base(role) else { return }
                if own.contains(b) { named.insert(b) }
                if arithmetic.contains(b), overridden[b] == nil { drawn.insert(b) }
            }
            eachAction(of: step) { a in
                switch a["do"]?.string {
                case "tint": use(a["ink"]?.string)
                case "tag": use(a["ink"]?.string)
                case "cross": use("subtract")
                case "look": if a["value"] == .string("traded") { use("trade") }
                default: break
                }
            }
            if let act = step["act"] {
                use(act["ink"]?.string)
                use(act["tally"]?.string)
            }
            guard !drawn.isEmpty else { continue }
            let ops = arithmetic.filter { drawn.contains($0) }
            for colour in named.sorted() {
                let what = ops.map { $0 == "subtract" ? "subtract (the cross-outs and the tally)" : $0 }.joined(separator: " and ")
                let first = ops[0]
                let meaning = Self.operationMeaning[first] ?? first
                let fix = profile?.profile?.overrides == .explained
                    ? "name \(first) for it instead"
                    : "change \(first)'s colour under style.overrides and name \(first) instead"
                warning(.colour, pathOf(colour), "\(colour) is named in the step \(name), which also draws \(what) in its standard colour. If \(colour) stands for \(meaning), \(fix), so that every mark of \(meaning) has one colour.")
            }
        }
    }
}

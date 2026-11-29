import Foundation

/// Something a reader found in an explainer document, or found when evaluating it for a
/// problem (EXP-19, section 21 of the format's reference). A document with an error is not
/// played.
public struct DocumentFinding: Equatable, Hashable, Sendable, CustomStringConvertible {
    public enum Severity: String, Sendable { case error, warning }

    public enum Code: String, Sendable, CaseIterable {
        /// Not JSON, not an object, or a duplicate key.
        case json
        /// `format` is missing or is not `chalkscript-explainer`.
        case format
        /// A major version not implemented, or a newer minor version.
        case version
        /// A required capability not implemented, or one used and not required.
        case capability
        /// A missing key, a value of the wrong type, an unknown verb, kind or input, or a name
        /// that does not match its pattern.
        case schema
        /// A key the format does not define.
        case unknown
        /// A reference to a step, action, element, part, shot, layout, entry or `vars` value
        /// that does not exist.
        case ref
        /// A syntax error, unknown name, unknown function, wrong arguments, or a cycle.
        case expr
        /// A placeholder that cannot be filled, a typed numeral, a spoken form that cannot be
        /// derived, or an entry in both `shared` and a wording.
        case wording
        /// An evaluation error for a problem.
        case eval
        /// A problem outside the parameters' ranges.
        case range
        /// A declaration of the areas the document is made for that disagrees with its layouts.
        case areas
        /// A draw order that no layer can keep: an instance outside a group that overlaps, as drawn, a
        /// member its own `z` would put on the other side of it. Always a warning (section 9.6).
        case order
        /// A patch refused.
        case patch
        /// A colour a person may not see, or tell from another colour drawn with it, or no
        /// statement of what tells its marks apart without colour. Always a warning (EXP-20).
        case colour
        /// An instance the camera does not dim lies at an edge of the picture, or is cut by it by a sliver.
        /// Always a warning (EXP-18).
        case camera
        /// An operation's colour changed in a document of the maths profile. Always a warning
        /// (EXP-6).
        case override
        /// A motion a learner may not follow: an error in a profile whose `motion` is `rules`, a
        /// warning in one whose `motion` is `advice` (EXP-11, EXP-18, EXP-20).
        case motion
        /// A handle or a target a learner is to take with a finger that is too narrow to take, or whose
        /// places of rest, or neighbouring targets, are too close together to tell apart. Always a warning
        /// (EXP-18).
        case touch
    }

    public var severity: Severity
    public var code: Code
    /// A JSON Pointer to the value at fault.
    public var path: String
    /// The offset in Unicode code points, from 0, inside an expression or an entry's text.
    public var at: Int?
    /// The problem's values, for a finding made by evaluating the document.
    public var values: [String: DocumentValue]?
    /// The time on the step's clock, for a finding at a moment of a step.
    public var time: Double?
    public var message: String

    public init(
        _ severity: Severity, _ code: Code, _ path: String, at: Int? = nil, values: [String: DocumentValue]? = nil,
        time: Double? = nil, _ message: String
    ) {
        self.severity = severity
        self.code = code
        self.path = path
        self.at = at
        self.values = values
        self.time = time
        self.message = message
    }

    public static func error(_ code: Code, _ path: String, at: Int? = nil, _ message: String) -> DocumentFinding {
        DocumentFinding(.error, code, path, at: at, message)
    }

    public static func warning(_ code: Code, _ path: String, at: Int? = nil, _ message: String) -> DocumentFinding {
        DocumentFinding(.warning, code, path, at: at, message)
    }

    /// The finding on one line, as section 21 writes it:
    /// `error eval /steps/takeTens/actions/cross/target {a: 20, b: 11}: ten[2] is outside ten`.
    public var description: String {
        var s = "\(severity.rawValue) \(code.rawValue) \(path.isEmpty ? "/" : path)"
        if let at { s += " @\(at)" }
        if let values {
            s += " {" + values.keys.sorted().map { "\($0): \(values[$0]!)" }.joined(separator: ", ") + "}"
        }
        if let time { s += " t=\(Canonical.number(time))" }
        return s + ": " + message
    }
}

extension Array where Element == DocumentFinding {
    public var errors: [DocumentFinding] { filter { $0.severity == .error } }
    public var warnings: [DocumentFinding] { filter { $0.severity == .warning } }
    public var hasErrors: Bool { contains { $0.severity == .error } }
}

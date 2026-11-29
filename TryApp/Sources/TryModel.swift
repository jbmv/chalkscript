import ChalkScript
import Foundation
import Observation

/// The document being played and how it is played: the problem, the steps the learner does, the voice.
@MainActor
@Observable
final class TryModel {
    struct Entry: Identifiable {
        let url: URL
        let title: String
        var id: URL { url }
    }

    struct Failure {
        var title: String
        var detail: String
    }

    /// The documents in the app's bundle, which can be played before any file is opened.
    let bundled: [Entry]

    private(set) var title = ""
    private(set) var document: ExplainerDocument?
    /// The document's sample problems; the one watched is `problems[problem]`.
    private(set) var problems: [[String: DocumentValue]] = []
    private(set) var problem = 0
    /// The learner's screen, when the document has a do it with me this player can play.
    private(set) var guided: GuidedPlayer?
    /// The watched steps alone, when it has none.
    private(set) var watched: ExplainerPlayer?
    /// Why only the watched steps are played.
    private(set) var watchedOnly: String?
    /// How many steps of do it with me a learner can do.
    private(set) var doable = 0
    /// Changes whenever a player is made, so that a view is made again for it.
    private(set) var serial = 0
    var failure: Failure?

    /// Which steps the learner does in do it with me (EXP-14). An app with learners chooses by
    /// its own policy; here it is chosen by hand.
    private(set) var learnerSteps = LearnerSteps.every
    var speaks: Bool { didSet { defaults.set(speaks, forKey: Keys.speaks) } }
    var leftHanded: Bool { didSet { defaults.set(leftHanded, forKey: Keys.leftHanded) } }
    var showsContacts: Bool { didSet { defaults.set(showsContacts, forKey: Keys.showsContacts) } }
    /// Whether a progress dot plays its step, which an adult trying the explainer wants and a
    /// learner's screen does not have (EXP-8).
    var dotsJump: Bool { didSet { defaults.set(dotsJump, forKey: Keys.dotsJump) } }
    /// The largest contact the drawing follows, in points (`TouchRules.fingertip`).
    var fingertip: Double { didSet { defaults.set(fingertip, forKey: Keys.fingertip) } }
    static let fingertipRange = 30.0...200.0
    /// The last contacts on the drawing, newest first, shown while `showsContacts`.
    private(set) var contacts: [TouchContact] = []

    /// Whether the learner's screen carries the player's state for a UI test to read; a launch
    /// argument sets it.
    let debugState = UserDefaults.standard.bool(forKey: "TryDebugState")

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let speaks = "TrySpeakLines"
        static let leftHanded = "TryLeftHanded"
        static let showsContacts = "TryShowContacts"
        static let dotsJump = "TryDotsJump"
        static let fingertip = "TryFingertip"
        /// Launch arguments: a bundled document to open, the part to start at, and the visit that fading is at.
        static let open = "TryOpen"
        static let part = "TryPart"
        static let fading = "TryFading"
        static let problem = "TryProblem"
    }

    init() {
        defaults.register(defaults: [Keys.speaks: true, Keys.dotsJump: true, Keys.fingertip: TouchRules().fingertip])
        speaks = defaults.bool(forKey: Keys.speaks)
        leftHanded = defaults.bool(forKey: Keys.leftHanded)
        showsContacts = defaults.bool(forKey: Keys.showsContacts)
        dotsJump = defaults.bool(forKey: Keys.dotsJump)
        fingertip = min(max(defaults.double(forKey: Keys.fingertip), Self.fingertipRange.lowerBound), Self.fingertipRange.upperBound)
        let urls = Bundle.main.urls(forResourcesWithExtension: "explainer", subdirectory: nil) ?? []
        let examples = Bundle.main.urls(forResourcesWithExtension: "explainer", subdirectory: "examples") ?? []
        bundled = (urls + examples).compactMap { url in
            guard let doc = ExplainerDocument.read(contentsOf: url).document else { return nil }
            return Entry(url: url, title: doc.title.isEmpty ? url.deletingPathExtension().lastPathComponent : doc.title)
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }

        if let name = defaults.string(forKey: Keys.open), let entry = bundled.first(where: { $0.url.deletingPathExtension().lastPathComponent == name }) {
            let visit = defaults.integer(forKey: Keys.fading)
            if visit > 0 { learnerSteps = .fading(visit: visit) }
            open(entry.url, problem: defaults.integer(forKey: Keys.problem), startAt: defaults.string(forKey: Keys.part).flatMap(GuidedPart.init(rawValue:)) ?? .watch)
        }
    }

    var playing: Bool { guided != nil || watched != nil }

    /// Reads the document at `url` and plays it from its watched part, or says why it cannot be.
    func open(_ url: URL, problem: Int = 0, startAt part: GuidedPart = .watch) {
        // A file chosen in the Files app is outside the app's own folders.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let reading = ExplainerDocument.read(contentsOf: url)
        let name = url.deletingPathExtension().lastPathComponent
        guard let doc = reading.document, reading.conforms else {
            let errors = reading.findings.filter { $0.severity == .error }.prefix(3).map(\.message)
            failure = Failure(
                title: "\(name) cannot be played",
                detail: errors.isEmpty ? "The file could not be read as an explainer document." : errors.joined(separator: "\n"))
            return
        }
        close()
        document = doc
        title = doc.title.isEmpty ? name : doc.title
        problems = doc.samples
        self.problem = problems.indices.contains(problem) ? problem : 0
        rebuild(startAt: part)
    }

    func close() {
        guided?.stop()
        watched?.stop()
        guided = nil
        watched = nil
        document = nil
        watchedOnly = nil
        contacts = []
    }

    /// Plays do it with me from its start, with the learner doing the steps `steps` chooses.
    func setLearnerSteps(_ steps: LearnerSteps) {
        guard steps != learnerSteps else { return }
        learnerSteps = steps
        rebuild(startAt: .doWithMe)
    }

    /// The choice as the options show it: a fading visit is never more than the steps a learner
    /// can do, since a later visit is the same.
    var shownLearnerSteps: LearnerSteps {
        guard case let .fading(visit) = learnerSteps else { return learnerSteps }
        return .fading(visit: min(visit, max(1, doable)))
    }

    /// What the choice means for the problem played, for the options.
    var learnerStepsNote: String {
        let every = "the learner does every step a learner can do; this problem has \(doable)."
        let change = "Changing this starts Do it with me again."
        guard case let .fading(visit) = shownLearnerSteps else {
            return "T\(every.dropFirst()) Fading is for a player that counts a learner's visits. \(change)"
        }
        guard visit < doable else { return "At visit \(visit) of a player that fades, \(every) \(change)" }
        let last = visit == 1 ? "only the last" : "the last \(visit)"
        return "At visit \(visit) of a player that fades, the learner does \(last) of the \(doable) steps a learner can do, and watches the others. \(change)"
    }

    func setProblem(_ index: Int) {
        guard problems.indices.contains(index), index != problem else { return }
        problem = index
        rebuild(startAt: .watch)
    }

    /// Plays the explainer again from the start of `part`.
    func start(at part: GuidedPart) { rebuild(startAt: part) }

    var touchRules: TouchRules { TouchRules(fingertip: fingertip) }

    func note(_ contact: TouchContact) {
        guard showsContacts else { return }
        contacts = Array(([contact] + contacts).prefix(3))
    }

    /// A problem as a row of a list shows it: its values in the document's order.
    func describe(_ problem: [String: DocumentValue]) -> String {
        let names = document?.parameterNames ?? problem.keys.sorted()
        return names.compactMap { name in problem[name].map { "\(name) \($0)" } }.joined(separator: ", ")
    }

    /// Makes the player again for the document, the problem and the steps the learner does.
    private func rebuild(startAt part: GuidedPart) {
        guard let doc = document else { return }
        guided?.stop()
        watched?.stop()
        guided = nil
        watched = nil
        watchedOnly = nil
        doable = 0
        defer { serial += 1 }
        let values = problems.indices.contains(problem) ? problems[problem] : [:]
        let hasAct = doc.json["steps"]?.object?.entries.contains { $0.value["act"] != nil } ?? false
        if hasAct {
            do {
                let lesson = try GuidedDocument.lesson(document: doc, watching: values)
                doable = lesson.doWithMe.guidedSteps.filter(\.doable).count
                if doable > 0 {
                    let player = GuidedPlayer(
                        lesson: lesson, voice: voice(for: lesson.watch.explainer.resolved.locale), labels: .tryApp, learnerSteps: learnerSteps)
                    if part != .watch { player.jump(to: part) }
                    guided = player
                    return
                }
                watchedOnly = "None of the steps a learner can do is among this problem's steps."
            } catch {
                watchedOnly = "Do it with me cannot be played for this problem: " + error.findings.prefix(2).map(\.message).joined(separator: "; ")
            }
        } else {
            watchedOnly = "This document has no step for a learner to do."
        }
        do {
            let explainer = try DocumentExplainer(document: doc, problem: values)
            watched = ExplainerPlayer(explainer: explainer, voice: voice(for: explainer.resolved.locale))
        } catch {
            document = nil
            failure = Failure(title: "\(title) cannot be played", detail: error.findings.prefix(3).map(\.message).joined(separator: "\n"))
        }
    }

    private func voice(for locale: String) -> any ExplainerVoice {
        speaks ? SystemVoice(locale: locale) : EstimatedVoice()
    }

    /// Makes the player again with the voice chosen, at the part it was playing.
    func voiceChanged() {
        rebuild(startAt: guided?.part ?? .watch)
    }
}

extension GuidedLabels {
    /// The learner's controls as this app names them.
    static let tryApp = GuidedLabels(
        watch: "Watch", start: "Start", next: "Next", doWithMe: "Do it with me", whatIf: "What if?", tryOne: "Try one",
        watchAgain: "Watch again", again: "Again", showMe: "Show me", why: "Why?", gotIt: "Got it",
        orShowMe: Line(key: "try.orShowMe", display: "Or tap Show me.", spoken: "Or tap Show me."),
        progress: { "Step \($0) of \($1)" }, tally: { "\($0) of \($1)" })
}

extension ExplainerLabels {
    static let tryApp = ExplainerLabels(
        watch: "Watch", next: "Next", watchAgain: "Watch again", again: "Again", progress: { "Step \($0) of \($1)" })
}

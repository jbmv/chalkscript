#if os(macOS)
import ChalkScript
import ChalkScriptMCP
import CoreGraphics
import Foundation
import Observation

/// The state of ChalkScript Studio: the open project folder and its documents, the document
/// shown and the problem, wording and playback it is shown with, and the player that plays it.
/// The app draws it, and the helper protocol reads and edits it (`respond(to:params:client:)`).
///
/// Every document is saved as soon as it changes, so the files are what an agent reads.
@MainActor
@Observable
public final class StudioModel {
    public static let app = Implementation(name: "ChalkScript Studio", version: "0.1.0")

    /// The project folder, or nil when none is open.
    public private(set) var folder: URL?
    public private(set) var documents: [StudioDocument] = []
    public private(set) var selectedName: String?
    /// The wording and locale chosen; nil, or one the shown document lacks, takes the document's
    /// suggestion and its source locale.
    public private(set) var wording: String?
    public private(set) var locale: String?
    public private(set) var control: DocumentPlayback.Control = .paced
    /// What the shown document is previewed at: nothing, so that it is played in the pane's own
    /// area, or a ratio. A preview changes nothing in the document.
    public private(set) var preview: PreviewChoice = .none
    /// What a document is previewed at when it is first shown. The studio's window sets it to
    /// the Square preset, so that the bounds of the drawing are always seen.
    public var defaultPreview: PreviewChoice = .none
    /// The player of the shown document, or nil when it cannot be played (`refusal` says why).
    public private(set) var player: ExplainerPlayer?
    /// Changes whenever `player` is replaced, so that a view can start again with the new one.
    public private(set) var playerSerial = 0
    /// The part of the learner's version chosen for the preview (EXP-14). It is the window's and
    /// is saved to no document; another document is first shown in its watched part.
    public private(set) var part: PreviewPart = .watch
    /// Which visit do it with me is previewed as, from 1: it stands in for the count an app keeps
    /// of how many times the learner has done the explainer, by which support fades backward
    /// (EXP-14). On visit n the learner does the last n of the steps a learner can do. It is the
    /// window's, kept from one document to the next and saved to none.
    public private(set) var visit = 1
    /// The player of the shown document's do it with me, while that part is chosen and the
    /// document can play it; the window then shows it in place of `player`'s view.
    public private(set) var guided: GuidedPlayer?
    /// Why the shown document's do it with me cannot be played, or nil when it can.
    public private(set) var guidedUnavailable: PartUnavailable?
    /// The names of the steps of the shown problem that a learner can do, in order.
    public private(set) var doableSteps: [String] = []
    /// Why the shown document cannot be played for its problem.
    public private(set) var refusal: [DocumentFinding] = []
    /// The last call the helper made, in a few words, for the window's status line.
    public private(set) var activity: String?
    /// The socket the studio answers the helper on, or why it could not listen.
    public private(set) var listening: String?
    public private(set) var listenFailure: String?
    public let guide: AuthoringGuide
    /// Each accepted patch is registered here as one step.
    public var undoManager: UndoManager?

    @ObservationIgnored private var problems: [String: [String: DocumentValue]] = [:]
    /// What Undo's steps know each document by, under the document's present name. A document
    /// has one from its first step.
    @ObservationIgnored private var identities: [String: DocumentIdentity] = [:]
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var listener: StudioListener?
    @ObservationIgnored private let drivesPlayer: Bool

    /// - Parameter drivesPlayer: false makes a player whose clock moves only when it is advanced,
    ///   for tests.
    public init(guide: AuthoringGuide, drivesPlayer: Bool = true) {
        self.guide = guide
        self.drivesPlayer = drivesPlayer
    }

    /// Whether the window speaks each line as its step plays. Off, it plays with the stand-in.
    public private(set) var speaksLines = false
    /// Makes the voice that speaks, for the locale the document is played in. The app gives it;
    /// without one the window plays with the stand-in whatever `speaksLines` says.
    @ObservationIgnored public var speakingVoice: (@MainActor (_ locale: String) -> any ExplainerVoice)?

    /// Turns spoken lines on or off and plays the step shown again, so that the change is heard
    /// at once. It changes the window's voice only: nothing the helper protocol answers reads it.
    public func setSpeaksLines(_ on: Bool) {
        guard on != speaksLines else { return }
        speaksLines = on
        rebuild(keepStep: true)
    }

    /// Whether the window shows each step as Reduce Motion shows it, whatever the Mac's setting
    /// is (EXP-11). The window's view adds the Mac's own setting, which is not held here.
    public private(set) var reduceMotion = false

    /// Shows the still pictures, or plays motion again, on the player shown: a step that is
    /// playing shows its finished picture at once, and nothing is played again. It changes the
    /// window only: `step.show` gives what Reduce Motion shows when it is asked to.
    public func setReduceMotion(_ on: Bool) {
        reduceMotion = on
        player?.reduceMotion = on
        guided?.reduceMotion = on
    }

    /// The voice the window plays with. The stand-in says nothing and takes the time a line
    /// would take to say, so that `wait: "voice"` holds and a step lasts as it would spoken.
    func makeVoice(locale: String) -> any ExplainerVoice {
        if speaksLines, let speakingVoice { return speakingVoice(locale) }
        return EstimatedVoice()
    }

    /// The voice do it with me is played with. The learner's player says an instruction, a miss
    /// and the line of try one while no motion plays, when its clock stands still and the
    /// stand-in that keeps time by that clock would never finish the line; so its stand-in keeps
    /// time by itself. A player whose clock is advanced by hand, as a test's is, has the
    /// stand-in that the clock moves.
    func makeGuidedVoice(locale: String) -> any ExplainerVoice {
        if speaksLines, let speakingVoice { return speakingVoice(locale) }
        return drivesPlayer ? TimedVoice() : EstimatedVoice()
    }

    // MARK: the project

    /// Opens a project folder and watches it for changes made by other programs.
    public func open(folder url: URL, watch: Bool = true) {
        watcher?.stop()
        watcher = nil
        forgetAllSteps()
        folder = url
        documents = []
        selectedName = nil
        reload()
        if watch {
            watcher = FolderWatcher(folder: url.resolvingSymlinksInPath()) { [weak self] in self?.reload() }
        }
    }

    public func close() {
        watcher?.stop()
        watcher = nil
        forgetAllSteps()
        player?.stop()
        folder = nil
        documents = []
        selectedName = nil
        rebuild(keepStep: false)
    }

    /// Reads the folder again: documents added, removed or changed on disk.
    public func reload() {
        guard let folder else { return }
        var next: [StudioDocument] = []
        var shownChanged = false
        for (name, url) in ProjectFolder.scan(folder) {
            guard let data = try? Data(contentsOf: url) else { continue }
            if let old = documents.first(where: { $0.name == name }), old.data == data, old.url == url {
                next.append(old)
                continue
            }
            next.append(StudioDocument(name: name, url: url, data: data))
            if name == selectedName { shownChanged = true }
        }
        documents = next
        if selectedName == nil || !next.contains(where: { $0.name == selectedName }) {
            selectedName = next.first?.name
            shownChanged = true
        }
        if shownChanged { rebuild(keepStep: true) }
    }

    public func document(named name: String) -> StudioDocument? { documents.first { $0.name == name } }

    public var selected: StudioDocument? { selectedName.flatMap(document(named:)) }

    // MARK: what is shown

    public func select(_ name: String?) {
        guard name != selectedName else { return }
        selectedName = name
        preview = defaultPreview
        part = .watch
        rebuild(keepStep: false)
    }

    // MARK: do it with me

    /// Previews `part` of the shown document from its start. Do it with me is played by
    /// `guided` on the problem shown, paced, whatever the playback chosen; when the document
    /// cannot play it, the choice is kept and the watched part is shown (`guidedUnavailable`).
    public func setPart(_ part: PreviewPart) {
        guard part != self.part else { return }
        self.part = part
        rebuild(keepStep: false)
    }

    /// Previews do it with me as the learner's visit `visit`, from 1, and starts the part again.
    public func setVisit(_ visit: Int) {
        let visit = max(1, visit)
        guard visit != self.visit else { return }
        self.visit = visit
        if part == .doWithMe { rebuild(keepStep: false) }
    }

    /// The visit previewed, which is never more than the steps a learner can do: on a later
    /// visit the learner does the same steps, all of them.
    public var shownVisit: Int { min(visit, max(1, doableSteps.count)) }

    /// The steps the learner does on the visit previewed: the last `shownVisit` of `doableSteps`.
    public var learnerSteps: [String] { Array(doableSteps.suffix(shownVisit)) }

    public func setWording(_ name: String?) {
        wording = name
        rebuild(keepStep: true)
    }

    public func setLocale(_ tag: String?) {
        locale = tag
        rebuild(keepStep: true)
    }

    public func setControl(_ value: DocumentPlayback.Control) {
        control = value
        rebuild(keepStep: true)
    }

    /// Previews the shown document at `choice`; a ratio that is not a positive number is ignored.
    public func setPreview(_ choice: PreviewChoice) {
        if case let .ratio(r) = choice, !(r > 0 && r.isFinite) { return }
        preview = choice
        rebuild(keepStep: true)
    }

    /// The problem the shown document is played with: the one chosen if it is still within the
    /// parameters, otherwise its first sample.
    public func problem(for name: String) -> [String: DocumentValue] {
        guard let doc = document(named: name)?.document else { return [:] }
        if let p = problems[name], doc.check(problem: p).isEmpty { return p }
        return doc.samples.first ?? [:]
    }

    /// The problem the shown document is played with; empty when no document is shown. It is
    /// read from the model's own selection, so it is the played problem as soon as
    /// `playerSerial` changes, whatever document a view was last given.
    public var shownProblem: [String: DocumentValue] { selectedName.map { problem(for: $0) } ?? [:] }

    /// Plays the document with `values`, if they are within its parameters; otherwise returns
    /// why not and changes nothing.
    @discardableResult
    public func setProblem(_ values: [String: DocumentValue], for name: String) -> [DocumentFinding] {
        guard let doc = document(named: name)?.document else { return [] }
        let outside = doc.check(problem: values)
        guard outside.isEmpty else { return outside }
        problems[name] = values
        if name == selectedName { rebuild(keepStep: true) }
        return []
    }

    /// The shown document's explainer as the player has it, at the shape it is shown at.
    var shaped: ShapedExplainer? { player?.explainer as? ShapedExplainer }

    /// The wording the shown document is played in.
    public var playedWording: String? { shaped?.shown.resolved.wording }

    /// The names of the steps the shown document has for its problem.
    public var stepNames: [String] { shaped?.shown.resolved.stepNames ?? [] }

    // MARK: previews and layouts

    /// The shapes the shown document is made for, each as a preview (EXP-17).
    public var previewItems: [PreviewItem] {
        guard let doc = selected?.document else { return [] }
        return Shapes.previews(doc)
    }

    /// The ratio of the area the shown document is laid out for, once the window has given it one.
    public var shownRatio: Double? { shaped?.shown.areaUse.flatMap { Shapes.ratio($0.used) } }

    /// The layout the shown document is drawn in.
    public var shownLayout: String? { shaped?.shown.resolved.layout }

    /// What the status line says of the drawing area: the layout in use, the area shown, and,
    /// when that area is not one the document is made for, so, with the ratio it is drawn at
    /// instead. Nil when nothing is played.
    public var areaStatus: String? {
        guard let s = shaped else { return nil }
        let layout = "Layout \(s.shown.resolved.layout)"
        guard let use = s.shown.areaUse, let given = Shapes.ratio(use.given), let used = Shapes.ratio(use.used) else { return layout }
        if !Shapes.fills(use) {
            let shape = (s.ratio == nil ? "pane " : "") + Shapes.text(given)
            return "\(layout) · \(shape) is not a shape the document is made for; drawn at \(Shapes.text(used))"
        }
        guard let r = s.ratio else { return "\(layout) · pane \(Shapes.text(given))" }
        let title = Preset.allCases.first { abs($0.nominal - r) < 1e-9 }?.title ?? previewItems.first { abs($0.ratio - r) < 1e-9 }?.title
        return "\(layout) · previewing " + (title.map { "\($0) at \(Shapes.text(r))" } ?? Shapes.text(r))
    }

    /// The presets the shown document is made for (EXP-17).
    public var madeFor: Set<Preset> { selected?.document.map(Shapes.madeFor) ?? [] }

    /// Makes the shown document made for `preset`, or no longer so, as one patch of `areas`
    /// through the patch engine, so that it is checked, saved and one step of Undo. Returns why
    /// the patch was refused, or nothing.
    @discardableResult
    public func setMadeFor(_ preset: Preset, _ on: Bool) -> [DocumentFinding] {
        guard let shown = selected, let doc = shown.document else { return [] }
        var presets = Shapes.madeFor(doc)
        if on { presets.insert(preset) } else { presets.remove(preset) }
        guard let ops = Shapes.ops(doc, madeFor: presets) else { return [] }
        return apply(ops, to: shown.name, base: doc.shortHash, actionName: on ? "Made for \(preset.title)" : "Not made for \(preset.title)")
    }

    // MARK: appearances

    /// The appearance the window previews the player in (EXP-17), which the window sets. It is the
    /// window's, not the document's, and is the appearance of a picture an agent asks for without
    /// naming one.
    public var previewAppearance: Appearance = .light

    /// The appearances the shown document is made for (EXP-20): both for one that declares none.
    public var madeForAppearances: Set<Appearance> { selected?.document?.appearances ?? Appearance.both }

    /// What the last tick of an appearance added to a document, or where the copy last opened
    /// from outside the project came from, and the document as it then was.
    private var added: (name: String, hash: String, text: String)?

    /// What the status line says after a tick wrote values for colours that had none, or after a
    /// document from outside the project was opened as a copy, until the document changes again
    /// or another is shown.
    public var notice: String? {
        guard let added, let shown = selected, shown.name == added.name, shown.hash == added.hash else { return nil }
        return added.text
    }

    /// What the status line says when the preview is of an appearance the shown document is not
    /// made for: that it is drawn, as a player draws it, in the one it is made for. Nil otherwise.
    public var appearanceStatus: String? {
        guard player != nil, let doc = selected?.document else { return nil }
        let use = Appearance.use(asked: previewAppearance, madeFor: doc.appearances)
        guard use.differs else { return nil }
        let (asked, used) = (use.asked.title, use.used.title.lowercased())
        return "Previewing \(asked); the explainer is made for \(used) only, so it is drawn \(used)."
    }

    /// Makes the shown document made for `appearance`, or no longer so, as one patch through the
    /// patch engine, so that it is checked, saved and one step of Undo. Making it so writes, in
    /// the same patch, a value for each colour of the document's own that has none in that
    /// appearance, which `notice` then names. The last appearance a document is made for stays.
    /// Returns why the patch was refused, or nothing.
    @discardableResult
    public func setMadeFor(_ appearance: Appearance, _ on: Bool) -> [DocumentFinding] {
        guard let shown = selected, let doc = shown.document else { return [] }
        var appearances = doc.appearances
        if on { appearances.insert(appearance) } else { appearances.remove(appearance) }
        guard let change = AppearanceTicks.change(doc, madeFor: appearances) else { return [] }
        let result = doc.patch(base: doc.shortHash, ops: change.ops)
        guard result.applied else { return result.findings }
        do {
            try replace(shown.name, with: AppearanceTicks.placed(result.document.json),
                        actionName: on ? "Made for \(appearance.title)" : "Not made for \(appearance.title)")
        } catch {
            return [.error(.patch, "", error.message)]
        }
        if !change.added.isEmpty, let hash = selected?.hash {
            var text = change.added.map { "\($0.appearance.rawValue) values for \(AppearanceTicks.list($0.colours))" }.joined(separator: " and ")
            text = "Added " + text
            if let first = change.added.first, change.added.count == 1, first.appearance != previewAppearance {
                text += "; preview \(first.appearance.title) to see them"
            }
            added = (shown.name, hash, text + ".")
        }
        return []
    }

    // MARK: an operation's colour changed

    /// What the window says of one operation whose colour the shown document changes (EXP-6).
    public struct OverrideNotice: Equatable, Identifiable, Sendable {
        public let operation: ExplainerOperation
        /// What the operation's colour means, such as "taking away".
        public let meaning: String
        /// That the document changes the colour, naming the operation by what it means.
        public let title: String
        /// Why an operation's colour is normally fixed.
        public let reason: String
        /// The request the document records, or nil when it records none.
        public let asked: String?
        public var id: String { operation.rawValue }
    }

    /// The label of the control that removes an override, and the name of its step of Undo.
    public static let standardColourTitle = "Use the Standard Colour"

    /// A notice for each operation whose colour the shown document changes, in the operations'
    /// order. The notices inform: nothing waits on them.
    public var overrideNotices: [OverrideNotice] {
        // A document of the open profile changes a colour with no ceremony, so it has no notice (EXP-6).
        guard let document = selected?.document, document.explainsOverrides, !document.overrides.isEmpty else { return [] }
        let overrides = document.overrides
        return ExplainerOperation.allCases.compactMap { op in
            overrides[op].map {
                let asked = $0.asked.trimmingCharacters(in: .whitespacesAndNewlines)
                return OverrideNotice(
                    operation: op, meaning: $0.meaning, title: "This explainer changes the colour for \($0.meaning).",
                    reason: OperationOverride.reason, asked: asked.isEmpty ? nil : asked)
            }
        }
    }

    /// Removes the shown document's override of `operation`, so that it is drawn in the standard
    /// colour again, as one patch through the patch engine: checked, saved and one step of Undo.
    /// An `overrides` left empty is removed with it, and a `style` left empty after that. Returns
    /// why the patch was refused, or nothing.
    @discardableResult
    public func useStandardColour(for operation: ExplainerOperation) -> [DocumentFinding] {
        guard let shown = selected, let doc = shown.document,
            let style = doc.json["style"]?.object, let overrides = style["overrides"]?.object, overrides[operation.rawValue] != nil
        else { return [] }
        let path = overrides.keys.count > 1 ? "/style/overrides/\(operation.rawValue)" : style.keys.count > 1 ? "/style/overrides" : "/style"
        let op = DocJSON.object(DocObject([("op", .string("remove")), ("path", .string(path))]))
        return apply([op], to: shown.name, base: doc.shortHash, actionName: Self.standardColourTitle)
    }

    private func apply(_ ops: [DocJSON], to name: String, base: String, actionName: String) -> [DocumentFinding] {
        do {
            let result = try patch(name, base: base, ops: ops, actionName: actionName)
            return result.applied ? [] : result.findings
        } catch {
            return [.error(.patch, "", error.message)]
        }
    }

    var effectiveWording: String? {
        guard let w = wording, let doc = selected?.document, doc.wordings.contains(w) else { return nil }
        return w
    }

    var effectiveLocale: String? {
        guard let l = locale, let doc = selected?.document, doc.locales.contains(l) else { return nil }
        return l
    }

    /// Makes the player again for the shown document, laid out for the same drawing area. With
    /// `keepStep`, the step the old player was on is played again if the problem still has it,
    /// so that an edit is seen at once.
    func rebuild(keepStep: Bool) {
        let old = player
        let area = old?.drawingArea
        var stepName: String?
        if keepStep, let old, let k = old.currentStep, let e = (old.explainer as? ShapedExplainer)?.shown, e.resolved.steps.indices.contains(k) {
            stepName = e.resolved.steps[k].name
        }
        old?.stop()
        player = nil
        refusal = []
        let oldGuided = guided
        let guidedArea = oldGuided?.drawingArea
        var guidedStep: String?
        if keepStep, let g = oldGuided, g.part == .doWithMe, let k = g.currentStep, g.steps.indices.contains(k) { guidedStep = g.steps[k].id }
        oldGuided?.stop()
        guided = nil
        guidedUnavailable = nil
        doableSteps = []
        defer { playerSerial += 1 }
        guard let shown = selected else { return }
        guard let doc = shown.document else {
            refusal = shown.findings.errors
            return
        }
        do {
            let e = try DocumentExplainer(
                document: doc, problem: problem(for: shown.name), wording: effectiveWording, locale: effectiveLocale,
                playback: DocumentPlayback(control: control))
            var ratio: Double?
            if case let .ratio(r) = preview { ratio = r }
            let p = ExplainerPlayer(explainer: ShapedExplainer(e, ratio: ratio), voice: makeVoice(locale: e.resolved.locale),
                reduceMotion: reduceMotion, drivesItself: drivesPlayer)
            if let area { p.layOut(for: area) }
            player = p
            let lesson = guidedDocument(doc, problem: e.problem)
            if part == .doWithMe, let lesson {
                let shaped = ShapedGuided(lesson, ratio: ratio)
                let g = GuidedPlayer(
                    lesson: GuidedLesson(watch: shaped, doWithMe: shaped, tryOne: shaped), voice: makeGuidedVoice(locale: e.resolved.locale),
                    labels: .studio, fading: visit, reduceMotion: reduceMotion, drivesItself: drivesPlayer)
                if let guidedArea { g.layOut(for: guidedArea) }
                g.jump(to: .doWithMe)
                if let guidedStep, let k = g.steps.firstIndex(where: { $0.id == guidedStep }) { g.jump(toStep: k) }
                guided = g
            } else if let stepName, let k = e.resolved.stepNames.firstIndex(of: stepName) {
                p.show(step: k)
            }
        } catch {
            refusal = error.findings
        }
    }

    /// The shown document's do it with me on `problem`, in the wording and language chosen and
    /// paced, since the skippable playback plays only the watched part; nil, with
    /// `guidedUnavailable` saying why, when the document has none or cannot play it. It also sets
    /// `doableSteps`.
    private func guidedDocument(_ doc: ExplainerDocument, problem: [String: DocumentValue]) -> GuidedDocument? {
        let acts = doc.json["steps"]?.object?.entries.contains { $0.value["act"] != nil } ?? false
        guard acts else {
            guidedUnavailable = PartUnavailable(
                reason: "No act",
                detail: "Do it with me is played from the steps that have an act, which says what the learner does on the step. "
                    + "This explainer has none, so only its watched part can be played. Ask Claude to add one.")
            return nil
        }
        do {
            let lesson = try GuidedDocument(document: doc, problem: problem, wording: effectiveWording, locale: effectiveLocale)
            doableSteps = lesson.guidedSteps.filter(\.doable).map(\.id)
            guard !doableSteps.isEmpty else {
                guidedUnavailable = PartUnavailable(
                    reason: "None for this problem",
                    detail: "None of the steps that have an act is among this problem's steps, so do it with me has nothing for the learner to do. "
                        + "Choose another problem.")
                return nil
            }
            return lesson
        } catch {
            guidedUnavailable = PartUnavailable(
                reason: "Cannot be played",
                detail: "Do it with me cannot be played for this problem: " + error.findings.prefix(3).map(\.message).joined(separator: "; ") + ".")
            return nil
        }
    }

    // MARK: edits

    /// Applies a patch to a document and saves it (section 6.4 of the helper protocol). An
    /// accepted patch is shown at once and is one step of `undoManager`.
    func patch(_ name: String, base: String, ops: [DocJSON], actionName: String = "Edit by Agent") throws(MethodError) -> PatchResult {
        let shown = try existing(name)
        guard let doc = shown.document else { throw MethodError.unreadable(shown) }
        let result = doc.patch(base: base, ops: ops)
        guard result.applied else { return result }
        try replace(name, with: result.document.json, actionName: actionName)
        return result
    }

    /// Writes `json` as the document's file and reads it again, registering the change with the
    /// undo manager under `actionName`.
    func replace(_ name: String, with json: DocJSON, actionName: String) throws(MethodError) {
        let shown = try existing(name)
        let before = shown.document?.json
        let data = Data(DocumentText.format(json).utf8)
        do {
            try data.write(to: shown.url, options: .atomic)
        } catch {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio could not save \(name): \(error.localizedDescription)")
        }
        if let i = documents.firstIndex(where: { $0.name == name }) {
            documents[i] = StudioDocument(name: name, url: shown.url, data: data)
        }
        if let before, let undoManager {
            let identity = identities[name] ?? DocumentIdentity()
            identities[name] = identity
            let renames = identity.renames
            undoManager.beginUndoGrouping()
            undoManager.registerUndo(withTarget: identity) { [weak self] identity in
                MainActor.assumeIsolated { self?.restore(identity, to: before, renames: renames, actionName: actionName) }
            }
            undoManager.setActionName(actionName)
            undoManager.endUndoGrouping()
        }
        if selectedName == name {
            rebuild(keepStep: true)
        } else {
            select(name)
        }
    }

    /// Does one of Undo's steps: writes `json`, a document's earlier content, to the document the
    /// step was made on, under whatever name it has now. If the document has been renamed since
    /// (`renames` is its count when the step was made), it keeps its present `id` and `title`.
    /// A step whose document is gone does nothing.
    private func restore(_ identity: DocumentIdentity, to json: DocJSON, renames: Int, actionName: String) {
        guard let name = identities.first(where: { $0.value === identity })?.key, let present = document(named: name) else { return }
        var json = json
        if identity.renames != renames {
            let now = present.document?.json
            let leaf = String(name.split(separator: "/").last ?? Substring(name))
            json = DocumentStarter.copy(
                of: json, id: now?["id"]?.string ?? leaf, title: now?["title"]?.string ?? json["title"]?.string ?? leaf)
        }
        try? replace(name, with: json, actionName: actionName)
    }

    /// Forgets Undo's steps on the document of that name, and leaves those on the others.
    private func forgetSteps(of name: String) {
        guard let identity = identities.removeValue(forKey: name) else { return }
        undoManager?.removeAllActions(withTarget: identity)
    }

    /// Forgets every step, as when another project is opened, whose documents may have the
    /// same names.
    private func forgetAllSteps() {
        for identity in identities.values { undoManager?.removeAllActions(withTarget: identity) }
        identities = [:]
    }

    func existing(_ name: String) throws(MethodError) -> StudioDocument {
        guard folder != nil else { throw MethodError.noProject }
        guard let d = document(named: name) else { throw MethodError.noDocument(name, in: self) }
        return d
    }

    // MARK: making a document

    /// Makes a document in the project folder's top level, reads the folder again at once rather
    /// than waiting for the watcher, and selects and plays its first step (section 6.8 of the
    /// helper protocol).
    ///
    /// - Parameters:
    ///   - title: The new document's `title`; the name and `id` are made from it.
    ///   - name: The name to give it instead; refused if it is taken or is not a valid `id`.
    ///   - from: The name of a document of the project to copy, with its own `id` and `title`;
    ///     without it, the studio's starter.
    /// - Returns: The new document, as read back from its file.
    /// - Throws: An error whose description says why nothing was made.
    @discardableResult
    public func createDocument(title: String, name: String? = nil, from source: String? = nil) throws -> StudioDocument {
        try make(title: title, name: name, from: source)
    }

    func make(title: String, name requested: String?, from source: String?) throws(MethodError) -> StudioDocument {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MethodError(code: Studio.RPCError.invalidParams, "The parameter title must not be empty.")
        }
        guard let folder else { throw MethodError.noProject }
        // Another program may have added files since the folder was last read.
        reload()
        let copied: DocJSON?
        if let source {
            let original = try existing(source)
            guard let doc = original.document else { throw MethodError.unreadable(original) }
            copied = doc.json
        } else {
            copied = nil
        }
        func target(_ name: String) -> URL { folder.appendingPathComponent(name + "." + ProjectFolder.fileExtension) }
        func isTaken(_ name: String) -> Bool {
            documents.contains { $0.name == name } || FileManager.default.fileExists(atPath: target(name).path)
        }
        let name: String
        if let requested {
            guard DocumentStarter.isValid(name: requested) else {
                throw MethodError(code: Studio.ErrorCode.failed,
                                  "The name \(requested) is not valid; a name is lower case letters, digits and hyphens, "
                                  + "begins with a letter and has at most 64 characters, as in reading-the-clock.")
            }
            guard !isTaken(requested) else {
                throw MethodError(code: Studio.ErrorCode.failed, "A document named \(requested) is already in the project.")
            }
            name = requested
        } else {
            name = DocumentStarter.available(DocumentStarter.name(forTitle: title), isTaken: isTaken)
        }
        let json = copied.map { DocumentStarter.copy(of: $0, id: name, title: title) }
            ?? DocumentStarter.starter(id: name, title: title)
        do {
            try Data(DocumentText.format(json).utf8).write(to: target(name), options: .atomic)
        } catch {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio could not save \(name): \(error.localizedDescription)")
        }
        return try showNew(name)
    }

    /// Reads the folder again for a file just written as `name`, selects the document and shows
    /// its first step in the default preview.
    private func showNew(_ name: String) throws(MethodError) -> StudioDocument {
        // A step made on an earlier document of this name is not this document's.
        forgetSteps(of: name)
        reload()
        guard let made = document(named: name) else {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio saved \(name) but could not find it in the project folder.")
        }
        if selectedName == name {
            // The folder's first document is selected when none was, and then keeps the old preview.
            preview = defaultPreview
            part = .watch
            rebuild(keepStep: false)
        } else {
            select(name)
        }
        player?.show(step: 0)
        return made
    }

    // MARK: opening a document from elsewhere

    /// Opens a `.explainer` file chosen by the person. A file the project lists is selected, and
    /// nothing is copied. Any other file is copied, byte for byte, to the project folder's top
    /// level and the copy is selected, since a document is shared with an agent by its name in the
    /// project; the original is not changed. The copy keeps the file's name when that is a valid
    /// document name and otherwise gets one made from it as from a title, with a number added when
    /// the project has that name already. The status line says where the copy came from until the
    /// copy changes or another document is shown. Opening is not one of Undo's steps.
    ///
    /// - Returns: The document shown, and whether it is a copy made by this call.
    /// - Throws: An error whose description says why nothing was opened.
    @discardableResult
    public func openDocument(at file: URL) throws -> (document: StudioDocument, copied: Bool) {
        guard let folder else { throw MethodError(code: Studio.ErrorCode.noProject, "No project folder is open.") }
        guard file.pathExtension == ProjectFolder.fileExtension else {
            throw MethodError(code: Studio.ErrorCode.failed,
                              "\(file.lastPathComponent) is not an explainer; an explainer's file name ends in .\(ProjectFolder.fileExtension).")
        }
        // Another program may have added files since the folder was last read.
        reload()
        let path = file.standardizedFileURL.resolvingSymlinksInPath().path
        if let listed = documents.first(where: { $0.url.standardizedFileURL.resolvingSymlinksInPath().path == path }) {
            select(listed.name)
            return (listed, false)
        }
        let copy: URL
        do {
            copy = try ProjectFolder.copyIn(file, to: folder) { name in documents.contains { $0.name == name } }
        } catch {
            throw MethodError(code: Studio.ErrorCode.failed,
                              "The studio could not copy \(file.lastPathComponent) into the project folder: \(error.localizedDescription)")
        }
        let name = copy.deletingPathExtension().lastPathComponent
        let made = try showNew(name)
        let from = (file.path as NSString).abbreviatingWithTildeInPath
        added = (name, made.hash, "Opened a copy named \(name); the original, \(from), is not changed.")
        return (made, true)
    }

    /// Opens several `.explainer` files at once, as Finder asks for them: each as
    /// `openDocument(at:)` opens one, in the order given, so the last that opens is the one shown.
    /// A file given twice is opened once. A file that cannot be opened does not stop the others.
    /// When more than one copy is made, the status line names them all.
    ///
    /// - Returns: The documents opened, in order, and each file that was not opened with the reason.
    @discardableResult
    public func openDocuments(at files: [URL]) -> (opened: [(document: StudioDocument, copied: Bool)], failures: [(file: URL, reason: String)]) {
        var opened: [(document: StudioDocument, copied: Bool)] = []
        var failures: [(file: URL, reason: String)] = []
        var seen: Set<String> = []
        for file in files where seen.insert(file.standardizedFileURL.resolvingSymlinksInPath().path).inserted {
            do {
                opened.append(try openDocument(at: file))
            } catch {
                failures.append((file, error.localizedDescription))
            }
        }
        let copies = opened.filter(\.copied).map(\.document.name)
        if copies.count > 1, let shown = selected {
            let names = copies.dropLast().joined(separator: ", ") + " and " + copies[copies.count - 1]
            added = (shown.name, shown.hash, "Opened \(copies.count) copies, named \(names); the originals are not changed.")
        }
        return (opened, failures)
    }

    // MARK: renaming, duplicating and removing a document

    /// Moves a file to the Trash. The system's Trash by default, from which Finder can put the
    /// file back; a test gives another, so that it leaves nothing in the Trash.
    @ObservationIgnored public var moveToTrash: (URL) throws -> Void = {
        try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
    }

    /// Gives a document another title, and with it the name and `id` made from that title: the
    /// file is written and renamed in its folder before the folder is read again, so the project
    /// never lists it half renamed. A name another document has gets a number added. The
    /// document stays shown if it was, with its problem. The rename is not one of Undo's steps,
    /// and the steps made on the document before it follow the document to its new name.
    ///
    /// - Returns: The document under its new name, as read back from its file.
    /// - Throws: An error whose description says why nothing was changed.
    @discardableResult
    public func renameDocument(_ name: String, title: String) throws -> StudioDocument {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw MethodError(code: Studio.RPCError.invalidParams, "A title must not be empty.")
        }
        // Another program may have added files since the folder was last read.
        reload()
        let old = try present(name)
        guard let doc = old.document else {
            throw MethodError(code: Studio.ErrorCode.failed, "\(name) cannot be read as a document, so it cannot be renamed.")
        }
        let directory = old.url.deletingLastPathComponent()
        let prefix = name.lastIndex(of: "/").map { String(name[...$0]) } ?? ""
        func target(_ leaf: String) -> URL { directory.appendingPathComponent(leaf + "." + ProjectFolder.fileExtension) }
        func fileNumber(_ url: URL) -> NSNumber? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? NSNumber
        }
        let ownFile = fileNumber(old.url)
        func isTaken(_ leaf: String) -> Bool {
            if prefix + leaf == name { return false }
            if documents.contains(where: { $0.name == prefix + leaf }) { return true }
            // Where case is not told apart, a name differing only in case is this document's own file.
            guard let found = fileNumber(target(leaf)) else { return false }
            return found != ownFile
        }
        let leaf = DocumentStarter.available(DocumentStarter.name(forTitle: title), isTaken: isTaken)
        let newName = prefix + leaf
        let data = Data(DocumentText.format(DocumentStarter.copy(of: doc.json, id: leaf, title: title)).utf8)
        do {
            try data.write(to: old.url, options: .atomic)
            if newName != name {
                do {
                    try FileManager.default.moveItem(at: old.url, to: target(leaf))
                } catch {
                    try? old.data.write(to: old.url, options: .atomic)
                    throw error
                }
            }
        } catch {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio could not rename \(name): \(error.localizedDescription)")
        }
        if let problem = problems.removeValue(forKey: name) { problems[newName] = problem }
        if newName != name { forgetSteps(of: newName) }
        if let identity = identities.removeValue(forKey: name) {
            identity.renames += 1
            identities[newName] = identity
        }
        if selectedName == name { selectedName = newName }
        reload()
        guard let renamed = document(named: newName) else {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio renamed \(name) but could not find it in the project folder.")
        }
        return renamed
    }

    /// Makes a copy of a document beside the others, titled as the original with "copy" added,
    /// and a number after that when the project has such a title already; selects and plays it.
    ///
    /// - Throws: An error whose description says why nothing was made.
    @discardableResult
    public func duplicateDocument(_ name: String) throws -> StudioDocument {
        let original = try present(name)
        let base = (original.title ?? String(name.split(separator: "/").last ?? "Explainer")) + " copy"
        let titles = Set(documents.compactMap(\.title))
        var title = base
        var n = 2
        while titles.contains(title) {
            title = "\(base) \(n)"
            n += 1
        }
        return try make(title: title, name: nil, from: name)
    }

    /// Moves a document's file to the Trash and, if it was the one shown, shows the document
    /// that follows it in the list, or the last when it was the last. Undo's steps on it are
    /// forgotten, and those on other documents are kept.
    ///
    /// - Throws: An error whose description says why the file was not moved.
    public func trashDocument(_ name: String) throws {
        let gone = try present(name)
        do {
            try moveToTrash(gone.url)
        } catch {
            throw MethodError(code: Studio.ErrorCode.failed, "The studio could not move \(name) to the Trash: \(error.localizedDescription)")
        }
        problems[name] = nil
        forgetSteps(of: name)
        guard selectedName == name else { return reload() }
        let rest = documents.filter { $0.name != name }
        let place = documents.firstIndex { $0.name == name } ?? 0
        selectedName = rest.isEmpty ? nil : rest[min(place, rest.count - 1)].name
        preview = defaultPreview
        part = .watch
        reload()
        rebuild(keepStep: false)
    }

    /// The document of that name, for a command of the window.
    private func present(_ name: String) throws(MethodError) -> StudioDocument {
        guard folder != nil else { throw MethodError(code: Studio.ErrorCode.noProject, "No project folder is open.") }
        guard let d = document(named: name) else {
            throw MethodError(code: Studio.ErrorCode.noDocument, "\(name) is not in the project folder any more.")
        }
        return d
    }

    // MARK: showing a step

    /// Shows the document and plays a step of it (section 6.6). Returns the step's name and
    /// place among the problem's steps, from 0.
    func show(_ name: String, step: String?, problem: [String: DocumentValue]?) throws(MethodError) -> (step: String, index: Int, count: Int) {
        let shown = try existing(name)
        guard let doc = shown.document else { throw MethodError.unreadable(shown) }
        if let problem {
            let outside = doc.check(problem: problem)
            guard outside.isEmpty else {
                throw MethodError(code: Studio.ErrorCode.failed,
                                  "The problem is outside \(name)'s parameters: " + outside.map(\.message).joined(separator: "; ") + ".")
            }
            problems[name] = problem
        }
        if selectedName != name {
            selectedName = name
            preview = defaultPreview
        }
        // An agent's `show` plays a watched step, so the window shows the watched part.
        part = .watch
        rebuild(keepStep: false)
        guard let player, let e = shaped?.shown else {
            throw MethodError(code: Studio.ErrorCode.failed,
                              "\(name) cannot be played for this problem: " + refusal.map(\.description).joined(separator: "; "))
        }
        let names = e.resolved.stepNames
        let k: Int
        if let step {
            guard let found = names.firstIndex(of: step) else {
                let known = doc.sequence.contains(step) ? "This problem does not have the step \(step)" : "\(name) has no step \(step)"
                throw MethodError(code: Studio.ErrorCode.noStep, "\(known); its steps are \(names.joined(separator: ", ")).")
            }
            k = found
        } else {
            k = 0
        }
        player.show(step: k)
        return (names[k], k, names.count)
    }

    /// Plays the shown document's step of that name, if its problem has it.
    public func play(stepNamed name: String) {
        if let guided {
            if let k = guided.steps.firstIndex(where: { $0.id == name }) { guided.jump(toStep: k) }
            return
        }
        guard let player, let k = stepNames.firstIndex(of: name) else { return }
        player.show(step: k)
    }

    // MARK: export

    /// What a video of the shown document is made from: the document as the window plays it, with
    /// its problem, wording and language, and the appearance the window previews. Nil when the
    /// document cannot be played.
    public var videoExportSource: VideoExportSource? {
        guard player != nil, let shown = selected, let doc = shown.document else { return nil }
        return VideoExportSource(
            title: shown.title ?? shown.name, document: doc, problem: shownProblem, wording: effectiveWording,
            locale: effectiveLocale, appearance: previewAppearance)
    }

    // MARK: the socket

    /// Starts answering the helper on the socket at `path`. Fails when another studio is
    /// listening there.
    public func startListening(path: String = StudioSocket.defaultPath) throws {
        stopListening()
        let l = StudioListener(path: path, app: Self.app, handler: StudioService(model: self))
        do {
            try l.start()
        } catch {
            listenFailure = "\(error)"
            throw error
        }
        listener = l
        listening = path
        listenFailure = nil
    }

    public func stopListening() {
        listener?.stop()
        listener = nil
        listening = nil
    }

    func note(_ text: String, client: Implementation?) {
        activity = (client.map { $0.name + ": " } ?? "") + text
    }
}

/// A part of the learner's version that the window previews: the watched part, which the
/// studio's own player plays, or do it with me, which the learner's player plays (EXP-14).
public enum PreviewPart: String, Sendable {
    case watch
    case doWithMe
}

/// Why a part cannot be previewed: in two or three words, to show beside its control in a
/// narrow window, and in full.
public struct PartUnavailable: Equatable, Sendable {
    public let reason: String
    public let detail: String
}

extension GuidedLabels {
    /// The learner's controls as the studio's window names them. The line added to a second
    /// miss says "click", since the window is marked with the mouse.
    public static let studio = GuidedLabels(
        watch: "Watch", start: "Start", next: "Next", doWithMe: "Do it with me", whatIf: "What if?", tryOne: "Try one",
        watchAgain: "Watch again", again: "Again", showMe: "Show me", why: "Why?", gotIt: "Got it",
        orShowMe: Line(key: "studio.orShowMe", display: "Or click Show me.", spoken: "Or click Show me."),
        progress: { "Step \($0) of \($1)" }, tally: { "\($0) of \($1)" })
}

/// A voice that says nothing and finishes each line once the line's estimated time
/// (`ReadingTime.seconds`) has passed in real time, reaching each of its marks after the estimate
/// of the words before it. It is `EstimatedVoice` for a player that says lines while its clock
/// stands still.
@MainActor
final class TimedVoice: ExplainerVoice {
    /// Changes with each line and each stop, so that nothing of an earlier line is reported.
    private var said = 0

    func say(_ line: Line, onFinish: @escaping @MainActor () -> Void) {
        say(line, onMark: { _ in }, onFinish: onFinish)
    }

    func say(_ line: Line, onMark: @escaping @MainActor (String) -> Void, onFinish: @escaping @MainActor () -> Void) {
        said += 1
        let seconds = ReadingTime.seconds(line)
        guard seconds > 0 else {
            for mark in line.marks { onMark(mark.name) }
            return onFinish()
        }
        let this = said
        func after(_ delay: Double, _ report: @escaping @MainActor () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.said == this else { return }
                    report()
                }
            }
        }
        for mark in line.marks { after(ReadingTime.seconds(to: mark, in: line)) { onMark(mark.name) } }
        after(seconds) { [weak self] in
            self?.said += 1
            onFinish()
        }
    }

    func stop() { said += 1 }
}

/// A document's do it with me as the window shows it (EXP-17): laid out and framed as
/// `ShapedExplainer` lays out and frames the watched part, for the largest area of the previewed
/// ratio inside the space the pane gives. A mark is made on the framed picture, so it is moved
/// back into the document's own units before the document reads it.
struct ShapedGuided: GuidedExplainer {
    typealias State = GuidedDocument.State

    /// The document as made, before it is laid out for an area.
    let made: GuidedDocument
    /// The document as laid out for the area used.
    let shown: GuidedDocument
    /// The watched part laid out for the same area, which frames the pictures; nil before an
    /// area is given.
    let frame: ShapedExplainer?
    let ratio: Double?

    init(_ made: GuidedDocument, ratio: Double?) {
        self.made = made
        self.shown = made
        self.frame = nil
        self.ratio = ratio
    }

    private init(made: GuidedDocument, shown: GuidedDocument, frame: ShapedExplainer?, ratio: Double?) {
        self.made = made
        self.shown = shown
        self.frame = frame
        self.ratio = ratio
    }

    func laidOut(for area: CGSize) -> ShapedGuided {
        let target = ratio.map { Shapes.area(ratio: $0, inside: area) } ?? area
        return ShapedGuided(
            made: made, shown: made.laidOut(for: target),
            frame: ShapedExplainer(made.explainer, ratio: ratio).laidOutExplainer(for: area) as? ShapedExplainer, ratio: ratio)
    }

    private func framed(_ scene: Scene) -> Scene { frame?.framed(scene) ?? scene }

    private func framed(_ motion: Motion) -> Motion {
        let picture = motion.picture
        let frame = frame
        return Motion(script: motion.script, cameraMoves: motion.cameraMoves) { t in
            let scene = picture(t)
            return frame?.framed(scene) ?? scene
        }
    }

    private func framed(_ reaction: Reaction<State>) -> Reaction<State> {
        var r = reaction
        r.motion = reaction.motion.map(framed)
        return r
    }

    /// `mark`, made on the framed picture of `state`, in the document's units. Under a camera the
    /// frame moves the camera's viewport and a point is read through it, so nothing is moved;
    /// otherwise the frame moves the picture by the margin it adds, which is taken off here.
    private func unframed(_ mark: Mark, step: Int, _ state: State) -> Mark {
        let scene = shown.picture(state, marking: step)
        guard scene.camera == nil else { return mark }
        let wide = framed(scene).size
        let dx = (wide.width - scene.size.width) / 2, dy = (wide.height - scene.size.height) / 2
        guard dx != 0 || dy != 0 else { return mark }
        func back(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - dx, y: p.y - dy) }
        switch mark {
        case let .tap(p): return .tap(back(p))
        case let .stroke(points): return .stroke(points.map(back))
        }
    }

    var guidedSteps: [GuidedStep] { shown.guidedSteps }
    var start: State { shown.start }
    func intro(_ part: GuidedPart) -> Line { shown.intro(part) }
    func picture(_ state: State, marking step: Int?) -> Scene { framed(shown.picture(state, marking: step)) }

    func watch(_ step: Int, from state: State) -> (state: State, motion: Motion) {
        let played = shown.watch(step, from: state)
        return (played.state, framed(played.motion))
    }

    func instruction(_ step: Int, _ state: State) -> Line { shown.instruction(step, state) }

    func approach(_ step: Int, _ state: State) -> (state: State, motion: Motion)? {
        shown.approach(step, state).map { ($0.state, framed($0.motion)) }
    }

    func begin(_ step: Int, _ state: State) -> Reaction<State> { framed(shown.begin(step, state)) }

    func read(_ mark: Mark, step: Int, _ state: State) -> Reaction<State> {
        framed(shown.read(unframed(mark, step: step, state), step: step, state))
    }

    func doneLines(_ step: Int, _ state: State) -> [Line] { shown.doneLines(step, state) }

    var tryOne: (line: Line, scene: Scene) {
        let t = shown.tryOne
        return (t.line, framed(t.scene))
    }
}

/// What Undo's steps know a document by. A step is registered on it, not on the document's name,
/// so the step follows the document through a rename and is never done to another document
/// that takes the name.
@MainActor
final class DocumentIdentity {
    /// How many times the document has been renamed since its first step.
    var renames = 0
}

/// A request the studio cannot carry out, as an error code of the helper protocol and one
/// sentence for the agent.
struct MethodError: Error, LocalizedError {
    var errorDescription: String? { message }

    var code: Int
    var message: String

    init(code: Int, _ message: String) {
        self.code = code
        self.message = message
    }

    static let noProject = MethodError(code: Studio.ErrorCode.noProject, "No project is open in ChalkScript Studio; ask the person to open one.")

    @MainActor
    static func noDocument(_ name: String, in model: StudioModel) -> MethodError {
        MethodError(code: Studio.ErrorCode.noDocument, "No document named \(name) is in the project; list gives the names.")
    }

    static func unreadable(_ d: StudioDocument) -> MethodError {
        let why = d.findings.first.map { ": " + $0.description } ?? ""
        return MethodError(code: Studio.ErrorCode.failed,
                           "\(d.name) cannot be read as a document\(why). Ask the person to fix the file in a text editor.")
    }
}

/// The studio's end of the socket: hands each request to the model on the main actor.
final class StudioService: StudioHandler {
    let model: StudioModel

    init(model: StudioModel) { self.model = model }

    func respond(to method: String, params: ChalkScriptMCP.JSONObject, client: Implementation?) -> StudioReply {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { model.respond(to: method, params: params, client: client) }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated { model.respond(to: method, params: params, client: client) }
        }
    }
}
#endif

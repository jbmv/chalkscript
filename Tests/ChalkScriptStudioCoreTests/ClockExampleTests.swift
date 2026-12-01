import ChalkScript
import ChalkScriptMCP
import Foundation
import Testing
@testable import ChalkScriptStudioCore

/// The example "O'clock and half past" (`docs/format/examples/oclock-and-half-past.explainer`; EXP-14, EXP-19): it reads
/// with no finding for every problem, and its two drags, checked with the helper's `step.mark` for the first and the last
/// hour, take the right value, say each miss, and hold a drag made while the instruction is said until it ends.
@MainActor
struct ClockExampleTests {
    static let clock = repository.appendingPathComponent("docs/format/examples/oclock-and-half-past.explainer")
    static let name = "oclock-and-half-past"

    func project() throws -> (TemporaryProject, StudioModel) {
        let project = try TemporaryProject(examples: [Self.clock])
        return (project, try openModel(project))
    }

    /// The lines of the account of `marks` made in `step` on `hour` and `minute`.
    func mark(
        _ model: StudioModel, _ step: String, _ hour: Int, _ minute: Int, _ marks: String, fading: Int? = nil, early: Bool = false
    ) throws -> [String] {
        var extra = fading.map { ",\"fading\":\($0)" } ?? ""
        if early { extra += ",\"early\":true" }
        let reply = model.respond(
            to: Studio.Method.mark,
            params: try params(#"{"doc":"\#(Self.name)","step":"\#(step)","problem":{"hour":\#(hour),"minute":\#(minute)},"marks":\#(marks)\#(extra)}"#),
            client: Implementation(name: "test", version: "1"))
        let text = reply.result?["text"]?.string ?? reply.errorMessage ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    @Test func itReadsWithNoFindingForTheSamplesAndForEveryProblem() throws {
        let (project, model) = try project()
        defer { withExtendedLifetime(project) {} }
        let check = try #require(model.respond(to: Studio.Method.check, params: try params(#"{"doc":"\#(Self.name)"}"#), client: nil).result)
        #expect(check["errors"]?.int == 0 && check["warnings"]?.int == 0, "\(check.serialized)")

        // The same document with every problem as a sample: the twelve hours, o'clock and half past.
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.clock)) as? [String: Any])
        json["samples"] = (1...12).flatMap { h in [0, 30].map { ["hour": h, "minute": $0] } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clock-every-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let every = folder.appendingPathComponent("every-problem.explainer")
        try JSONSerialization.data(withJSONObject: json).write(to: every)
        let all = try TemporaryProject(examples: [every])
        let allModel = try openModel(all)
        let r = try #require(allModel.respond(to: Studio.Method.check, params: try params(#"{"doc":"every-problem"}"#), client: nil).result)
        #expect(r["errors"]?.int == 0 && r["warnings"]?.int == 0, "\(r.serialized)")
    }

    @Test func theShortHandIsTurnedToTheHourAndEachMissIsSaid() throws {
        let (project, model) = try project()
        defer { withExtendedLifetime(project) {} }
        for (hour, minute) in [(1, 0), (11, 30)] {
            let right = 60 * hour
            let turned = try mark(model, "hour", hour, minute, #"[{"drag":{"on":"hourHand","to":\#(right)}}]"#)
            #expect(turned.contains("  let go at t \(right): right") && turned.last == "  the step is done", "\(turned)")
            let back = try mark(model, "hour", hour, minute, #"[{"drag":{"on":"hourHand","to":\#(right),"back":true}}]"#)
            #expect(back.contains("  let go at t \(right): right"), "the hand may go round either way: \(back)")
            // A place next to the right one: the 2 for the 1, the 10 for the 11.
            let shown = hour == 1 ? 2 : 10
            let place = try mark(model, "hour", hour, minute, #"[{"drag":{"to":\#(60 * shown)}}]"#)
            #expect(place.contains { $0.contains("missed as 'place'; the note says \"That points to the \(shown). Turn it to the \(hour).\"") }, "\(place)")
            let nothing = try mark(model, "hour", hour, minute, #"[{"drag":{"from":[300,300],"to":[320,330]}}]"#)
            #expect(nothing.contains { $0.contains("missed as 'nothing'; the note says \"Put your finger on the short hand, then slide it round.\"") })
            let tap = try mark(model, "hour", hour, minute, #"[{"drag":[[440,275],[440,275]]}]"#)
            #expect(tap.contains { $0.contains("missed as 'tap'; the note says \"Hold the short hand and slide it round.\"") }, "\(tap)")
            let voice = try mark(model, "hour", hour, minute, #"[{"adjust":\#(hour)},{"activate":true}]"#)
            #expect(voice.contains("  let go at t \(right): right"), "\(voice)")
        }
        let short = try mark(model, "hour", 11, 30, #"[{"drag":{"to":540}}]"#)
        #expect(short.contains { $0.contains("a hint 'short' and not a miss; the note says \"Keep going, round to the 11.\"") }, "\(short)")
    }

    @Test func aDragOfTheShortHandWhileTheInstructionIsSaidIsJudgedWhenItEnds() throws {
        let (project, model) = try project()
        defer { withExtendedLifetime(project) {} }
        for hour in [1, 11] {
            let right = try mark(model, "hour", hour, 0, #"[{"drag":{"on":"hourHand","to":\#(60 * hour)}}]"#, early: true)
            let end = try #require(right.firstIndex(of: "the instruction ends"), "\(right)")
            #expect(right[..<end].contains { $0.contains("held unjudged while the instruction is said") })
            #expect(right[(end + 1)...].contains("    let go at t \(60 * hour): right") && right.last == "  the step is done", "\(right)")
            let beside = hour == 1 ? 120 : 600
            let wrong = try mark(model, "hour", hour, 0, #"[{"drag":{"on":"hourHand","to":\#(beside)}}]"#, early: true)
            #expect(wrong.contains { $0.hasPrefix("    let go at t \(beside): missed as 'place'") } && wrong.last == "  the step is not done", "\(wrong)")
        }
    }

    @Test func theLongHandIsTurnedHalfWayRoundWithinOneHourAndEachMissIsSaid() throws {
        let (project, model) = try project()
        defer { withExtendedLifetime(project) {} }
        for hour in [1, 11, 12] {
            let from = 60 * (hour % 12)
            let next = hour % 12 + 1
            for fading in [1, 2] {
                let right = try mark(model, "half", hour, 30, #"[{"drag":{"on":"minuteHand","to":\#(from + 30)}}]"#, fading: fading)
                #expect(right.contains("right is t \(from + 30), where the step's set goes; the step opens at t \(from)"), "\(right)")
                #expect(right.contains("  let go at t \(from + 30): right") && right.last == "  the step is done", "\(right)")
            }
            let lines = try mark(
                model, "half", hour, 30,
                #"[{"drag":{"to":\#(from + 15)}},{"drag":{"to":\#(from + 25)}},{"drag":{"to":\#(from + 45)}},{"drag":{"to":\#(from + 60)}},{"drag":{"to":\#(from + 30)}}]"#,
                fading: 1)
            let said = lines.filter { $0.hasPrefix("  let go at") }
            #expect(said.count == 5, "\(lines)")
            guard said.count == 5 else { continue }
            #expect(said[0].contains("a hint 'short' and not a miss; the note says \"Keep going, round to the 6.\""))
            #expect(said[1].contains("missed as 'place'; the note says \"That points to the 5. Keep going, to the 6.\""))
            #expect(said[2].contains("missed as 'place'; the note says \"That points to the 9. That is past the 6. Turn it back to the 6.\""))
            #expect(said[3].contains("the note says \"That went all the way round to the 12, so the short hand moved on to the \(next). Turn the long hand back to the 6.\""), "\(said[3])")
            #expect(said[4].hasSuffix(": right") && lines.last == "  the step is done")
            // The range is one hour from the hour: turned back from the 12, the hand does not move.
            let backward = try mark(model, "half", hour, 30, #"[{"drag":[[440,205],[390,210],[350,230]]}]"#, fading: 1)
            #expect(backward.contains("  let go at t \(from): where the touch took hold, so nothing changes"), "\(backward)")
            let tap = try mark(model, "half", hour, 30, #"[{"drag":[[440,205],[440,205]]}]"#, fading: 1)
            #expect(tap.contains { $0.contains("missed as 'tap'; the note says \"Hold the long hand and slide it round.\"") }, "\(tap)")
            // A touch on the short hand, away from the long one, takes nothing.
            let shortHand = try mark(model, "half", hour == 12 ? 1 : hour, 30, #"[{"drag":{"from":[490,313],"to":[520,330]}}]"#, fading: 1)
            #expect(shortHand.contains { $0.contains("missed as 'nothing'; the note says \"Put your finger on the long, thin hand, then slide it round.\"") }, "\(shortHand)")
            let voice = try mark(model, "half", hour, 30, #"[{"adjust":6},{"activate":true}]"#, fading: 1)
            #expect(voice.contains("  let go at t \(from + 30): right"), "\(voice)")
        }
    }

    @Test func aDragOfTheLongHandWhileTheInstructionIsSaidIsJudgedWhenItEnds() throws {
        let (project, model) = try project()
        defer { withExtendedLifetime(project) {} }
        for hour in [1, 11] {
            let from = 60 * hour
            let right = try mark(model, "half", hour, 30, #"[{"drag":{"on":"minuteHand","to":\#(from + 30)}}]"#, fading: 1, early: true)
            let end = try #require(right.firstIndex(of: "the instruction ends"), "\(right)")
            #expect(right[..<end].contains { $0.contains("held unjudged while the instruction is said") })
            #expect(right[(end + 1)...].contains("    let go at t \(from + 30): right") && right.last == "  the step is done", "\(right)")
            let past = try mark(model, "half", hour, 30, #"[{"drag":{"on":"minuteHand","to":\#(from + 40)}}]"#, fading: 1, early: true)
            #expect(past.contains { $0.hasPrefix("    let go at t \(from + 40): missed as 'place'; the note says \"That points to the 8.") }, "\(past)")
            let held = try mark(
                model, "half", hour, 30, #"[{"drag":{"on":"minuteHand","to":\#(from + 30),"hold":true}},{"lineEnds":true},{"release":true}]"#,
                fading: 1, early: true)
            #expect(held.contains { $0.hasPrefix("  a touch still holds the handle, so nothing is judged now") } && held.last == "  the step is done", "\(held)")
        }
    }
}

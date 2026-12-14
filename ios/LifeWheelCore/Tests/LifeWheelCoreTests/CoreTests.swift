import Foundation
import XCTest
@testable import LifeWheelCore

final class FormatTests: XCTestCase {
    func testScoreFormat() {
        XCTAssertEqual(Format.score(nil), "–")
        XCTAssertEqual(Format.score(6), "6")
        XCTAssertEqual(Format.score(5.12), "5.1")
        XCTAssertEqual(Format.score(5.96), "6")
        XCTAssertEqual(Format.score(4.892857), "4.9")
        XCTAssertEqual(Format.score(0.05), "0.1")
    }

    func testOverallFormat() {
        XCTAssertEqual(Format.overall(nil), "–")
        XCTAssertEqual(Format.overall(5.586067), "5.6")
        XCTAssertEqual(Format.overall(6), "6.0")
        XCTAssertEqual(Format.overall(-0.01), "0.0")
    }

    func testChange() {
        XCTAssertNil(Format.change(nil))
        XCTAssertNil(Format.change(0.04))
        XCTAssertEqual(Format.change(0.3), "+0.3")
        XCTAssertEqual(Format.change(-1), "\u{2212}1")
        XCTAssertEqual(Format.change(-1, oneDecimal: true), "\u{2212}1.0")
    }

    func testCalendarDates() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
        let d = CalendarDate.date(from: "2026-10-28", calendar: cal)!
        XCTAssertEqual(CalendarDate.string(from: d, calendar: cal), "2026-10-28")
        XCTAssertEqual(CalendarDate.daysBetween("2026-10-28", "2026-12-03", calendar: cal), 36)
        XCTAssertNil(CalendarDate.date(from: "nope"))
    }
}

final class DraftTests: XCTestCase {
    let areas = [
        Area(id: "h", parentId: nil, name: "Health", sortOrder: 0, defaultImportance: 5),
        Area(id: "s", parentId: "h", name: "Sleep", sortOrder: 0, defaultImportance: 4),
        Area(id: "m", parentId: "h", name: "Movement", sortOrder: 1, defaultImportance: 3),
        Area(id: "w", parentId: nil, name: "Work", sortOrder: 1, defaultImportance: 4),
        Area(id: "x", parentId: nil, name: "Gone", sortOrder: 2, defaultImportance: 4, archived: true),
    ]

    func testNewDraftDefaultsAndInheritance() {
        let tree = AreaTree(areas)
        // "h" was rated directly before it was split into sub-areas.
        let base = CheckIn(id: "c", date: "2026-01-01", createdAt: "2026-01-01T12:00:00Z", items: [
            "h": CheckInItem(score: 7, importance: 2),
            "w": CheckInItem(score: 3, importance: 5),
        ])
        let d = CheckInDraft.new(tree: tree, base: base, date: "2026-02-01")
        XCTAssertEqual(d.scores["s"], 7)
        XCTAssertEqual(d.scores["m"], 7)
        XCTAssertEqual(d.scores["w"], 3)
        XCTAssertNil(d.scores["h"])
        // A parent is not rated: its importance comes from Sleep (4) and Movement (3).
        XCTAssertNil(d.importance["h"])
        XCTAssertEqual(d.importance["s"], 4)
        XCTAssertEqual(tree.importance(d.asCheckIn(tree: tree), tree.byId["h"]!), 3.5)

        let empty = CheckInDraft.new(tree: tree, base: nil, date: "2026-02-01")
        XCTAssertEqual(empty.scores["w"], 5)
        XCTAssertEqual(empty.importance["w"], 4)
    }

    func testSaveItems() {
        let tree = AreaTree(areas)
        var d = CheckInDraft.new(tree: tree, base: nil, date: "2026-02-01")
        d.notes["h"] = "  slept badly  "
        d.notes["s"] = "ignored: not top level"
        d.notes["w"] = "   "
        let items = Dictionary(uniqueKeysWithValues: d.saveItems(tree: tree).map { ($0.areaId, $0) })
        XCTAssertEqual(Set(items.keys), ["h", "s", "m", "w"])
        XCTAssertNil(items["h"]?.score)
        XCTAssertEqual(items["s"]?.score, 5)
        XCTAssertEqual(items["h"]?.note, "slept badly")
        XCTAssertNil(items["s"]?.note)
        XCTAssertNil(items["w"]?.note)
        // Stored for a parent: its worked-out importance (3.5) rounded; never read back.
        XCTAssertEqual(items["h"]?.importance, 4)
        XCTAssertEqual(items["s"]?.importance, 4)
    }
}

final class WheelLayoutTests: XCTestCase {
    func testHitTestAndGeometry() {
        let areas = [
            Area(id: "a", parentId: nil, name: "Alpha", sortOrder: 0, defaultImportance: 1),
            Area(id: "b", parentId: nil, name: "Bravo", sortOrder: 1, defaultImportance: 1),
            Area(id: "z", parentId: nil, name: "Zero", sortOrder: 2, defaultImportance: 0),
        ]
        let tree = AreaTree(areas)
        let c = CheckIn(id: "c", date: "2026-01-01", createdAt: "x", items: [
            "a": CheckInItem(score: 4, importance: 1), "b": CheckInItem(score: 8, importance: 1),
        ])
        let w = WheelLayout(tree: tree, checkIn: c, previous: nil, scope: nil, width: 400, height: 400)
        XCTAssertEqual(w.wedges.map(\.areaId), ["a", "b"])
        XCTAssertEqual(w.zeroAreas.map(\.id), ["z"])
        // narrow, 2 wedges: labelRoom 100 -> R = min(200 - 100, 200 - 30) = 100
        XCTAssertEqual(w.R, 100, accuracy: 1e-9)
        XCTAssertEqual(w.r0, 25, accuracy: 1e-9)
        XCTAssertEqual(w.radius(10), 100, accuracy: 1e-9)
        // "a" covers 12 o'clock to 6 o'clock clockwise: the right half.
        XCTAssertEqual(w.hitTest(x: 260, y: 200)?.areaId, "a")
        XCTAssertEqual(w.hitTest(x: 140, y: 200)?.areaId, "b")
        XCTAssertEqual(w.hitTest(x: 199, y: 140)?.areaId, "b") // just left of 12 o'clock is the end of "b"
        XCTAssertNil(w.hitTest(x: 205, y: 205)) // in the hole
        XCTAssertNil(w.hitTest(x: 399, y: 399)) // far outside
        XCTAssertEqual(w.labels.first?.anchor, .start)
    }

    func testLongNameStaysOutsideWhenTheRoomIsFixed() {
        let areas = [
            Area(id: "a", parentId: nil, name: "Satisfaction", sortOrder: 0, defaultImportance: 1),
            Area(id: "b", parentId: nil, name: "Pay", sortOrder: 1, defaultImportance: 1),
        ]
        let tree = AreaTree(areas)
        let c = CheckIn(id: "c", date: "2026-01-01", createdAt: "x", items: [
            "a": CheckInItem(score: 7, importance: 1), "b": CheckInItem(score: 8, importance: 1),
        ])
        // The room a busier level would get (56) keeps the wheel large and leaves ~42 pt beside it.
        let w = WheelLayout(tree: tree, checkIn: c, previous: nil, scope: nil, width: 400, height: 400, labelRoom: 56)
        XCTAssertEqual(w.R, 144, accuracy: 1e-9)
        let sat = w.labels.first { $0.areaId == "a" }!
        XCTAssertEqual(sat.anchor, .start)
        XCTAssertGreaterThan(sat.x - w.cx, w.R) // beside the wheel, not over it
        XCTAssertFalse(sat.lines.contains { $0.text.hasSuffix("…") })
        XCTAssertEqual(sat.lines.map(\.text).joined().replacingOccurrences(of: "-", with: ""), "Satisfaction")
    }

    /// 7 pt per character, 8 pt per bold character: predictable widths for the label tests.
    private let fixed: WheelLayout.Measure = { s, bold in Double(s.count) * (bold ? 8 : 7) }

    func testLabelFitsOnOneLine() {
        let parts = WheelLayout.labelLines(name: "Money", value: "6", room: 100, measure: fixed)
        XCTAssertEqual(parts, [WheelLayout.LabelPart("Money", "6")])
    }

    func testLabelWrapsInsteadOfTruncating() {
        // "Work & career" (91) + " 6.7" (32) > 80: wrap the name; "career 6.7" (74) fits on line 2.
        XCTAssertEqual(
            WheelLayout.labelLines(name: "Work & career", value: "6.7", room: 80, measure: fixed),
            [WheelLayout.LabelPart("Work &"), WheelLayout.LabelPart("career", "6.7")]
        )
        // Narrower: the score moves to a line of its own, the name is still whole.
        XCTAssertEqual(
            WheelLayout.labelLines(name: "Work & career", value: "6.7", room: 60, measure: fixed),
            [WheelLayout.LabelPart("Work &"), WheelLayout.LabelPart("career"), WheelLayout.LabelPart("", "6.7")]
        )
    }

    func testLabelTruncatesOnlyWhatCannotWrap() {
        // More than four lines' worth: the fourth line takes the rest and is truncated.
        let parts = WheelLayout.labelLines(name: "Home and family and all of my friends", value: "5", room: 60, measure: fixed)
        XCTAssertEqual(parts.map(\.text), ["Home and", "family", "and all", "of my f…", ""])
        XCTAssertEqual(parts.last?.value, "5")
    }

    func testLongWordBreaksWithAHyphen() {
        // "Satisfaction" (84) is wider than 50: it is broken, every piece fits, nothing is lost.
        let word = WheelLayout.labelLines(name: "Satisfaction", value: "7", room: 50, measure: fixed)
        XCTAssertEqual(word.map(\.text), ["Satis-", "faction", ""])
        XCTAssertEqual(word.last?.value, "7")
        XCTAssertTrue(word.allSatisfy { fixed($0.text, false) <= 50 })
        // Two long words: nothing cut off.
        let two = WheelLayout.labelLines(name: "Consistent bedtime", value: "5", room: 50, measure: fixed)
        XCTAssertFalse(two.contains { $0.text.hasSuffix("…") })
        XCTAssertEqual(two.map(\.text).joined(separator: " ").replacingOccurrences(of: "- ", with: ""), "Consistent bedtime ")
        // A long word after a short one starts on a line of its own.
        XCTAssertEqual(
            WheelLayout.labelLines(name: "Job satisfaction", value: "7", room: 50, measure: fixed).map(\.text),
            ["Job", "satis-", "faction", ""]
        )
    }

    func testSideLabelLinesAreCentred() {
        let areas = [
            Area(id: "a", parentId: nil, name: "Work & career", sortOrder: 0, defaultImportance: 1),
            Area(id: "b", parentId: nil, name: "Bravo", sortOrder: 1, defaultImportance: 1),
        ]
        let tree = AreaTree(areas)
        let c = CheckIn(id: "c", date: "2026-01-01", createdAt: "x", items: [
            "a": CheckInItem(score: 6.7, importance: 1), "b": CheckInItem(score: 8, importance: 1),
        ])
        let w = WheelLayout(tree: tree, checkIn: c, previous: nil, scope: nil, width: 400, height: 400,
                            lineHeight: 16, measure: fixed)
        // "a" sits at 3 o'clock: x = 200 + 110, room = 400 - 310 - 4 = 86.
        let label = w.labels[0]
        XCTAssertEqual(label.anchor, .start)
        XCTAssertEqual(label.x, 310, accuracy: 1e-9)
        XCTAssertEqual(label.name, "Work & career")
        XCTAssertEqual(label.lines.map(\.text), ["Work &", "career"])
        XCTAssertEqual(label.lines.map(\.value), [nil, "6.7"])
        XCTAssertEqual(label.lines[0].y, 192, accuracy: 1e-9)
        XCTAssertEqual(label.lines[1].y, 208, accuracy: 1e-9)
        // "b" at 9 o'clock fits on one line, centred on the attachment point.
        XCTAssertEqual(w.labels[1].lines.count, 1)
        XCTAssertEqual(w.labels[1].lines[0].y, 200, accuracy: 1e-9)
    }

    func testTruncate() {
        XCTAssertEqual(WheelLayout.truncate("Home & surroundings", to: 8), "Home &…")
        XCTAssertEqual(WheelLayout.truncate("Money", to: 8), "Money")
    }
}

final class LinkTests: XCTestCase {
    // Reading has Fiction and SE books; SE books also shows under Software engineering (with Code).
    let areas = [
        Area(id: "r", parentId: nil, name: "Reading", sortOrder: 0, defaultImportance: 3),
        Area(id: "rf", parentId: "r", name: "Fiction", sortOrder: 0, defaultImportance: 3),
        Area(id: "rb", parentId: "r", name: "SE books", sortOrder: 1, defaultImportance: 3, alsoUnder: ["s"]),
        Area(id: "s", parentId: nil, name: "Software engineering", sortOrder: 1, defaultImportance: 3),
        Area(id: "sc", parentId: "s", name: "Code", sortOrder: 0, defaultImportance: 3),
    ]

    func testLinkedAreaCountsTowardBothParents() {
        let tree = AreaTree(areas)
        XCTAssertEqual(tree.kidsOf("s").map(\.id), ["sc", "rb"])
        XCTAssertTrue(tree.isLink("rb", under: "s"))
        XCTAssertFalse(tree.isLink("rb", under: "r"))
        let c = CheckIn(id: "c", date: "2026-01-01", createdAt: "x", items: [
            "rf": CheckInItem(score: 8, importance: 3),
            "rb": CheckInItem(score: 2, importance: 3),
            "sc": CheckInItem(score: 6, importance: 3),
        ])
        XCTAssertEqual(tree.score(c, tree.byId["r"]!), 5)
        XCTAssertEqual(tree.score(c, tree.byId["s"]!), 4)
        // Listed once in focus, in its own branch.
        let focus = tree.focus(c, nil)
        XCTAssertEqual(focus.filter { $0.areaId == "rb" }.map(\.branchId), ["r"])
        // Inside Software engineering it is there, with the path through the link.
        let inner = tree.focus(c, nil, scope: "s")
        XCTAssertEqual(Set(inner.map(\.areaId)), ["sc", "rb"])
        XCTAssertEqual(tree.pathNames(from: "s", to: "rb"), ["SE books"])
        // Rows stay unique.
        let rows = tree.flattened()
        XCTAssertEqual(rows.filter { $0.area.id == "rb" }.map(\.isLink), [false, true])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
    }

    func testLinksThatWouldLoopAreIgnored() {
        var list = areas
        list[0].alsoUnder = ["rb"]                    // Reading inside its own sub-area
        list[2].alsoUnder = ["s", "r", "rb", "nope"]  // own parent, itself, a missing area
        let tree = AreaTree(list)
        XCTAssertEqual(tree.kidsOf("rb").map(\.id), [])
        XCTAssertEqual(tree.linkedParents(of: "rb").map(\.id), ["s"])
        XCTAssertEqual(tree.linkedParents(of: "r").map(\.id), [])
    }

    func testLinksRoundTripThroughExport() throws {
        let records = areas.map {
            ExportArea(id: $0.id, parentId: $0.parentId, name: $0.name, sortOrder: $0.sortOrder,
                       defaultImportance: $0.defaultImportance, archivedAt: nil,
                       createdAt: "2026-01-01T00:00:00.000Z", updatedAt: "2026-01-01T00:00:00.000Z",
                       alsoUnder: $0.alsoUnder)
        }
        let file = ExportFile(exportedAt: "2026-01-01T00:00:00.000Z", areas: records, checkIns: [])
        let text = ExportCodec.encodeString(file)
        XCTAssertEqual(text.components(separatedBy: "alsoUnder").count, 2) // only where there are links
        let back = try ExportCodec.decode(Data(text.utf8))
        XCTAssertEqual(back.areas.first { $0.id == "rb" }?.alsoUnder, ["s"])
    }
}

final class FadingTests: XCTestCase {
    let day = 86_400.0

    func testStaysAtTenUntilDueThenFades() {
        XCTAssertEqual(Fading.value(daysSince: 0, every: 7), 10)
        XCTAssertEqual(Fading.value(daysSince: 7, every: 7), 10)
        XCTAssertEqual(Fading.value(daysSince: 10.5, every: 7), 7.5, accuracy: 1e-9)
        XCTAssertEqual(Fading.value(daysSince: 14, every: 7), 0)
    }

    func testDueByATimeOfDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
        }
        var a = Area(id: "w", parentId: nil, name: "Walk", sortOrder: 0, defaultImportance: 3, kind: .fading,
                     everyDays: 1, dueMinute: 21 * 60)
        // Done Monday morning or late Monday night: due 9 pm Tuesday either way.
        XCTAssertEqual(Fading.due(after: at(14, 8), a, calendar: cal), at(15, 21))
        XCTAssertEqual(Fading.due(after: at(14, 23, 30), a, calendar: cal), at(15, 21))
        a.doneAt = [at(14, 8)]
        XCTAssertEqual(Fading.now(a, at: at(15, 20, 59)), 10)
        XCTAssertLessThan(Fading.now(a, at: at(16, 9))!, 10)
        XCTAssertEqual(Fading.now(a, at: at(16, 21)), 0)
        XCTAssertEqual(Fading.urgency(a, at: at(15, 21)), 10)
        XCTAssertLessThan(Fading.urgency(a, at: at(15, 9))!, 5)
        // Without a time, exactly a period after.
        a.dueMinute = nil
        XCTAssertEqual(Fading.due(a), at(15, 8))
    }

    func testCustomFadeLength() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var a = Area(id: "w", parentId: nil, name: "Weekly", sortOrder: 0, defaultImportance: 3, kind: .fading,
                     everyDays: 7, doneAt: [now.addingTimeInterval(-8 * day)])
        // A day late: still most of the way up with the default (a week to fade)...
        XCTAssertGreaterThan(Fading.now(a, at: now)!, 9)
        // ...but at 0 when it reaches 0 a day after it's due.
        a.fadeDays = 1
        XCTAssertEqual(Fading.now(a, at: now), 0)
        a.fadeDays = 2
        XCTAssertEqual(Fading.now(a, at: now)!, 7.5, accuracy: 1e-9)
    }

    func testNowAndAverages() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var a = Area(id: "d", parentId: nil, name: "Dusting", sortOrder: 0, defaultImportance: 3, kind: .fading, everyDays: 10)
        XCTAssertNil(Fading.now(a, at: now))
        // Done 40 and 0 days ago: 10 now, but the month remembers the time it was at 0.
        a.doneAt = [now.addingTimeInterval(-40 * day), now]
        XCTAssertEqual(Fading.now(a, at: now), 10)
        XCTAssertEqual(Fading.average(a, overDays: 30, at: now)!, 2.3, accuracy: 0.1) // 10 days fading (mean 6.7), 20 at 0
        // Done weekly for a month, every 10 days: always 10.
        a.doneAt = stride(from: 35.0, through: 0, by: -7).map { now.addingTimeInterval(-$0 * day) }
        XCTAssertEqual(Fading.average(a, overDays: 30, at: now)!, 10, accuracy: 1e-9)
    }

    func testFramedWheel() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let tree = AreaTree([
            Area(id: "s", parentId: nil, name: "Sleep", sortOrder: 0, defaultImportance: 3),
            Area(id: "d", parentId: nil, name: "Dusting", sortOrder: 1, defaultImportance: 3, kind: .fading,
                 everyDays: 7, doneAt: [now.addingTimeInterval(-10.5 * day)]),
        ])
        func c(_ date: String, _ s: Double) -> CheckIn {
            CheckIn(id: date, date: date, createdAt: date, items: ["s": CheckInItem(score: s, importance: 3), "d": CheckInItem(score: 2, importance: 3)])
        }
        let list = [c("2026-01-01", 2), c("2026-12-01", 6), c("2026-12-10", 8)]
        let right = tree.framed(.now, checkIns: list, today: "2026-12-11", at: now)!
        XCTAssertEqual(right.items["s"]?.score, 8)
        XCTAssertEqual(right.items["d"]!.score!, 7.5, accuracy: 1e-9)
        let month = tree.framed(.month, checkIns: list, today: "2026-12-11", at: now)!
        XCTAssertEqual(month.items["s"]?.score, 7)
        let year = tree.framed(.year, checkIns: list, today: "2026-12-11", at: now)!
        XCTAssertEqual(year.items["s"]!.score!, 16.0 / 3, accuracy: 1e-9)
    }

    func testPracticeKeepsTheRatedSkillAndFadesKeepingUp() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var piano = Area(id: "p", parentId: nil, name: "Piano", sortOrder: 0, defaultImportance: 3, kind: .practice,
                         everyDays: 7, doneAt: [now.addingTimeInterval(-10.5 * day)])
        let checkIn = CheckIn(id: "c", date: "2026-12-10", createdAt: "2026-12-10",
                              items: ["p": CheckInItem(score: 4, importance: 3)])
        var tree = AreaTree([piano])
        // The wheel shows the skill as rated; keeping up is overdue and fading.
        let right = try XCTUnwrap(tree.framed(.now, checkIns: [checkIn], today: "2026-12-11", at: now))
        XCTAssertEqual(tree.score(right, piano), 4)
        XCTAssertEqual(tree.keepingUp(right, piano)!, 7.5, accuracy: 1e-9)
        XCTAssertNil(tree.keepingUp(checkIn, piano)) // never saved into check-ins
        // Practising puts keeping up back at 10 and leaves the skill alone.
        piano.doneAt.append(now)
        tree = AreaTree([piano])
        let after = try XCTUnwrap(tree.framed(.now, checkIns: [checkIn], today: "2026-12-11", at: now))
        XCTAssertEqual(tree.keepingUp(after, piano), 10)
        XCTAssertEqual(tree.score(after, piano), 4)
        // A new check-in asks for the skill again rather than filling in keeping up.
        let draft = CheckInDraft.new(tree: tree, base: checkIn, date: "2026-12-12", now: now)
        XCTAssertEqual(draft.scores["p"], 4)
    }

    func testUrgencyClimbsSteeplyToTheTopOnTheDueDate() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func piano(doneDaysAgo d: Double) -> Area {
            Area(id: "p", parentId: nil, name: "Piano", sortOrder: 1, defaultImportance: 3, kind: .practice,
                 everyDays: 10, doneAt: [now.addingTimeInterval(-d * day)])
        }
        // The curve: nothing just after, little halfway, steep near the end, 10 on the day and after.
        XCTAssertEqual(Fading.urgency(piano(doneDaysAgo: 0), at: now)!, 0, accuracy: 1e-9)
        let half = try XCTUnwrap(Fading.urgency(piano(doneDaysAgo: 5), at: now))
        let eight = try XCTUnwrap(Fading.urgency(piano(doneDaysAgo: 8), at: now))
        let nine = try XCTUnwrap(Fading.urgency(piano(doneDaysAgo: 9), at: now))
        XCTAssertLessThan(half, 2)
        let first = try XCTUnwrap(Fading.urgency(piano(doneDaysAgo: 1), at: now))
        // Each day climbs more than the one before: the last day more than the one before it, far more than the first.
        XCTAssertGreaterThan(10 - nine, nine - eight)
        XCTAssertGreaterThan(nine - eight, 5 * first)
        XCTAssertEqual(Fading.urgency(piano(doneDaysAgo: 10), at: now), 10)
        XCTAssertEqual(Fading.urgency(piano(doneDaysAgo: 15), at: now), 10)
        XCTAssertNil(Fading.urgency(Area(id: "s", parentId: nil, name: "Sleep", sortOrder: 0, defaultImportance: 3), at: now))

        // In the focus list: a well-kept skill sits below a poor score until it comes due, then tops it.
        let checkIn = CheckIn(id: "c", date: "2026-12-10", createdAt: "2026-12-10", items: [
            "s": CheckInItem(score: 5, importance: 3), "p": CheckInItem(score: 8, importance: 3),
        ])
        func ranking(doneDaysAgo d: Double) -> [FocusRow] {
            AreaTree([Area(id: "s", parentId: nil, name: "Sleep", sortOrder: 0, defaultImportance: 3), piano(doneDaysAgo: d)])
                .focus(checkIn, nil, at: now)
        }
        let early = ranking(doneDaysAgo: 2)
        XCTAssertEqual(early.map(\.areaId), ["s", "p"])
        XCTAssertEqual(early[1].priority, 6, accuracy: 1e-9) // the skill's gap wins while urgency is low
        let due = ranking(doneDaysAgo: 10)
        XCTAssertEqual(due.map(\.areaId), ["p", "s"])
        XCTAssertEqual(due[0].priority, 30) // importance × 10: as high as this importance goes
        XCTAssertTrue(due[0].hot)
    }

    func testFadingAreaRoundTripsAndStartsDrafts() throws {
        let t = "2026-12-01T09:00:00.000Z"
        let rec = ExportArea(id: "d", parentId: nil, name: "Dusting", sortOrder: 0, defaultImportance: 3, archivedAt: nil,
                             createdAt: t, updatedAt: t, kind: .fading, everyDays: 4, doneAt: [t])
        let text = ExportCodec.encodeString(ExportFile(exportedAt: t, areas: [rec], checkIns: []))
        let back = try ExportCodec.decode(Data(text.utf8)).areas[0]
        XCTAssertEqual(back.kind, .fading)
        XCTAssertEqual(back.everyDays, 4)
        XCTAssertEqual(back.doneAt, [t])
        let tree = AreaTree([back.area])
        let six = back.area.doneAt[0].addingTimeInterval(6 * day)
        let d = CheckInDraft.new(tree: tree, base: nil, date: "2026-12-07", now: six)
        XCTAssertEqual(d.scores["d"], 8) // 2 days late of 4: 10 × (1 − 0.25) = 7.5, rounded
    }

    func testKeepingDropsOtherLeavesAndEmptiedBranches() throws {
        let tree = AreaTree([
            Area(id: "h", parentId: nil, name: "Home", sortOrder: 0, defaultImportance: 5),
            Area(id: "d", parentId: "h", name: "Dusting", sortOrder: 0, defaultImportance: 3, kind: .fading),
            Area(id: "c", parentId: "h", name: "Cosy", sortOrder: 1, defaultImportance: 3),
            Area(id: "w", parentId: nil, name: "Work", sortOrder: 1, defaultImportance: 4),
            Area(id: "f", parentId: "w", name: "Focus", sortOrder: 0, defaultImportance: 4),
        ])
        let tasks = tree.keeping { $0.kind == .fading }
        XCTAssertEqual(Set(tasks.areas.map(\.id)), ["h", "d"])
        XCTAssertEqual(tasks.level(nil).map(\.id), ["h"])
        let rated = tree.keeping { $0.kind != .fading }
        XCTAssertEqual(Set(rated.areas.map(\.id)), ["h", "c", "w", "f"])
    }
}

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

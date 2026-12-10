import Foundation
import XCTest
@testable import LifeWheelCore

/// The export file (spec/export-format.md), checked against spec/export-example.json read in place.
final class ExportFileTests: XCTestCase {
    static var exampleURL: URL {
        // <repo>/ios/LifeWheelCore/Tests/LifeWheelCoreTests/ExportFileTests.swift -> <repo>
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // LifeWheelCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // LifeWheelCore
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("spec")
            .appendingPathComponent("export-example.json")
    }

    func exampleData() throws -> Data {
        try Data(contentsOf: Self.exampleURL)
    }

    // MARK: The example file

    func testImportsExample() throws {
        let file = try ExportCodec.decode(exampleData())
        XCTAssertEqual(file.exportedAt, "2026-12-09T18:30:00Z")
        XCTAssertEqual(file.areas.count, 14)
        XCTAssertEqual(file.areas.filter { $0.archivedAt != nil }.count, 1)
        XCTAssertEqual(file.checkIns.count, 4)

        let tree = AreaTree(file.areas.map(\.area))
        XCTAssertEqual(tree.areas.count, 13)
        let sorted = CheckInOrder.sorted(file.checkIns.map(\.checkIn))
        XCTAssertEqual(sorted.map(\.date), ["2026-09-10", "2026-10-15", "2026-11-12", "2026-12-03"])
        // From spec/reference/scoring.mjs on this file (parents take their importance from their sub-areas).
        let expected = [5.43, 5.66, 5.86, 5.87]
        for (c, e) in zip(sorted, expected) {
            guard let o = tree.overall(c) else {
                XCTFail("no overall for \(c.date)")
                continue
            }
            XCTAssertEqual(o, e, accuracy: 0.005, "overall on \(c.date)")
        }
        XCTAssertEqual(Format.overall(tree.overall(sorted.last)), "5.9")
    }

    func testExampleRoundTripIsLossless() throws {
        let file = try ExportCodec.decode(exampleData())
        let again = try ExportCodec.decode(ExportCodec.encode(file))
        XCTAssertEqual(again, file)
    }

    /// The writer produces the same text as the reference generator (JSON.stringify with 2 spaces).
    func testWriterReproducesExampleText() throws {
        let data = try exampleData()
        let text = String(decoding: data, as: UTF8.self)
        let file = try ExportCodec.decode(data)
        XCTAssertEqual(ExportCodec.encodeString(file), text)
    }

    func testRoundTripOfUnusualValues() throws {
        let file = ExportFile(
            exportedAt: "2026-12-09T18:30:00Z",
            areas: [
                ExportArea(id: "b", parentId: nil, name: "Zed \"quoted\" \\ é 😀", sortOrder: 1, defaultImportance: 0,
                           archivedAt: nil, createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-02T00:00:00.123Z"),
                ExportArea(id: "a", parentId: nil, name: "Alpha", sortOrder: 0, defaultImportance: 5,
                           archivedAt: "2026-03-01T00:00:00Z", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z"),
                ExportArea(id: "c", parentId: "a", name: "Child", sortOrder: 0, defaultImportance: 3,
                           archivedAt: "2026-03-01T00:00:00Z", createdAt: "2026-01-01T00:00:00Z", updatedAt: "2026-01-01T00:00:00Z"),
            ],
            checkIns: [
                ExportCheckIn(id: "x", date: "2026-02-01", reflection: "Line one\nline two\ttab \u{01}", createdAt: "2026-02-01T10:00:00Z",
                              updatedAt: "2026-02-03T10:00:00Z", items: [
                                  ExportItem(areaId: "c", score: 0, importance: 5, note: nil),
                                  ExportItem(areaId: "a", score: nil, importance: 0, note: "note\r\n"),
                                  ExportItem(areaId: "b", score: 10, importance: 1, note: ""),
                              ]),
                ExportCheckIn(id: "w", date: "2026-01-15", reflection: "", createdAt: "2026-01-15T10:00:00Z",
                              updatedAt: "2026-01-15T10:00:00Z", items: []),
            ]
        )
        let again = try ExportCodec.decode(ExportCodec.encode(file))
        // Order is normalised on writing; the records themselves are unchanged.
        XCTAssertEqual(again, file.inWritingOrder())
        XCTAssertEqual(again.areas.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(again.checkIns.map(\.id), ["w", "x"])
        XCTAssertEqual(again.checkIns[1].items.map(\.areaId), ["a", "c", "b"])
        XCTAssertEqual(Set(again.areas), Set(file.areas))
        XCTAssertEqual(ExportCodec.encode(again), ExportCodec.encode(file))
    }

    func testEmptyFileRoundTrip() throws {
        let file = ExportFile(exportedAt: "2026-12-09T18:30:00Z", areas: [], checkIns: [])
        let text = ExportCodec.encodeString(file)
        XCTAssertEqual(text, """
        {
          "format": "life-wheel",
          "version": 1,
          "exportedAt": "2026-12-09T18:30:00Z",
          "areas": [],
          "checkIns": []
        }

        """)
        XCTAssertEqual(try ExportCodec.decode(Data(text.utf8)), file)
    }

    func testFileNameAndTimestamp() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
        // 2026-12-09T18:30:00Z is already Dec 10 in Kiritimati (UTC+14).
        let d = Date(timeIntervalSince1970: 1_796_841_000)
        XCTAssertEqual(ExportCodec.timestamp(d), "2026-12-09T18:30:00Z")
        XCTAssertEqual(ExportCodec.fileName(for: d, calendar: cal), "life-wheel-2026-12-10.json")
        XCTAssertEqual(ExportCodec.date(fromTimestamp: "2026-12-09T18:30:00Z"), d)
    }

    // MARK: Lenient reading

    func testLenientOnMissingOptionalFields() throws {
        let ok = """
        {"format":"life-wheel","version":1,"exportedAt":"2026-12-09T18:30:00Z","extra":true,
         "areas":[{"id":"a","parentId":null,"name":"  Health  ","defaultImportance":4,"unknown":1},
                  {"id":"b","name":"Work","defaultImportance":2}],
         "checkIns":[{"id":"c","date":"2028-02-29","items":[{"areaId":"a","importance":3}]}]}
        """
        let file = try ExportCodec.decode(Data(ok.utf8))
        XCTAssertEqual(file.areas[0].name, "Health")
        XCTAssertEqual(file.areas[0].sortOrder, 0)
        XCTAssertEqual(file.areas[1].sortOrder, 1)
        XCTAssertNil(file.areas[1].parentId)
        XCTAssertNil(file.areas[1].archivedAt)
        XCTAssertEqual(file.areas[1].createdAt, "2026-12-09T18:30:00Z")
        XCTAssertEqual(file.checkIns[0].reflection, "")
        XCTAssertEqual(file.checkIns[0].createdAt, "2026-12-09T18:30:00Z")
        XCTAssertEqual(file.checkIns[0].items, [ExportItem(areaId: "a", score: nil, importance: 3, note: nil)])
    }

    // MARK: Validation messages

    /// A valid file as a mutable JSON object, so each test can break one thing.
    private func validObject() -> [String: Any] {
        let health: [String: Any] = [
            "id": "a", "parentId": NSNull(), "name": "Health", "sortOrder": 0, "defaultImportance": 5,
            "archivedAt": NSNull(), "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-01-01T00:00:00Z",
        ]
        let sleep: [String: Any] = [
            "id": "b", "parentId": "a", "name": "Sleep", "sortOrder": 0, "defaultImportance": 4,
            "archivedAt": NSNull(), "createdAt": "2026-01-01T00:00:00Z", "updatedAt": "2026-01-01T00:00:00Z",
        ]
        let item1: [String: Any] = ["areaId": "a", "score": NSNull(), "importance": 5, "note": NSNull()]
        let item2: [String: Any] = ["areaId": "b", "score": 6, "importance": 4, "note": NSNull()]
        let checkIn: [String: Any] = [
            "id": "c", "date": "2026-02-01", "reflection": "", "createdAt": "2026-02-01T10:00:00Z",
            "updatedAt": "2026-02-01T10:00:00Z", "items": [item1, item2],
        ]
        let root: [String: Any] = [
            "format": "life-wheel",
            "version": 1,
            "exportedAt": "2026-12-09T18:30:00Z",
            "areas": [health, sleep],
            "checkIns": [checkIn],
        ]
        return root
    }

    private func decode(_ object: Any) throws -> ExportFile {
        let data = try JSONSerialization.data(withJSONObject: object)
        return try ExportCodec.decode(data)
    }

    private func assertRejected(_ object: Any, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try decode(object), file: file, line: line) { error in
            XCTAssertEqual((error as? ImportError)?.message, expected, file: file, line: line)
        }
    }

    private func withArea(_ index: Int, _ key: String, _ value: Any?) -> [String: Any] {
        var o = validObject()
        var areas = o["areas"] as! [[String: Any]]
        areas[index][key] = value
        o["areas"] = areas
        return o
    }

    private func withItem(_ index: Int, _ key: String, _ value: Any?) -> [String: Any] {
        var o = validObject()
        var checkIns = o["checkIns"] as! [[String: Any]]
        var items = checkIns[0]["items"] as! [[String: Any]]
        items[index][key] = value
        checkIns[0]["items"] = items
        o["checkIns"] = checkIns
        return o
    }

    private func withCheckIn(_ key: String, _ value: Any?) -> [String: Any] {
        var o = validObject()
        var checkIns = o["checkIns"] as! [[String: Any]]
        checkIns[0][key] = value
        o["checkIns"] = checkIns
        return o
    }

    private func with(_ key: String, _ value: Any?) -> [String: Any] {
        var o = validObject()
        o[key] = value
        return o
    }

    func testValidObjectIsAccepted() throws {
        let file = try decode(validObject())
        XCTAssertEqual(file.areas.count, 2)
        XCTAssertEqual(file.checkIns.first?.items.count, 2)
    }

    func testNotAnExport() {
        let msg = "This isn't a Life Wheel export file."
        XCTAssertThrowsError(try ExportCodec.decode(Data("not json".utf8))) { error in
            XCTAssertEqual((error as? ImportError)?.message, msg)
        }
        XCTAssertThrowsError(try ExportCodec.decode(Data("[1, 2]".utf8))) { error in
            XCTAssertEqual((error as? ImportError)?.message, msg)
        }
        assertRejected(with("format", "something-else"), msg)
        assertRejected(with("format", nil), msg)
    }

    func testNewerVersion() {
        assertRejected(with("version", 2), "This file is from a newer version of Life Wheel. Update the app and try again.")
    }

    func testAreasAndCheckInsMustBeArrays() {
        assertRejected(with("areas", nil), "The file is damaged: areas is missing or not a list.")
        let notAList: [String: Any] = ["id": "c"]
        assertRejected(with("checkIns", notAList), "The file is damaged: checkIns is missing or not a list.")
    }

    func testIds() {
        let msg = "The file is damaged: duplicate or missing id."
        assertRejected(withArea(1, "id", "a"), msg)
        assertRejected(withArea(0, "id", nil), msg)
        assertRejected(withArea(0, "id", ""), msg)
        assertRejected(withArea(0, "id", String(repeating: "x", count: 65)), msg)
        assertRejected(withCheckIn("id", 5), msg)
    }

    func testNames() {
        let msg = "The file is damaged: an area has no name."
        assertRejected(withArea(0, "name", "   "), msg)
        assertRejected(withArea(0, "name", nil), msg)
        assertRejected(withArea(0, "name", String(repeating: "n", count: 61)), msg)
    }

    func testParents() {
        let msg = "The file is damaged: an area's parent is missing."
        assertRejected(withArea(1, "parentId", "nope"), msg)
        assertRejected(withArea(0, "parentId", "a"), msg)
        assertRejected(withArea(0, "parentId", "b"), msg) // a -> b -> a
    }

    func testImportance() {
        let msg = "The file is damaged: importance out of range."
        assertRejected(withArea(0, "defaultImportance", 6), msg)
        assertRejected(withArea(0, "defaultImportance", 2.5), msg)
        assertRejected(withArea(0, "defaultImportance", nil), msg)
        assertRejected(withItem(0, "importance", -1), msg)
    }

    func testScore() {
        let msg = "The file is damaged: score out of range."
        assertRejected(withItem(1, "score", 11), msg)
        assertRejected(withItem(1, "score", 5.5), msg)
        assertRejected(withItem(1, "score", "7"), msg)
    }

    func testDate() {
        let msg = "The file is damaged: bad check-in date."
        assertRejected(withCheckIn("date", "2026-02-30"), msg)
        assertRejected(withCheckIn("date", "2026-2-01"), msg)
        assertRejected(withCheckIn("date", "2026-02-01T10:00:00Z"), msg)
        assertRejected(withCheckIn("date", nil), msg)
        XCTAssertTrue(ExportCodec.isCalendarDate("2028-02-29"))
        XCTAssertFalse(ExportCodec.isCalendarDate("2100-02-29"))
        XCTAssertTrue(ExportCodec.isCalendarDate("2000-02-29"))
    }

    func testItemAreas() {
        assertRejected(withItem(0, "areaId", "zzz"), "The file is damaged: a check-in refers to a missing area.")
    }
}

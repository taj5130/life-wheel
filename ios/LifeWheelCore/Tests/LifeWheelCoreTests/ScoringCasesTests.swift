import Foundation
import XCTest
@testable import LifeWheelCore

/// Checks the Swift scoring against spec/scoring-cases.json, read in place from the repository
/// (not copied), so the apps cannot drift from spec/reference/scoring.mjs.
final class ScoringCasesTests: XCTestCase {
    static var casesURL: URL {
        // <repo>/ios/LifeWheelCore/Tests/LifeWheelCoreTests/ScoringCasesTests.swift -> <repo>
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // LifeWheelCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // LifeWheelCore
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("spec")
            .appendingPathComponent("scoring-cases.json")
    }

    func loadCases() throws -> CaseFile {
        let data = try Data(contentsOf: Self.casesURL)
        return try JSONDecoder().decode(CaseFile.self, from: data)
    }

    func testCaseFileIsPresent() throws {
        let file = try loadCases()
        XCTAssertFalse(file.cases.isEmpty, "no cases in \(Self.casesURL.path)")
    }

    func testAllCases() throws {
        let file = try loadCases()
        let tol = file.tolerance
        var checked = 0

        for tc in file.cases {
            let tree = AreaTree(tc.areas)
            let sorted = CheckInOrder.sorted(tc.checkIns)
            XCTAssertEqual(sorted.map(\.id), tc.expect.checkInOrder, "\(tc.name): check-in order")

            for (i, exp) in tc.expect.perCheckIn.enumerated() {
                let ctx = "\(tc.name) / \(exp.checkInId)"
                guard i < sorted.count else { XCTFail("\(ctx): missing check-in"); continue }
                let c = sorted[i]
                let prev = i > 0 ? sorted[i - 1] : nil
                XCTAssertEqual(c.id, exp.checkInId, ctx)
                XCTAssertEqual(prev?.id, exp.previousId, "\(ctx): previous")
                XCTAssertEqual(CheckInOrder.previous(of: c.id, in: sorted)?.id, exp.previousId, "\(ctx): previous(of:)")

                assertClose(tree.overall(c), exp.overall, tol, "\(ctx): overall")

                // Scores of every active area.
                XCTAssertEqual(Set(tree.areas.map(\.id)), Set(exp.scores.keys), "\(ctx): scored areas")
                for (areaId, expected) in exp.scores {
                    guard let a = tree.byId[areaId] else { XCTFail("\(ctx): unknown area \(areaId)"); continue }
                    assertClose(tree.score(c, a), expected, tol, "\(ctx): score(\(areaId))")
                }

                // Importance of every active area (worked out for parents).
                XCTAssertEqual(Set(tree.areas.map(\.id)), Set(exp.importances.keys), "\(ctx): areas with importance")
                for (areaId, expected) in exp.importances {
                    guard let a = tree.byId[areaId] else { XCTFail("\(ctx): unknown area \(areaId)"); continue }
                    assertClose(tree.importance(c, a), expected, tol, "\(ctx): importance(\(areaId))")
                }

                // Wheel slices of every top-level area.
                XCTAssertEqual(tree.tops.map(\.id).sorted(), exp.slices.keys.sorted(), "\(ctx): slice tops")
                for (topId, expected) in exp.slices {
                    guard let a = tree.byId[topId] else { XCTFail("\(ctx): unknown top \(topId)"); continue }
                    let got = tree.leaves(c, a)
                    XCTAssertEqual(got.map(\.area.id), expected.map(\.leafId), "\(ctx): slices(\(topId)) ids")
                    for (g, e) in zip(got, expected) {
                        assertClose(g.share, e.share, tol, "\(ctx): slice \(topId)/\(e.leafId)")
                    }
                    let total = got.reduce(0) { $0 + $1.share }
                    XCTAssertEqual(total, 1, accuracy: 1e-9, "\(ctx): shares of \(topId) sum to 1")
                }

                // Focus rows and insights for every scope.
                for f in exp.focus {
                    let sctx = "\(ctx) / scope \(f.scope ?? "top")"
                    let rows = tree.focus(c, prev, scope: f.scope)
                    XCTAssertEqual(rows.map(\.areaId), f.rows.map(\.areaId), "\(sctx): order")
                    for (r, e) in zip(rows, f.rows) {
                        let rctx = "\(sctx) / \(e.areaId)"
                        XCTAssertEqual(r.branchId, e.branchId, "\(rctx): branch")
                        assertClose(r.score, e.score, tol, "\(rctx): score")
                        assertClose(r.importance, e.importance, tol, "\(rctx): importance")
                        assertClose(r.priority, e.priority, tol, "\(rctx): priority")
                        assertClose(r.scoreChange, e.scoreChange, tol, "\(rctx): scoreChange")
                        assertClose(r.importanceChange, e.importanceChange, tol, "\(rctx): importanceChange")
                        XCTAssertEqual(r.hot, e.hot, "\(rctx): hot")
                        XCTAssertEqual(r.warm, e.warm, "\(rctx): warm")
                    }

                    let ins = tree.insights(c, prev, scope: f.scope)
                    XCTAssertEqual(ins.map(\.kind), f.insights.map(\.kind), "\(sctx): insight kinds")
                    for (g, e) in zip(ins, f.insights) {
                        let ictx = "\(sctx) / insight \(e.kind) \(e.areaId)"
                        XCTAssertEqual(g.areaId, e.areaId, ictx)
                        switch g {
                        case let .lowImportanceHighScore(_, score, importance):
                            assertClose(score, e.score, tol, "\(ictx): score")
                            assertClose(importance, e.importance, tol, "\(ictx): importance")
                        case let .importanceRoseScoreDidNot(_, fromImportance, toImportance, fromScore, toScore):
                            assertClose(fromImportance, e.fromImportance, tol, "\(ictx): fromImportance")
                            assertClose(toImportance, e.toImportance, tol, "\(ictx): toImportance")
                            assertClose(fromScore, e.fromScore, tol, "\(ictx): fromScore")
                            assertClose(toScore, e.toScore, tol, "\(ictx): toScore")
                        }
                    }
                }
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }

    private func assertClose(_ got: Double?, _ expected: Double?, _ tol: Double, _ msg: String, file: StaticString = #filePath, line: UInt = #line) {
        switch (got, expected) {
        case (nil, nil):
            return
        case let (g?, e?):
            XCTAssertLessThanOrEqual(abs(g - e), tol, "\(msg): got \(g), expected \(e)", file: file, line: line)
        default:
            XCTFail("\(msg): got \(String(describing: got)), expected \(String(describing: expected))", file: file, line: line)
        }
    }
}

// MARK: - The case file's shape (see spec/reference/generate-cases.mjs)

struct CaseFile: Decodable {
    let tolerance: Double
    let cases: [ScoringCase]
}

struct ScoringCase: Decodable {
    let name: String
    let areas: [Area]
    let checkIns: [CheckIn]
    let expect: Expectation
}

struct Expectation: Decodable {
    let checkInOrder: [String]
    let perCheckIn: [PerCheckIn]
}

struct PerCheckIn: Decodable {
    let checkInId: String
    let previousId: String?
    let overall: Double?
    let scores: [String: Double?]
    let importances: [String: Double]
    let slices: [String: [SlicePair]]
    let focus: [FocusExpectation]
}

/// `["leafId", share]`
struct SlicePair: Decodable {
    let leafId: String
    let share: Double

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        leafId = try c.decode(String.self)
        share = try c.decode(Double.self)
    }
}

struct FocusExpectation: Decodable {
    let scope: String?
    let rows: [RowExpectation]
    let insights: [InsightExpectation]
}

struct RowExpectation: Decodable {
    let areaId: String
    let branchId: String
    let score: Double?
    let importance: Double
    let priority: Double
    let scoreChange: Double?
    let importanceChange: Double
    let hot: Bool
    let warm: Bool
}

struct InsightExpectation: Decodable {
    let kind: String
    let areaId: String
    let score: Double?
    let importance: Double?
    let fromImportance: Double?
    let toImportance: Double?
    let fromScore: Double?
    let toScore: Double?
}

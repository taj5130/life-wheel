import Foundation
import XCTest
@testable import LifeWheelCore

final class TasksTests: XCTestCase {
    func testUrgencyCurve() {
        XCTAssertNil(Tasks.urgency(due: nil, today: "2026-12-12"))
        XCTAssertEqual(Tasks.urgency(due: "2027-01-10", today: "2026-12-12"), 0)
        XCTAssertEqual(Tasks.urgency(due: "2026-12-12", today: "2026-12-12"), 10)
        XCTAssertEqual(Tasks.urgency(due: "2026-12-01", today: "2026-12-12"), 10)
        let soon = Tasks.urgency(due: "2026-12-15", today: "2026-12-12")!
        let later = Tasks.urgency(due: "2026-12-22", today: "2026-12-12")!
        XCTAssertGreaterThan(soon, later)
        XCTAssertGreaterThan(later, 0)
    }

    func testTaskPriorityFromAreaAndDueDate() {
        let health = Area(id: "h", parentId: nil, name: "Health", sortOrder: 0, defaultImportance: 4)
        var sleep = Area(id: "s", parentId: "h", name: "Sleep", sortOrder: 0, defaultImportance: 4)
        sleep.tasks = [AreaTask(id: "t1", title: "New pillow"),
                       AreaTask(id: "t2", title: "Doctor", due: "2026-12-12")]
        let tree = AreaTree([health, sleep])
        let c = CheckIn(id: "c", date: "2026-12-10", createdAt: "", items: ["s": CheckInItem(score: 7, importance: 4)])
        let rows = tree.taskRows(c, today: "2026-12-12")
        XCTAssertEqual(rows.map(\.id), ["t2", "t1"])
        XCTAssertEqual(rows[1].priority, 4 * 3, accuracy: 0.001) // the area's own priority
        XCTAssertEqual(rows[0].priority, 4 * 10, accuracy: 0.001) // due today
        XCTAssertEqual(rows[0].branchId, "h")
        XCTAssertEqual(tree.taskRows(c, scope: "h", today: "2026-12-12").first?.branchId, "s")
    }

    func testExportRoundTrip() throws {
        let a = ExportArea(id: "a", parentId: nil, name: "Home", sortOrder: 0, defaultImportance: 3,
                           archivedAt: nil, createdAt: "2026-12-12T00:00:00Z", updatedAt: "2026-12-12T00:00:00Z",
                           tasks: [AreaTask(id: "t", title: "Fix tap", due: "2026-12-20")])
        XCTAssertEqual(a.area.tasks.first?.due, "2026-12-20")
    }
}

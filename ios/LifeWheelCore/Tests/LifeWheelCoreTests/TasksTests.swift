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
        sleep.allTasks = [AreaTask(id: "t1", title: "New pillow"),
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

    func testOwnImportanceStandsInForTheArea() throws {
        let health = Area(id: "h", parentId: nil, name: "Health", sortOrder: 0, defaultImportance: 4)
        var sleep = Area(id: "s", parentId: "h", name: "Sleep", sortOrder: 0, defaultImportance: 4)
        sleep.allTasks = [AreaTask(id: "plain", title: "New pillow"),
                          AreaTask(id: "big", title: "Sleep study", importance: 5),
                          AreaTask(id: "small", title: "Night light", importance: 1)]
        let tree = AreaTree([health, sleep])
        let c = CheckIn(id: "c", date: "2026-12-10", createdAt: "", items: ["s": CheckInItem(score: 7, importance: 4)])
        let rows = tree.taskRows(c, today: "2026-12-12")
        XCTAssertEqual(rows.map(\.id), ["big", "plain", "small"])
        XCTAssertEqual(rows.map(\.priority), [15, 12, 3])
        XCTAssertEqual(AreaTask(id: "x", title: "x", importance: 9).importance, 5)

        let a = ExportArea(id: "a", parentId: nil, name: "Home", sortOrder: 0, defaultImportance: 3,
                           archivedAt: nil, createdAt: "2026-12-12T00:00:00Z", updatedAt: "2026-12-12T00:00:00Z",
                           tasks: sleep.allTasks)
        let back = try ExportCodec.decode(ExportCodec.encode(ExportFile(exportedAt: "2026-12-12T00:00:00Z", areas: [a], checkIns: [])))
        XCTAssertEqual(back.areas.first?.tasks.map(\.importance), [nil, 5, 1])
        let stored = try JSONDecoder().decode([AreaTask].self, from: JSONEncoder().encode(sleep.allTasks))
        XCTAssertEqual(stored, sleep.allTasks)
    }

    func testExportRoundTrip() throws {
        let a = ExportArea(id: "a", parentId: nil, name: "Home", sortOrder: 0, defaultImportance: 3,
                           archivedAt: nil, createdAt: "2026-12-12T00:00:00Z", updatedAt: "2026-12-12T00:00:00Z",
                           tasks: [AreaTask(id: "t", title: "Fix tap", due: "2026-12-20"),
                                   AreaTask(id: "u", title: "New kitchen", term: .long),
                                   AreaTask(id: "v", title: "Paint the hall", due: "2027-03-01", term: .medium)])
        XCTAssertEqual(a.area.tasks.first?.due, "2026-12-20")
        let data = ExportCodec.encode(ExportFile(exportedAt: "2026-12-12T00:00:00Z", areas: [a], checkIns: []))
        let text = String(decoding: data, as: UTF8.self)
        // A short-term task is written as it was before there were terms.
        XCTAssertEqual(text.components(separatedBy: "\"term\"").count - 1, 2)
        let back = try ExportCodec.decode(data)
        XCTAssertEqual(back.areas.first?.tasks, a.tasks)
        XCTAssertEqual(back.areas.first?.tasks.map(\.term), [.short, .long, .medium])
        XCTAssertTrue(ExportCodec.reproduces(data))
        // A term this version does not know reads as short term, and the file as one it cannot write back.
        let newer = Data(text.replacingOccurrences(of: "\"long\"", with: "\"someday\"").utf8)
        XCTAssertEqual(try ExportCodec.decode(newer).areas.first?.tasks.map(\.term), [.short, .short, .medium])
        XCTAssertFalse(ExportCodec.reproduces(newer))
    }

    func testOnlyShortTermTasksRankUntilTheOthersComeDue() {
        let health = Area(id: "h", parentId: nil, name: "Health", sortOrder: 0, defaultImportance: 4)
        var sleep = Area(id: "s", parentId: "h", name: "Sleep", sortOrder: 0, defaultImportance: 4)
        sleep.allTasks = [AreaTask(id: "now", title: "New pillow"),
                       AreaTask(id: "someday", title: "Sleep study", term: .long),
                       AreaTask(id: "later", title: "Blackout blinds", term: .medium),
                       AreaTask(id: "laterFar", title: "New mattress", due: "2027-06-01", term: .medium),
                       AreaTask(id: "laterSoon", title: "Book the check-up", due: "2026-12-15", term: .medium),
                       AreaTask(id: "somedayOverdue", title: "Renew the prescription", due: "2026-12-01", term: .long)]
        var food = Area(id: "f", parentId: "h", name: "Food", sortOrder: 1, defaultImportance: 5)
        food.allTasks = [AreaTask(id: "cook", title: "Cooking course", term: .medium)]
        let tree = AreaTree([health, sleep, food])
        let c = CheckIn(id: "c", date: "2026-12-10", createdAt: "", items: [
            "s": CheckInItem(score: 7, importance: 4), "f": CheckInItem(score: 4, importance: 5)])
        let today = "2026-12-12"

        let rows = tree.taskRows(c, today: today)
        // Overdue first (importance × 10), then the one due in three days, which has only its due
        // date to rank by (4 × about 4.6), then the short-term one with its area (4 × 3).
        XCTAssertEqual(rows.map(\.id), ["somedayOverdue", "laterSoon", "now"])
        XCTAssertEqual(rows[0].priority, 40, accuracy: 0.001)
        XCTAssertEqual(rows[1].priority, 4 * Tasks.urgency(due: "2026-12-15", today: today)!, accuracy: 0.001)
        XCTAssertEqual(rows[2].priority, 12, accuracy: 0.001)

        // The rest wait: medium before long, the area that needs most work first (Food: 5 × 6),
        // then by due date.
        let waiting = tree.waitingTaskRows(c, today: today)
        XCTAssertEqual(waiting.map(\.id), ["cook", "laterFar", "later", "someday"])
        XCTAssertEqual(tree.waitingTaskRows(c, scope: "s", today: today).map(\.id), ["laterFar", "later", "someday"])
        // Nothing is in both lists or in neither.
        XCTAssertEqual(Set(rows.map(\.id)).union(waiting.map(\.id)).count, 7)

        // On the day a waiting one's two weeks start, it joins the ranked list at the bottom.
        XCTAssertFalse(sleep.tasks[3].ranks(today: "2027-05-18"))
        XCTAssertTrue(sleep.tasks[3].ranks(today: "2027-05-19"))
        XCTAssertEqual(tree.taskRows(c, today: "2027-05-19").last?.id, "laterFar")
    }

    func testStepsOfATask() throws {
        let t1 = "2026-12-10T09:00:00Z", t2 = "2026-12-14T18:30:00Z"
        var task = AreaTask(id: "t", title: "Buy a house", term: .long)
        XCTAssertNil(task.progress)
        XCTAssertNil(task.nextStep)
        XCTAssertNil(task.nextStepPlace)
        XCTAssertNil(task.allStepsDone)
        XCTAssertEqual(task.nextTitle, "Buy a house")
        task.steps = [TaskStep(id: "a", title: "Save a deposit", doneAt: t1),
                      TaskStep(id: "b", title: "Get a mortgage quote"),
                      TaskStep(id: "c", title: "View houses")]
        XCTAssertEqual(task.progress, "1 of 3")
        XCTAssertEqual(task.nextStep?.id, "b")
        XCTAssertEqual(task.nextTitle, "Get a mortgage quote")
        XCTAssertEqual(task.nextStepPlace, "Step 2 of 3")
        XCTAssertNil(task.allStepsDone)

        // Ticked out of order: the next one is still the first that is left.
        task.setStep("c", doneAt: t2)
        XCTAssertEqual(task.progress, "2 of 3")
        XCTAssertEqual(task.nextStep?.id, "b")
        // Ticking again keeps the first time; unticking clears it; an unknown step changes nothing.
        task.setStep("a", doneAt: t2)
        XCTAssertEqual(task.steps[0].doneAt, t1)
        task.setStep("c", doneAt: nil)
        XCTAssertFalse(task.steps[2].done)
        let before = task
        task.setStep("nope", doneAt: t2)
        XCTAssertEqual(task, before)

        // Moving: one place at a time, and not past either end.
        task.moveStep("c", by: -1)
        XCTAssertEqual(task.steps.map(\.id), ["a", "c", "b"])
        XCTAssertEqual(task.nextStep?.id, "c")
        task.moveStep("a", by: -1)
        task.moveStep("b", by: 1)
        XCTAssertEqual(task.steps.map(\.id), ["a", "c", "b"])
        task.moveStep("c", by: 1)
        XCTAssertEqual(task.steps.map(\.id), ["a", "b", "c"])

        // All done: the task itself is what is left to tick off.
        task.setStep("b", doneAt: t2)
        task.setStep("c", doneAt: t2)
        XCTAssertEqual(task.progress, "3 of 3")
        XCTAssertNil(task.nextStep)
        XCTAssertNil(task.nextStepPlace)
        XCTAssertEqual(task.nextTitle, "Buy a house")
        XCTAssertEqual(task.allStepsDone, "All 3 steps done")
        XCTAssertEqual(AreaTask(id: "o", title: "One", steps: [TaskStep(id: "s", title: "S", doneAt: t1)]).allStepsDone, "Its one step is done")

        // Stored: `doneAt` only for a done step, `steps` only when there are any.
        task.setStep("c", doneAt: nil)
        let plain = AreaTask(id: "p", title: "Plain")
        let data = try JSONEncoder().encode([task, plain])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(text.components(separatedBy: "\"doneAt\"").count - 1, 2)
        XCTAssertEqual(text.components(separatedBy: "\"steps\"").count - 1, 1)
        XCTAssertEqual(try JSONDecoder().decode([AreaTask].self, from: data), [task, plain])
        // A step that cannot be read is left out, and a done time that is not one is ignored; the
        // task and its other steps are kept.
        let odd = Data(#"[{"id":"t","title":"Buy a house","steps":[{"id":"a","title":"One","doneAt":"2026-12-10T09:00:00Z"},{"title":"No id"},7,{"id":"b","title":"Two","doneAt":"yesterday"},{"id":"c","title":"Three","doneAt":5}]},{"id":"u","title":"Steps not a list","steps":"x"}]"#.utf8)
        let read = try JSONDecoder().decode([AreaTask].self, from: odd)
        XCTAssertEqual(read.map(\.id), ["t", "u"])
        XCTAssertEqual(read[0].steps, [TaskStep(id: "a", title: "One", doneAt: t1), TaskStep(id: "b", title: "Two"), TaskStep(id: "c", title: "Three")])
        XCTAssertEqual(read[1].steps, [])

        // Exported and read back the same, and a file with steps is one this version writes back.
        let a = ExportArea(id: "a", parentId: nil, name: "Money", sortOrder: 0, defaultImportance: 3,
                           archivedAt: nil, createdAt: "2026-12-12T00:00:00Z", updatedAt: "2026-12-12T00:00:00Z",
                           tasks: [task, plain])
        let file = ExportCodec.encode(ExportFile(exportedAt: "2026-12-12T00:00:00Z", areas: [a], checkIns: []))
        XCTAssertEqual(try ExportCodec.decode(file).areas.first?.tasks, [task, plain])
        XCTAssertTrue(ExportCodec.reproduces(file))
        // In a file, too, a step without a title is dropped and a bad done time ignored.
        let edited = String(decoding: file, as: UTF8.self)
            .replacingOccurrences(of: "\"title\": \"View houses\"", with: "\"title\": \"\"")
            .replacingOccurrences(of: "\"doneAt\": \"\(t2)\"", with: "\"doneAt\": \"soon\"")
        let lenient = try ExportCodec.decode(Data(edited.utf8)).areas.first?.tasks.first
        XCTAssertEqual(lenient?.steps, [TaskStep(id: "a", title: "Save a deposit", doneAt: t1), TaskStep(id: "b", title: "Get a mortgage quote")])
    }

    func testTickedTasksAreKeptAsDone() throws {
        let t1 = "2026-12-10T09:00:00Z", t2 = "2026-12-12T18:30:00Z", t3 = "2026-12-14T08:00:00Z"
        let health = Area(id: "h", parentId: nil, name: "Health", sortOrder: 0, defaultImportance: 4)
        var sleep = Area(id: "s", parentId: "h", name: "Sleep", sortOrder: 0, defaultImportance: 4)
        sleep.allTasks = [
            AreaTask(id: "old", title: "New pillow", doneAt: t1),
            AreaTask(id: "open", title: "Blackout blinds"),
            AreaTask(id: "new", title: "Book the check-up", due: "2026-12-01", doneAt: t3),
            AreaTask(id: "later", title: "Sleep study", term: .long),
            AreaTask(id: "project", title: "Sort the bedroom", steps: [
                TaskStep(id: "a", title: "Clear the floor", doneAt: t2), TaskStep(id: "b", title: "Move the bed")]),
            AreaTask(id: "finished", title: "Fix the window", steps: [
                TaskStep(id: "c", title: "Buy putty", doneAt: t1), TaskStep(id: "d", title: "Fill the gap", doneAt: t2)], doneAt: t2),
        ]
        // The ones to do, in their order, and the done ones, the latest first.
        XCTAssertEqual(sleep.tasks.map(\.id), ["open", "later", "project"])
        XCTAssertEqual(sleep.doneTasks.map(\.id), ["new", "finished", "old"])

        // Done tasks are in neither list of the focus section, even one that was overdue.
        let tree = AreaTree([health, sleep])
        let c = CheckIn(id: "c", date: "2026-12-10", createdAt: "", items: ["s": CheckInItem(score: 7, importance: 4)])
        XCTAssertEqual(tree.taskRows(c, today: "2026-12-14").map(\.id), ["open", "project"])
        XCTAssertEqual(tree.waitingTaskRows(c, today: "2026-12-14").map(\.id), ["later"])

        // What was done in a stretch of time: after its start, up to its end, the latest first. A
        // task finished in it stands for its steps; a step of a task still open is listed itself.
        func at(_ s: String) -> Date { ExportCodec.date(fromTimestamp: s)! }
        XCTAssertEqual(tree.done(after: nil, until: nil).map(\.id), ["new", "project/a", "finished", "old"])
        XCTAssertEqual(tree.done(after: at(t1), until: nil).map(\.id), ["new", "project/a", "finished"])
        XCTAssertEqual(tree.done(after: at(t1), until: at(t2)).map(\.id), ["project/a", "finished"])
        XCTAssertEqual(tree.done(after: at(t3), until: nil).map(\.id), [])
        // Before the task itself was finished, its steps are what was done.
        XCTAssertEqual(tree.done(after: nil, until: at(t1)).map(\.id), ["old", "finished/c"])
        let step = tree.done(after: at(t1), until: at(t2))[0]
        XCTAssertEqual(step.title, "Clear the floor")
        XCTAssertEqual(step.taskTitle, "Sort the bedroom")
        XCTAssertEqual(step.areaId, "s")
        XCTAssertNil(tree.done(after: at(t1), until: at(t2))[1].taskTitle)

        // Stored: `doneAt` only for a done task; one that is not a timestamp is ignored.
        let data = try JSONEncoder().encode(sleep.allTasks)
        XCTAssertEqual(try JSONDecoder().decode([AreaTask].self, from: data), sleep.allTasks)
        let plain = String(decoding: try JSONEncoder().encode([AreaTask(id: "p", title: "Plain")]), as: UTF8.self)
        XCTAssertFalse(plain.contains("doneAt"))
        let odd = Data(#"[{"id":"x","title":"Bad time","doneAt":"last week"},{"id":"y","title":"Number","doneAt":3}]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([AreaTask].self, from: odd).map(\.done), [false, false])

        // Exported and read back the same; the area in memory keeps them all.
        let a = ExportArea(id: "s", parentId: nil, name: "Sleep", sortOrder: 0, defaultImportance: 4,
                           archivedAt: nil, createdAt: "2026-12-12T00:00:00Z", updatedAt: "2026-12-12T00:00:00Z",
                           tasks: sleep.allTasks)
        let file = ExportCodec.encode(ExportFile(exportedAt: "2026-12-12T00:00:00Z", areas: [a], checkIns: []))
        let back = try ExportCodec.decode(file).areas[0]
        XCTAssertEqual(back.tasks, sleep.allTasks)
        XCTAssertEqual(back.area.allTasks, sleep.allTasks)
        XCTAssertEqual(back.area.tasks.map(\.id), ["open", "later", "project"])
        XCTAssertTrue(ExportCodec.reproduces(file))
        let edited = String(decoding: file, as: UTF8.self).replacingOccurrences(of: "\"doneAt\": \"\(t3)\"", with: "\"doneAt\": \"soon\"")
        XCTAssertEqual(try ExportCodec.decode(Data(edited.utf8)).areas[0].area.tasks.map(\.id), ["open", "new", "later", "project"])

        // An area keeps its done tasks through its own coding (the widget's snapshot).
        let coded = try JSONDecoder().decode(Area.self, from: JSONEncoder().encode(sleep))
        XCTAssertEqual(coded.allTasks, sleep.allTasks)
    }

    func testTermIsStoredOnlyWhenItIsNotShort() throws {
        let tasks = [AreaTask(id: "a", title: "One", due: "2026-12-20"), AreaTask(id: "b", title: "Two", term: .medium)]
        let data = try JSONEncoder().encode(tasks)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(text.components(separatedBy: "term").count - 1, 1)
        XCTAssertEqual(try JSONDecoder().decode([AreaTask].self, from: data), tasks)
        // Tasks stored before there were terms, and terms that are not known or not text.
        let old = Data(#"[{"id":"a","title":"One","due":"2026-12-20"},{"id":"b","title":"Two","term":"someday"},{"id":"c","title":"Three","term":3},{"id":"d","title":"Four","term":"long"}]"#.utf8)
        let read = try JSONDecoder().decode([AreaTask].self, from: old)
        XCTAssertEqual(read.map(\.term), [.short, .short, .short, .long])
        XCTAssertEqual(read.first?.due, "2026-12-20")
    }
}

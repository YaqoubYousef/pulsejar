import XCTest
@testable import PulseJarCore

final class RunningBalanceTests: XCTestCase {
    private func step(_ seconds: TimeInterval, _ change: Decimal, created: TimeInterval = 0) -> RunningBalance.Step {
        .init(id: UUID(), date: Date(timeIntervalSince1970: seconds), createdAt: Date(timeIntervalSince1970: created), change: change)
    }

    func testWalksOldestFirstWhateverTheInputOrder() {
        let first = step(10, 500)
        let second = step(20, -30)
        let changes = RunningBalance.changes(opening: 64, steps: [second, first])
        XCTAssertEqual(changes[first.id], BalanceChange(before: 64, after: 564))
        XCTAssertEqual(changes[second.id], BalanceChange(before: 564, after: 534))
    }

    func testSameMomentKeepsRecordingOrder() {
        let later = step(10, -5, created: 2)
        let earlier = step(10, 20, created: 1)
        let changes = RunningBalance.changes(opening: 0, steps: [later, earlier])
        XCTAssertEqual(changes[earlier.id], BalanceChange(before: 0, after: 20))
        XCTAssertEqual(changes[later.id], BalanceChange(before: 20, after: 15))
    }

    func testCancelledTransactionChangesNothing() {
        let cancelled = step(10, 0)
        XCTAssertEqual(RunningBalance.changes(opening: 7, steps: [cancelled])[cancelled.id], BalanceChange(before: 7, after: 7))
    }
}

import XCTest
@testable import PulseJarCore

final class PeriodTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Amman")!
        calendar.firstWeekday = 7 // Saturday, as in Jordan
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testMonthCoversItsDaysOnly() {
        let period = Period(.month, containing: date(2026, 12, 6, 22), calendar: calendar)
        XCTAssertEqual(period.start, date(2026, 12, 1))
        XCTAssertEqual(period.end, date(2027, 1, 1))
        XCTAssertTrue(period.contains(date(2026, 12, 31, 23)))
        XCTAssertFalse(period.contains(date(2027, 1, 1)))
        XCTAssertEqual(period.days(calendar: calendar).count, 31)
    }

    func testMonthGridStartsOnTheCalendarsFirstWeekday() {
        // 1 December 2026 is a Tuesday: Sat, Sun and Mon are blank.
        let period = Period(.month, containing: date(2026, 12, 6), calendar: calendar)
        XCTAssertEqual(period.leadingBlanks(calendar: calendar), 3)
    }

    func testWeekStartsOnSaturday() {
        let period = Period(.week, containing: date(2026, 12, 6), calendar: calendar)
        XCTAssertEqual(period.start, date(2026, 12, 5))
        XCTAssertEqual(period.end, date(2026, 12, 12))
    }

    func testShiftingCrossesYears() {
        let december = Period(.month, containing: date(2026, 12, 31), calendar: calendar)
        XCTAssertEqual(december.shifted(by: 1, calendar: calendar).start, date(2027, 1, 1))
        XCTAssertEqual(december.shifted(by: -10, calendar: calendar).start, date(2026, 2, 1))
        let year = Period(.year, containing: date(2027, 1, 1), calendar: calendar)
        XCTAssertEqual(year.shifted(by: -1, calendar: calendar).start, date(2026, 1, 1))
    }

    func testCustomRangeIncludesBothEndsInAnyOrder() {
        let period = Period(from: date(2026, 12, 10, 15), through: date(2026, 12, 6, 9), calendar: calendar)
        XCTAssertEqual(period.start, date(2026, 12, 6))
        XCTAssertEqual(period.end, date(2026, 12, 11))
        XCTAssertEqual(period.dayCount(calendar: calendar), 5)
    }

    func testCustomRangeShiftsByItsLength() {
        let period = Period(from: date(2026, 12, 6), through: date(2026, 12, 10), calendar: calendar)
        let previous = period.shifted(by: -1, calendar: calendar)
        XCTAssertEqual(previous.start, date(2026, 12, 1))
        XCTAssertEqual(previous.end, period.start)
    }
}

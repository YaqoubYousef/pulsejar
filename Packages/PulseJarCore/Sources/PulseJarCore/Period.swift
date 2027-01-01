import Foundation

public enum PeriodUnit: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, year, custom

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }

    var component: Calendar.Component? {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        case .custom: return nil
        }
    }
}

/// A span of whole days: a calendar day, week, month or year, or a custom range.
public struct Period: Equatable, Sendable {
    public private(set) var unit: PeriodUnit
    /// First moment of the first day.
    public private(set) var start: Date
    /// First moment after the last day.
    public private(set) var end: Date

    /// The calendar period holding `date`. For `custom`, the single day.
    public init(_ unit: PeriodUnit, containing date: Date, calendar: Calendar) {
        self.unit = unit
        let interval = calendar.dateInterval(of: unit.component ?? .day, for: date)
        start = interval?.start ?? calendar.startOfDay(for: date)
        end = interval?.end ?? date
    }

    /// Every day from `first` to `last`, both included, whichever comes first.
    public init(from first: Date, through last: Date, calendar: Calendar) {
        unit = .custom
        start = calendar.startOfDay(for: min(first, last))
        let lastDay = calendar.startOfDay(for: max(first, last))
        end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// The last day, at its first moment.
    public func lastDay(calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -1, to: end) ?? start
    }

    public func dayCount(calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// The period `offset` steps away. Custom ranges move by their own length.
    public func shifted(by offset: Int, calendar: Calendar) -> Period {
        if let component = unit.component {
            let date = calendar.date(byAdding: component, value: offset, to: start) ?? start
            return Period(unit, containing: date, calendar: calendar)
        }
        let days = dayCount(calendar: calendar) * offset
        let first = calendar.date(byAdding: .day, value: days, to: start) ?? start
        let last = calendar.date(byAdding: .day, value: days, to: lastDay(calendar: calendar)) ?? first
        return Period(from: first, through: last, calendar: calendar)
    }

    /// The first moment of every day in the period.
    public func days(calendar: Calendar) -> [Date] {
        (0..<max(0, dayCount(calendar: calendar))).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// Empty cells before the 1st when the period is drawn as a grid of weeks.
    public func leadingBlanks(calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
    }
}

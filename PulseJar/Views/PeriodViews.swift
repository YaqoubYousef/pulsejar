import PulseJarCore
import SwiftUI

extension Period {
    var title: String {
        let calendar = Calendar.current
        let last = lastDay(calendar: calendar)
        switch unit {
        case .day:
            if calendar.isDateInToday(start) {
                return "Today"
            }
            if calendar.isDateInYesterday(start) {
                return "Yesterday"
            }
            return start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        case .month:
            return start.formatted(.dateTime.month(.wide).year())
        case .year:
            return start.formatted(.dateTime.year())
        case .week, .custom:
            return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
        }
    }

    /// "last month", "the 5 days before"
    var previousTitle: String {
        switch unit {
        case .day: return "the day before"
        case .week: return "the week before"
        case .month: return "the month before"
        case .year: return "the year before"
        case .custom:
            let days = dayCount(calendar: .current)
            return days == 1 ? "the day before" : "the \(days) days before"
        }
    }
}

/// Chooses day, week, month, year or a custom range, and steps through them.
struct PeriodPicker: View {
    @Binding var period: Period
    var units: [PeriodUnit] = PeriodUnit.allCases

    var body: some View {
        VStack(spacing: 10) {
            Picker("Period", selection: unit) {
                ForEach(units) { unit in
                    Text(unit.title).tag(unit)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                arrow("chevron.left", label: "Previous", offset: -1)
                Spacer(minLength: 4)
                if period.unit == .custom {
                    DatePicker("From", selection: first, displayedComponents: .date)
                        .labelsHidden()
                    Text("–")
                        .accessibilityHidden(true)
                    DatePicker("To", selection: last, displayedComponents: .date)
                        .labelsHidden()
                } else {
                    Text(period.title)
                        .font(.headline)
                }
                Spacer(minLength: 4)
                arrow("chevron.right", label: "Next", offset: 1)
            }
        }
    }

    private func arrow(_ icon: String, label: String, offset: Int) -> some View {
        Button {
            withAnimation(.snappy) { period = period.shifted(by: offset, calendar: .current) }
        } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var unit: Binding<PeriodUnit> {
        Binding(get: { period.unit }, set: { unit in
            if unit == .custom {
                // Start from what was on screen, then let the dates be changed.
                period = Period(from: period.start, through: period.lastDay(calendar: .current), calendar: .current)
            } else {
                // Prefer today when it is inside the period being left, e.g. year → month.
                let anchor = period.contains(.now) ? Date.now : period.start
                period = Period(unit, containing: anchor, calendar: .current)
            }
        })
    }

    private var first: Binding<Date> {
        Binding(get: { period.start }, set: { date in
            period = Period(from: date, through: max(date, period.lastDay(calendar: .current)), calendar: .current)
        })
    }

    private var last: Binding<Date> {
        Binding(get: { period.lastDay(calendar: .current) }, set: { date in
            period = Period(from: min(date, period.start), through: date, calendar: .current)
        })
    }
}

/// Says that some entries are left out of a JOD total.
struct MissingRatesNote: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Label(
                "\(count) \(count == 1 ? "transaction isn't" : "transactions aren't") counted: set the account's JOD value.",
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

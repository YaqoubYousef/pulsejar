import PulseJarCore
import SwiftData
import SwiftUI

/// Income and spending of a span of time, in JOD.
struct MoneyFlow {
    var income: Decimal = 0
    var expenses: Decimal = 0
    var missingRates = 0
    var count = 0

    var net: Decimal { income - expenses }

    /// Counts income and expenses. Transfers, debts, adjustments and reversed entries only add to `count`.
    mutating func add(_ entry: LedgerEntry) {
        count += 1
        guard entry.status != .reversed, entry.kind == .income || entry.kind == .expense else {
            return
        }
        guard let amount = entry.jodAmount else {
            missingRates += 1
            return
        }
        if entry.kind == .income {
            income += amount
        } else {
            expenses += amount
        }
    }

    init(_ entries: [LedgerEntry] = []) {
        for entry in entries {
            add(entry)
        }
    }
}

/// The Transactions tab: the searchable list, or the same transactions on a calendar.
struct TransactionsView: View {
    private enum Mode: String {
        case list, calendar
    }

    @AppStorage("transactionsMode") private var mode: Mode = .list

    var body: some View {
        Group {
            switch mode {
            case .list: EntriesView()
            case .calendar: CalendarView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $mode) {
                    Text("List").tag(Mode.list)
                    Text("Calendar").tag(Mode.calendar)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)
            }
        }
    }
}

struct CalendarView: View {
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @State private var period = Period(.month, containing: .now, calendar: .current)
    @State private var addingEntry = false
    @State private var openedDay: Date?

    private let calendar = Calendar.current

    var body: some View {
        let inPeriod = entries.filter { period.contains($0.date) }
        let flow = MoneyFlow(inPeriod)

        List {
            Section {
                PeriodPicker(period: $period, units: [.day, .week, .month, .year])
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                FlowSummary(flow: flow)
            } footer: {
                MissingRatesNote(count: flow.missingRates)
            }
            .cardRows()

            switch period.unit {
            case .month:
                Section {
                    monthGrid(inPeriod)
                        .padding(.vertical, 4)
                } footer: {
                    Text("Tap a day to see its transactions and what each account held.")
                }
                .cardRows()
            case .year:
                Section {
                    ForEach(months, id: \.start) { month in
                        Button {
                            withAnimation(.snappy) { period = month }
                        } label: {
                            FlowRow(title: month.start.formatted(.dateTime.month(.wide)), flow: MoneyFlow(inPeriod.filter { month.contains($0.date) }))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .cardRows()
            case .week:
                Section {
                    ForEach(period.days(calendar: calendar), id: \.self) { day in
                        NavigationLink {
                            DayView(day: day)
                        } label: {
                            FlowRow(
                                title: day.formatted(.dateTime.weekday(.wide).day()),
                                flow: MoneyFlow(inPeriod.filter { calendar.isDate($0.date, inSameDayAs: day) })
                            )
                        }
                    }
                }
                .cardRows()
            case .day, .custom:
                DaySections(day: period.start, entries: entries)
            }
        }
        .themedBackground()
        .navigationTitle("Calendar")
        .navigationDestination(item: $openedDay) { day in
            DayView(day: day)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !period.contains(.now) {
                    Button("Today") {
                        withAnimation(.snappy) { period = Period(period.unit, containing: .now, calendar: calendar) }
                    }
                }
                Button {
                    addingEntry = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add transaction")
            }
        }
        .sheet(isPresented: $addingEntry) {
            NavigationStack { EntryEditView(mode: .add) }
        }
    }

    private var months: [Period] {
        (0..<12).map { Period(.month, containing: period.start, calendar: calendar).shifted(by: $0, calendar: calendar) }
    }

    // MARK: - Month

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let shift = calendar.firstWeekday - 1
        return Array(symbols[shift...] + symbols[..<shift])
    }

    private func monthGrid(_ inPeriod: [LedgerEntry]) -> some View {
        let byDay = Dictionary(grouping: inPeriod) { calendar.startOfDay(for: $0.date) }
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

        return VStack(spacing: 6) {
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)

            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(0..<period.leadingBlanks(calendar: calendar), id: \.self) { _ in
                    Color.clear.frame(height: 52)
                }
                ForEach(period.days(calendar: calendar), id: \.self) { day in
                    DayCell(day: day, flow: MoneyFlow(byDay[day] ?? [])) { openedDay = day }
                }
            }
        }
    }
}

/// One day of the month grid, with its money in and out.
private struct DayCell: View {
    let day: Date
    let flow: MoneyFlow
    let open: () -> Void

    var body: some View {
        // A NavigationLink here would make the whole grid row a single link.
        Button(action: open) {
            VStack(spacing: 2) {
                Text(day.formatted(.dateTime.day()))
                    .font(.footnote.weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? Theme.accent : Color.primary)
                amount(flow.income, color: Theme.positive)
                amount(flow.expenses, color: Theme.accent)
                Spacer(minLength: 0)
            }
            .padding(.top, 5)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(flow.count > 0 ? Theme.neutralSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(spoken)
    }

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    /// Whole dinars: there is no room for fils in a cell.
    @ViewBuilder
    private func amount(_ value: Decimal, color: Color) -> some View {
        if value > 0 {
            Text(value < 1 ? "<1" : value.formatted(.number.notation(.compactName).precision(.fractionLength(0))))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var spoken: String {
        var parts = [day.formatted(.dateTime.weekday(.wide).day().month(.wide))]
        if flow.income > 0 {
            parts.append("in \(flow.income.spokenMoney())")
        }
        if flow.expenses > 0 {
            parts.append("out \(flow.expenses.spokenMoney())")
        }
        if flow.count == 0 {
            parts.append("no transactions")
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Summaries

struct FlowSummary: View {
    let flow: MoneyFlow

    var body: some View {
        HStack {
            item("In", flow.income, signed: false, color: Theme.positive)
            Divider()
            item("Out", flow.expenses, signed: false, color: Theme.accent)
            Divider()
            item("Net", flow.net, signed: true, color: .primary)
        }
        .padding(.vertical, 4)
    }

    private func item(_ title: String, _ amount: Decimal, signed: Bool, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            MoneyText(amount: amount, signed: signed, size: 16, weight: .semibold)
                .foregroundStyle(amount == 0 ? Color.secondary : color)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct FlowRow: View {
    let title: String
    let flow: MoneyFlow

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(flow.count == 0 ? Color.secondary : Color.primary)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if flow.income > 0 {
                    MoneyText(amount: flow.income, signed: true, size: 15)
                        .foregroundStyle(Theme.positive)
                }
                if flow.expenses > 0 {
                    MoneyText(amount: -flow.expenses, size: 15)
                }
                if flow.income == 0, flow.expenses == 0 {
                    Text(flow.count == 0 ? "—" : "\(flow.count) other")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Day

/// One day: what came in and out, what every account held, and the transactions.
struct DayView: View {
    let day: Date

    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]

    var body: some View {
        let flow = MoneyFlow(entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) })

        List {
            Section {
                FlowSummary(flow: flow)
            } footer: {
                MissingRatesNote(count: flow.missingRates)
            }
            .cardRows()
            DaySections(day: day, entries: entries)
        }
        .themedBackground()
        .navigationTitle(Period(.day, containing: day, calendar: .current).title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What every account held on a day, and that day's transactions.
private struct DaySections: View {
    let day: Date
    let entries: [LedgerEntry]

    @Query(sort: [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.createdAt)]) private var accounts: [Account]

    private var isFuture: Bool { Calendar.current.startOfDay(for: day) > .now }

    var body: some View {
        let dayEntries = Ledger.newestFirst(entries.filter { Calendar.current.isDate($0.date, inSameDayAs: day) })
        // Hidden accounts still show on days they were used.
        let shown = accounts.filter { account in
            !account.isArchived || dayEntries.contains { $0.account == account || $0.toAccount == account }
        }

        if !isFuture {
            Section {
                ForEach(shown) { account in
                    HStack(spacing: 12) {
                        IconBadge(systemName: account.kind.icon, size: 30)
                        Text(account.name)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        balances(account)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("What each account held")
            }
            .cardRows()
        }

        Section("Transactions") {
            if dayEntries.isEmpty {
                Text("No transactions on this day.")
                    .foregroundStyle(.secondary)
            }
            ForEach(dayEntries) { entry in
                EntryLink(entry: entry, balanceAfter: entry.account.flatMap { Ledger.balanceChanges(for: $0, in: entries)[entry.id]?.after })
            }
        }
        .cardRows()
    }

    @ViewBuilder
    private func balances(_ account: Account) -> some View {
        if let end = Ledger.balance(of: account, in: entries, endOf: day) {
            let previous = Calendar.current.date(byAdding: .day, value: -1, to: day)
            // On the account's first day there is no earlier record, so it starts from the opening balance.
            let start = previous.flatMap { Ledger.balance(of: account, in: entries, endOf: $0) } ?? account.openingBalance
            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(amount: end, showsCurrency: true, currency: account.currency, weight: .semibold)
                if start != end {
                    MoneyText(amount: start, size: 13)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("from \(start.spokenMoney(currency: account.currency))")
                }
            }
        } else {
            Text("No data yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

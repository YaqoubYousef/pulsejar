import PulseJarCore
import SwiftData
import SwiftUI

/// What one category adds up to, in JOD. A nil category collects everything not categorized.
struct CategoryTotal: Identifiable {
    let category: EntryCategory?
    let total: Decimal
    let count: Int

    var id: UUID? { category?.id }
    var name: String { category?.name ?? "Not categorized" }
    var icon: String { category?.icon ?? "questionmark.circle" }

    /// Largest first. Reversed entries and entries without a JOD rate are left out.
    static func all(of kind: CategoryKind, in entries: [LedgerEntry]) -> [CategoryTotal] {
        let entryKind: EntryKind = kind == .expense ? .expense : .income
        let counted = entries.filter { $0.kind == entryKind && $0.status != .reversed && $0.jodAmount != nil }
        return Dictionary(grouping: counted) { $0.category?.id }
            .values
            .map { CategoryTotal(category: $0[0].category, total: Ledger.jodTotal(of: $0).amount, count: $0.count) }
            .sorted { ($0.total, $1.name) > ($1.total, $0.name) }
    }
}

/// Every category's total for a day, week, month, year or custom range.
struct SpendingView: View {
    @Query(sort: \EntryCategory.sortOrder) private var categories: [EntryCategory]
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @State private var period = Period(.month, containing: .now, calendar: .current)
    @State private var kind: CategoryKind = .expense

    var body: some View {
        let inPeriod = entries.filter { period.contains($0.date) && $0.status != .reversed && $0.kind == (kind == .expense ? .expense : .income) }
        let totals = CategoryTotal.all(of: kind, in: inPeriod)
        let sum = totals.reduce(Decimal(0)) { $0 + $1.total }
        let used = Set(totals.compactMap { $0.category?.id })
        let unused = categories.filter { $0.kind == kind && !used.contains($0.id) }

        List {
            Section {
                VStack(spacing: 12) {
                    Picker("Kind", selection: $kind) {
                        Text("Spent").tag(CategoryKind.expense)
                        Text("Received").tag(CategoryKind.income)
                    }
                    .pickerStyle(.segmented)
                    PeriodPicker(period: $period)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind == .expense ? "Total spent" : "Total received")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    MoneyText(amount: sum, showsCurrency: true, size: 30, weight: .bold)
                }
                .padding(.vertical, 4)
            } footer: {
                MissingRatesNote(count: Ledger.jodTotal(of: inPeriod).missingRates)
            }
            .cardRows()

            if !totals.isEmpty {
                Section("By category") {
                    ForEach(totals) { item in
                        NavigationLink {
                            CategorySpendingView(category: item.category, kind: kind, period: period)
                        } label: {
                            CategoryTotalRow(item: item, largest: totals[0].total, sum: sum)
                        }
                    }
                }
                .cardRows()
            }

            if !unused.isEmpty {
                Section("Nothing in this period") {
                    ForEach(unused) { category in
                        NavigationLink {
                            CategorySpendingView(category: category, kind: kind, period: period)
                        } label: {
                            HStack(spacing: 12) {
                                IconBadge(systemName: category.icon, tint: Theme.neutral, size: 32)
                                Text(category.name)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .cardRows()
            }
        }
        .themedBackground()
        .navigationTitle("Categories")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A category with its amount and a bar against the largest one.
struct CategoryTotalRow: View {
    let item: CategoryTotal
    let largest: Decimal
    /// When set, the category's share of this total is shown.
    var sum: Decimal?

    private func ratio(to whole: Decimal) -> Double {
        whole > 0 ? NSDecimalNumber(decimal: item.total / whole).doubleValue : 0
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: item.icon, size: 32)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.name)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Spacer()
                    if let sum {
                        Text(ratio(to: sum).formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    MoneyText(amount: item.total)
                        .foregroundStyle(Color.primary)
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.accentSoft)
                        Capsule().fill(Theme.accent).frame(width: proxy.size.width * ratio(to: largest))
                    }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One category over a chosen period, compared with the period before it.
struct CategorySpendingView: View {
    let category: EntryCategory?
    let kind: CategoryKind

    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @State private var period: Period

    init(category: EntryCategory?, kind: CategoryKind, period: Period) {
        self.category = category
        self.kind = kind
        _period = State(initialValue: period)
    }

    private var matching: [LedgerEntry] {
        let entryKind: EntryKind = kind == .expense ? .expense : .income
        return entries.filter { $0.kind == entryKind && $0.status != .reversed && $0.category == category }
    }

    var body: some View {
        let matching = matching
        let current = Ledger.newestFirst(matching.filter { period.contains($0.date) })
        let total = Ledger.jodTotal(of: current)
        let previousPeriod = period.shifted(by: -1, calendar: .current)
        let previous = Ledger.jodTotal(of: matching.filter { previousPeriod.contains($0.date) })

        List {
            Section {
                PeriodPicker(period: $period)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind == .expense ? "Spent" : "Received")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    MoneyText(amount: total.amount, showsCurrency: true, size: 34, weight: .bold)
                    Text(comparison(total.amount, previous.amount))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } footer: {
                MissingRatesNote(count: total.missingRates)
            }
            .cardRows()

            Section(current.count == 1 ? "1 transaction" : "\(current.count) transactions") {
                if current.isEmpty {
                    Text("Nothing in this period.")
                        .foregroundStyle(.secondary)
                }
                ForEach(current) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        EntryLink(entry: entry)
                    }
                }
            }
            .cardRows()
        }
        .themedBackground()
        .navigationTitle(category?.name ?? "Not categorized")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func comparison(_ now: Decimal, _ before: Decimal) -> String {
        guard before != 0 else {
            return "Nothing \(period.previousTitle)"
        }
        let difference = now - before
        guard difference != 0 else {
            return "Same as \(period.previousTitle)"
        }
        return "\(abs(difference).money()) \(difference > 0 ? "more" : "less") than \(period.previousTitle) (\(before.money()))"
    }
}

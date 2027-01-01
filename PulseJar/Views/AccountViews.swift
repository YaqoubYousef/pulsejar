import Charts
import PulseJarCore
import SwiftData
import SwiftUI

private struct BalancePoint: Identifiable {
    let day: Date
    let balance: Double
    var id: Date { day }
}

struct AccountDetailView: View {
    let account: Account

    @Environment(\.modelContext) private var context
    @Query(sort: \LedgerEntry.date, order: .reverse) private var entries: [LedgerEntry]
    @State private var editing = false
    @State private var editingBalance = false
    @State private var addingEntry = false

    private var accountEntries: [LedgerEntry] {
        Ledger.newestFirst(entries.filter { $0.account == account || $0.toAccount == account })
    }

    /// End-of-day balance for the last 30 days.
    private var history: [BalancePoint] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let relevant = accountEntries
        return (0..<30).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: day)
            else {
                return nil
            }
            let balance = Ledger.balance(of: account, in: relevant, asOf: endOfDay)
            return BalancePoint(day: day, balance: NSDecimalNumber(decimal: balance).doubleValue)
        }
    }

    var body: some View {
        let changes = Ledger.balanceChanges(for: account, in: entries)

        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(account.kind.title + (account.bankMask.map { " · \($0)" } ?? ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    MoneyText(amount: Ledger.balance(of: account, in: entries), showsCurrency: true, currency: account.currency, size: 34, weight: .bold)
                    if account.currency != Money.defaultCurrency {
                        if let rate = account.jodRate {
                            Text("≈ \(ExchangeRate.convert(Ledger.balance(of: account, in: entries), rate: rate).money()) · 1 \(account.currency) = \(Money.rateText(rate)) JOD")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            Button("Set the value of 1 \(account.currency) in JOD") { editing = true }
                                .font(.subheadline)
                        }
                    }
                    if accountEntries.count > 1 {
                        balanceChart
                            .padding(.top, 8)
                    }
                }
                .padding(.vertical, 4)
                Button {
                    editingBalance = true
                } label: {
                    Label("Edit balance", systemImage: "slider.horizontal.3")
                }
            }
            .cardRows()

            if let mismatch = Ledger.mismatch(for: account, in: entries) {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Doesn't match the bank", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                            .font(.headline)
                        Text("On \(mismatch.date.formatted(date: .abbreviated, time: .shortened)) the bank said \(mismatch.bankBalance.money(account.currency)), but the app shows \(mismatch.appBalance.money(account.currency)). A message may be missing — paste it in Settings → Paste bank messages, or match the bank balance.")
                            .font(.footnote)
                    }
                    Button("Match bank balance") {
                        Ledger.adjust(
                            account,
                            by: mismatch.bankBalance - mismatch.appBalance,
                            date: mismatch.date,
                            note: "Matched to the bank balance",
                            context: context
                        )
                        Haptics.success()
                    }
                }
                .cardRows()
            }

            Section("Transactions") {
                if accountEntries.isEmpty {
                    Text("No transactions yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(accountEntries) { entry in
                    EntryLink(entry: entry, perspective: account, balanceAfter: changes[entry.id]?.after)
                }
            }
            .cardRows()
        }
        .themedBackground()
        .navigationTitle(account.name)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    addingEntry = true
                } label: {
                    Image(systemName: "plus")
                }
                Button("Edit") { editing = true }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack { AccountEditView(account: account) }
        }
        .sheet(isPresented: $editingBalance) {
            NavigationStack {
                BalanceEditView(
                    account: account,
                    currentBalance: Ledger.balance(of: account, in: entries),
                    mismatch: Ledger.mismatch(for: account, in: entries)
                )
            }
        }
        .sheet(isPresented: $addingEntry) {
            NavigationStack { EntryEditView(mode: .add, defaultAccount: account) }
        }
    }

    private var balanceChart: some View {
        let points = history
        let values = points.map(\.balance)
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let padding = max((high - low) * 0.15, 1)

        return VStack(alignment: .leading, spacing: 4) {
            Chart(points) { point in
                AreaMark(
                    x: .value("Day", point.day),
                    yStart: .value("Floor", low - padding),
                    yEnd: .value("Balance", point.balance)
                )
                .foregroundStyle(Theme.accent.opacity(0.15))
                .interpolationMethod(.monotone)
                LineMark(x: .value("Day", point.day), y: .value("Balance", point.balance))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            .chartYScale(domain: (low - padding)...(high + padding))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 70)
            Text("Last 30 days")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Balance over the last 30 days, from \(Decimal(values.first ?? 0).spokenMoney(currency: account.currency)) to \(Decimal(values.last ?? 0).spokenMoney(currency: account.currency))")
    }
}

/// Sets an account to the balance it really has. The difference is recorded as a balance adjustment.
struct BalanceEditView: View {
    let account: Account
    let currentBalance: Decimal
    let mismatch: BankBalanceMismatch?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var balanceText: String
    @State private var note = ""
    @FocusState private var balanceFocused: Bool

    init(account: Account, currentBalance: Decimal, mismatch: BankBalanceMismatch?) {
        self.account = account
        self.currentBalance = currentBalance
        self.mismatch = mismatch
        _balanceText = State(initialValue: Money.editableText(currentBalance))
    }

    /// Nil while the text isn't a number.
    private var difference: Decimal? {
        Money.parse(balanceText).map { Money.decimal(Money.minor($0)) - currentBalance }
    }

    /// Cards and overdrawn accounts need a minus sign, which the decimal pad doesn't have.
    private var allowsNegative: Bool {
        account.kind == .card || currentBalance < 0
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("In the app now") {
                    MoneyText(amount: currentBalance, showsCurrency: true, currency: account.currency)
                }
                LabeledContent("Real balance") {
                    TextField("0.000", text: $balanceText)
                        .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($balanceFocused)
                }
                LabeledContent("Difference") {
                    MoneyText(amount: difference ?? 0, signed: true, showsCurrency: true, currency: account.currency)
                }
            } footer: {
                Text("The difference is saved as a balance adjustment. It isn't counted as spending or income, and you can delete it from the account's transactions.")
            }
            .cardRows()
            Section {
                TextField("What happened? (optional)", text: $note, axis: .vertical)
            }
            .cardRows()
        }
        .themedBackground()
        .navigationTitle("Edit balance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled((difference ?? 0) == 0)
            }
        }
        .onAppear { balanceFocused = true }
    }

    private func save() {
        guard let difference, difference != 0 else {
            return
        }
        // When this fixes exactly what the bank reported, date it there so the warning clears too.
        var date = Date.now
        if let mismatch, mismatch.bankBalance - mismatch.appBalance == difference {
            date = mismatch.date
        }
        let reason = note.trimmed
        Ledger.adjust(account, by: difference, date: date, note: reason.isEmpty ? "Balance edited by hand" : reason, context: context)
        Haptics.success()
        dismiss()
    }
}

struct AccountEditView: View {
    let account: Account?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var accounts: [Account]

    @State private var name: String
    @State private var kind: AccountKind
    @State private var bankMask: String
    @State private var currency: String
    @State private var customCurrency: String
    @State private var rateText: String
    @State private var openingText: String
    @State private var isArchived: Bool
    @State private var confirmingDelete = false

    init(account: Account?) {
        self.account = account
        _name = State(initialValue: account?.name ?? "")
        _kind = State(initialValue: account?.kind ?? .bank)
        _bankMask = State(initialValue: account?.bankMask ?? "")
        _currency = State(initialValue: account?.currency ?? Money.defaultCurrency)
        _customCurrency = State(initialValue: account.map { Money.commonCurrencies.contains($0.currency) ? "" : $0.currency } ?? "")
        _rateText = State(initialValue: account?.jodRateMicros.map { Money.rateText(ExchangeRate.decimal($0)) } ?? "")
        _openingText = State(initialValue: Money.editableText(account?.openingBalance ?? 0))
        _isArchived = State(initialValue: account?.isArchived ?? false)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                Picker("Type", selection: $kind) {
                    ForEach(AccountKind.allCases) { kind in
                        Label(kind.title, systemImage: kind.icon).tag(kind)
                    }
                }
            }
            .cardRows()
            Section {
                Picker("Currency", selection: $currency) {
                    ForEach(currencyChoices, id: \.self) { code in
                        Text(currencyLabel(code)).tag(code)
                    }
                }
                TextField("Other currency code, e.g. CAD", text: $customCurrency)
                    .onChange(of: customCurrency) { _, typed in
                        let code = String(typed.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(3))
                        if code != typed {
                            customCurrency = code
                        } else if code.count == 3 {
                            currency = code
                        }
                    }
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                if currency != Money.defaultCurrency {
                    LabeledContent("1 \(currency) in JOD") {
                        TextField("e.g. 0.709", text: $rateText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                    }
                }
            } footer: {
                Text(currencyFooter)
            }
            .onChange(of: currency) { _, code in
                // A rate belongs to one currency, so never carry it over to another.
                let isSaved = code == account?.currency
                rateText = isSaved ? account?.jodRateMicros.map { Money.rateText(ExchangeRate.decimal($0)) } ?? "" : ""
            }
            .cardRows()
            Section {
                TextField("Account number in messages, e.g. 1600*1380", text: $bankMask)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("Bank messages with this number are recorded in this account. Leave empty for cash.")
            }
            .cardRows()
            Section {
                TextField("Opening balance", text: $openingText)
                    .keyboardType(.decimalPad)
            } footer: {
                Text("The balance before the first transaction in the app. For accounts created from a bank message this is set automatically.")
            }
            .cardRows()
            if account != nil {
                Section {
                    Toggle("Hide account", isOn: $isArchived)
                    Button("Delete account", role: .destructive) {
                        confirmingDelete = true
                    }
                }
                .cardRows()
            }
        }
        .themedBackground()
        .navigationTitle(account == nil ? "New account" : "Edit account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(name.trimmed.isEmpty || !isRateValid)
            }
        }
        .confirmationDialog("Delete this account?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete account and its transactions", role: .destructive) {
                if let account {
                    context.delete(account)
                    try? context.save()
                    MessageIngestor.refreshBadge(context)
                }
                dismiss()
            }
        } message: {
            Text("Its transactions are deleted too. This can't be undone. Use \"Hide account\" to keep the history.")
        }
    }

    private var rateMicros: Int64? {
        Money.parse(rateText).flatMap(ExchangeRate.micros)
    }

    /// The rate may be left empty, but not be unreadable.
    private var isRateValid: Bool {
        currency == Money.defaultCurrency || rateText.trimmed.isEmpty || rateMicros != nil
    }

    private var currencyFooter: String {
        var parts: [String] = []
        if let account, account.currency != currency, !(account.entries ?? []).isEmpty {
            parts.append("Changing the currency only relabels the amounts; it doesn't convert them.")
        }
        if currency == Money.defaultCurrency {
            parts.append("Amounts in this account are in JOD.")
        } else {
            parts.append("The JOD value is used for totals and reports. A new value applies from now on; past transactions keep theirs. Without it, this account is left out of JOD totals.")
        }
        return parts.joined(separator: " ")
    }

    private var currencyChoices: [String] {
        Money.commonCurrencies.contains(currency) ? Money.commonCurrencies : Money.commonCurrencies + [currency]
    }

    private func currencyLabel(_ code: String) -> String {
        let name = Locale.current.localizedString(forCurrencyCode: code)
        return name.map { "\(code) · \($0)" } ?? code
    }

    private func save() {
        let target: Account
        if let account {
            target = account
        } else {
            target = Account(name: name.trimmed, kind: kind, sortOrder: (accounts.map(\.sortOrder).max() ?? 0) + 1)
            context.insert(target)
        }
        target.name = name.trimmed
        target.kind = kind
        let mask = bankMask.filter { !$0.isWhitespace }
        target.bankMask = mask.isEmpty ? nil : mask
        Ledger.setCurrency(currency, rateMicros: rateMicros, for: target)
        target.openingBalance = Money.parse(openingText) ?? 0
        target.isArchived = isArchived
        try? context.save()
        dismiss()
    }
}

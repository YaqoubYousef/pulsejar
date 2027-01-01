import Foundation
import PulseJarCore
import SwiftData
import SwiftUI

struct BankBalanceMismatch {
    var bankBalance: Decimal
    var appBalance: Decimal
    var date: Date
}

/// A total in JOD, and how many entries it leaves out because their rate isn't known.
struct ConvertedTotal {
    var amount: Decimal = 0
    var missingRates = 0
}

enum Ledger {
    /// Opening balance plus every entry's effect, optionally only up to `date`.
    static func balance(of account: Account, in entries: [LedgerEntry], asOf date: Date? = nil) -> Decimal {
        entries.reduce(account.openingBalance) { total, entry in
            if let date, entry.date > date {
                return total
            }
            return total + entry.effect(on: account)
        }
    }

    /// The account's balance around each of its entries, by entry id.
    static func balanceChanges(for account: Account, in entries: [LedgerEntry]) -> [UUID: BalanceChange] {
        let steps = entries
            .filter { $0.account == account || $0.toAccount == account }
            .map { $0.step(for: account) }
        return RunningBalance.changes(opening: account.openingBalance, steps: steps)
    }

    /// Newest first, in the same order the running balance is worked out.
    static func newestFirst(_ entries: [LedgerEntry]) -> [LedgerEntry] {
        entries
            .map { (entry: $0, step: $0.step(for: nil)) }
            .sorted { RunningBalance.Step.isInOrder($1.step, $0.step) }
            .map(\.entry)
    }

    /// The balance at the end of `day`. Nil before the account's first day, when nothing is known.
    static func balance(of account: Account, in entries: [LedgerEntry], endOf day: Date, calendar: Calendar = .current) -> Decimal? {
        let own = entries.filter { $0.account == account || $0.toAccount == account }
        let firstDay = calendar.startOfDay(for: min(own.map(\.date).min() ?? account.createdAt, account.createdAt))
        let start = calendar.startOfDay(for: day)
        guard start >= firstDay, let next = calendar.date(byAdding: .day, value: 1, to: start) else {
            return nil
        }
        return own.filter { $0.date < next }.reduce(account.openingBalance) { $0 + $1.effect(on: account) }
    }

    /// The latest balance the bank reported for this account.
    static func latestBankBalance(of account: Account, in entries: [LedgerEntry]) -> (date: Date, balance: Decimal)? {
        var latest: (date: Date, balance: Decimal)?
        for entry in entries {
            var reported: Decimal?
            if entry.account == account {
                reported = entry.bankBalance
            }
            if entry.toAccount == account, let toBalance = entry.toBankBalance {
                reported = toBalance
            }
            guard let reported else {
                continue
            }
            if latest == nil || entry.date >= latest!.date {
                latest = (entry.date, reported)
            }
        }
        return latest
    }

    /// Non-nil when the app's balance differs from what the bank last reported.
    static func mismatch(for account: Account, in entries: [LedgerEntry]) -> BankBalanceMismatch? {
        guard let snapshot = latestBankBalance(of: account, in: entries) else {
            return nil
        }
        let appBalance = balance(of: account, in: entries, asOf: snapshot.date)
        guard appBalance != snapshot.balance else {
            return nil
        }
        return BankBalanceMismatch(bankBalance: snapshot.balance, appBalance: appBalance, date: snapshot.date)
    }

    /// What is open with this person, one amount per currency, settled currencies left out.
    /// Positive: the person owes you. Negative: you owe them. Currencies are never offset against each
    /// other, since a debt in dollars is still a debt in dollars when the rate moves.
    static func debtBalances(of person: Person, in entries: [LedgerEntry]) -> [CurrencyAmount] {
        let items = entries.compactMap { entry -> CurrencyAmount? in
            guard entry.person == person, entry.status != .reversed else {
                return nil
            }
            switch entry.kind {
            case .debtGiven: return CurrencyAmount(currency: entry.currency, amount: entry.amount)
            case .debtReceived: return CurrencyAmount(currency: entry.currency, amount: -entry.amount)
            default: return nil
            }
        }
        return Money.totals(items).filter { $0.amount != 0 }
    }

    static func debtDescription(_ balance: CurrencyAmount, name: String) -> String {
        if balance.amount > 0 {
            return "\(name) owes you \(balance.amount.money(balance.currency))"
        }
        return "You owe \(name) \((-balance.amount).money(balance.currency))"
    }

    /// When the current open debt with this person started: the first entry after the balance was last zero.
    /// With debts open in several currencies, the oldest one.
    static func debtOpenedAt(for person: Person, in entries: [LedgerEntry]) -> Date? {
        var running: [String: Decimal] = [:]
        var openedAt: [String: Date] = [:]
        let personal = entries
            .filter { $0.person == person && $0.status != .reversed && ($0.kind == .debtGiven || $0.kind == .debtReceived) }
            .sorted { $0.date < $1.date }
        for entry in personal {
            let currency = entry.currency
            let before = running[currency] ?? 0
            if before == 0 {
                openedAt[currency] = entry.date
            }
            let after = before + (entry.kind == .debtGiven ? entry.amount : -entry.amount)
            running[currency] = after
            if after == 0 {
                openedAt[currency] = nil
            }
        }
        return openedAt.values.min()
    }

    /// Records a repayment that settles one currency of this person's balance.
    @MainActor
    static func settleUp(_ person: Person, balance: CurrencyAmount, account: Account, context: ModelContext) {
        guard balance.amount != 0, account.currency == balance.currency else {
            return
        }
        let entry = LedgerEntry(kind: balance.amount > 0 ? .debtReceived : .debtGiven, amount: abs(balance.amount), date: .now)
        context.insert(entry)
        entry.account = account
        entry.person = person
        entry.note = "Settled up"
        entry.recordRate()
        try? context.save()
    }

    /// Adds entries up in JOD, each at the rate it was recorded with.
    static func jodTotal(of entries: [LedgerEntry]) -> ConvertedTotal {
        entries.reduce(into: ConvertedTotal()) { total, entry in
            if let amount = entry.jodAmount {
                total.amount += amount
            } else {
                total.missingRates += 1
            }
        }
    }

    /// Changes an account's currency or rate, keeping the value its past entries were recorded with.
    static func setCurrency(_ currency: String, rateMicros: Int64?, for account: Account) {
        let newRate = currency == Money.defaultCurrency ? nil : rateMicros
        let own = (account.entries ?? []) + (account.incomingTransfers ?? []).filter { $0.account == nil }
        if account.currency != currency {
            // The amounts are relabelled, so the old rates no longer mean anything.
            for entry in own {
                entry.jodRateMicros = newRate
            }
        } else if let rate = account.jodRateMicros ?? newRate {
            for entry in own where entry.jodRateMicros == nil {
                entry.jodRateMicros = rate
            }
        }
        account.currency = currency
        account.jodRateMicros = newRate
    }

    /// Corrects `account`'s balance by `difference`, without counting it as spending or income.
    @MainActor
    static func adjust(_ account: Account, by difference: Decimal, date: Date = .now, note: String, context: ModelContext) {
        guard difference != 0 else {
            return
        }
        let adjustment = LedgerEntry(kind: .adjustment, amount: difference, date: date)
        context.insert(adjustment)
        adjustment.account = account
        adjustment.note = note
        adjustment.recordRate()
        try? context.save()
    }

    static func debtColor(_ balance: Decimal) -> Color {
        balance > 0 ? Theme.positive : balance < 0 ? Theme.accent : .secondary
    }

    /// Deletes an entry, its reversal partner, and the records that would block re-importing its message.
    @MainActor
    static func delete(_ entry: LedgerEntry, context: ModelContext) {
        var ids: Set<UUID> = [entry.id]
        if let linkedID = entry.linkedEntryID,
           let linked = try? context.fetch(FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.id == linkedID })).first {
            ids.insert(linked.id)
            context.delete(linked)
        }
        let processed = (try? context.fetch(FetchDescriptor<ProcessedMessage>())) ?? []
        for record in processed {
            if let entryID = record.entryID, ids.contains(entryID) {
                context.delete(record)
            }
        }
        context.delete(entry)
        try? context.save()
        MessageIngestor.refreshBadge(context)
    }

    /// Saves a merchant → category rule and applies it to that merchant's purchases still waiting for review.
    @MainActor
    static func rememberMerchant(_ merchant: String, category: EntryCategory, context: ModelContext) {
        let key = merchant.uppercased()
        if let rule = try? context.fetch(FetchDescriptor<MerchantRule>(predicate: #Predicate { $0.merchant == key })).first {
            rule.category = category
        } else {
            let rule = MerchantRule(merchant: key)
            context.insert(rule)
            rule.category = category
        }

        let pending = EntryStatus.needsReview.rawValue
        let waiting = (try? context.fetch(FetchDescriptor<LedgerEntry>(predicate: #Predicate { $0.statusRaw == pending }))) ?? []
        for entry in waiting where entry.kind == .expense && entry.merchant?.uppercased() == key && !entry.needsAmountInAccountCurrency {
            entry.category = category
            entry.status = .confirmed
        }
    }
}

extension LedgerEntry {
    /// This entry as one step of `account`'s running balance.
    func step(for account: Account?) -> RunningBalance.Step {
        .init(id: id, date: date, createdAt: createdAt, change: account.map { effect(on: $0) } ?? 0)
    }

    /// How much this entry changes `account`'s balance. Reversed entries change nothing.
    func effect(on account: Account) -> Decimal {
        guard status != .reversed else {
            return 0
        }
        return signedAmount(for: account)
    }

    /// Signed amount from `account`'s point of view, ignoring status.
    func signedAmount(for account: Account) -> Decimal {
        var change: Decimal = 0
        if self.account == account {
            switch kind {
            case .expense, .debtGiven, .transfer: change -= amount
            case .income, .debtReceived, .adjustment: change += amount
            }
        }
        if kind == .transfer, toAccount == account {
            change += toAmount ?? amount
        }
        return change
    }

    /// Currency of the account the money moved in.
    var currency: String {
        (account ?? toAccount)?.currency ?? Money.defaultCurrency
    }

    /// What one unit of the entry's currency is worth in JOD: the recorded rate, else the account's.
    var jodRate: Decimal? {
        if currency == Money.defaultCurrency {
            return 1
        }
        return jodRateMicros.map(ExchangeRate.decimal) ?? (account ?? toAccount)?.jodRate
    }

    /// The amount in JOD. Nil when the rate isn't known.
    var jodAmount: Decimal? {
        jodRate.map { currency == Money.defaultCurrency ? amount : ExchangeRate.convert(amount, rate: $0) }
    }

    /// `signedAmount` in JOD. Nil when the rate isn't known.
    var jodSignedAmount: Decimal? {
        jodAmount.map { signedAmount < 0 ? -abs($0) : abs($0) }
    }

    /// Remembers the account's current rate. Call after the account is set.
    func recordRate() {
        jodRateMicros = currency == Money.defaultCurrency ? nil : (account ?? toAccount)?.jodRateMicros
    }

    /// True while a bank message in another currency waits for the amount that really left the account,
    /// e.g. a dollar purchase on a dinar card. Only the full editor can answer that.
    var needsAmountInAccountCurrency: Bool {
        guard status == .needsReview, let rawMessage, let message = BankMessageParser.parse(rawMessage) else {
            return false
        }
        return message.currency != currency
    }

    /// Signed amount without an account in mind. Transfers stay positive.
    var signedAmount: Decimal {
        switch kind {
        case .expense, .debtGiven: return -amount
        case .income, .debtReceived, .adjustment, .transfer: return amount
        }
    }

    var displayTitle: String {
        switch kind {
        case .transfer:
            return "\(account?.name ?? "?") → \(toAccount?.name ?? "?")"
        case .debtGiven, .debtReceived:
            if let person {
                return person.name
            }
        case .adjustment:
            return "Balance adjustment"
        case .expense, .income:
            break
        }
        if let name = merchant ?? counterparty {
            return name.capitalized
        }
        if !note.isEmpty {
            return note
        }
        return category?.name ?? kind.title
    }

    var subtitle: String {
        var parts: [String] = []
        switch kind {
        case .transfer:
            if let counterparty {
                parts.append(counterparty.capitalized)
            }
        case .debtGiven, .debtReceived:
            parts.append(kind.title)
            if let account {
                parts.append(account.name)
            }
        default:
            parts.append(category?.name ?? (status == .needsReview ? "Not categorized" : kind.title))
            if let account {
                parts.append(account.name)
            }
        }
        parts.append(date.formatted(date: .omitted, time: .shortened))
        return parts.joined(separator: " · ")
    }

    var iconName: String {
        if let category, kind == .expense || kind == .income {
            return category.icon
        }
        switch kind {
        case .expense: return "cart"
        case .income: return "arrow.down.circle"
        case .transfer: return "arrow.left.arrow.right"
        case .debtGiven: return "person.crop.circle.badge.minus"
        case .debtReceived: return "person.crop.circle.badge.plus"
        case .adjustment: return "slider.horizontal.3"
        }
    }

    var tint: Color {
        switch kind {
        case .expense: return Theme.accent
        case .income: return Theme.positive
        case .transfer, .adjustment: return Theme.neutral
        case .debtGiven, .debtReceived: return Brand.blend
        }
    }

    var searchText: String {
        [merchant, counterparty, note, category?.name, person?.name, account?.name, toAccount?.name]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
    }
}

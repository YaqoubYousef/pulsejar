import PulseJarCore
import SwiftData
import SwiftUI

struct EntryRow: View {
    let entry: LedgerEntry
    /// When set, the amount is signed from this account's point of view.
    var perspective: Account?
    /// Balance of `perspective`, or of the entry's own account, right after this entry.
    var balanceAfter: Decimal?

    private var balanceLabel: String? {
        guard let balanceAfter, let account = perspective ?? entry.account else {
            return nil
        }
        // A transfer moves two accounts, so say whose balance this is.
        let owner = perspective == nil && entry.kind == .transfer ? account.name : "Balance"
        return "\(owner) \(balanceAfter.money(account.currency))"
    }

    private var signed: Decimal {
        perspective.map { entry.signedAmount(for: $0) } ?? entry.signedAmount
    }

    /// Transfers shown without an account in mind have no direction, so no sign.
    private var showsSign: Bool {
        !(entry.kind == .transfer && perspective == nil)
    }

    private var amountColor: Color {
        if entry.status == .reversed {
            return .secondary
        }
        if entry.kind == .transfer, perspective == nil {
            return .secondary
        }
        return signed < 0 ? .primary : Theme.positive
    }

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(systemName: entry.iconName, tint: entry.tint, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayTitle)
                    .lineLimit(1)
                Text(entry.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                MoneyText(
                    amount: showsSign ? signed : entry.amount,
                    signed: showsSign,
                    showsCurrency: entry.currency != Money.defaultCurrency,
                    currency: entry.currency
                )
                    .foregroundStyle(amountColor)
                    .strikethrough(entry.status == .reversed)
                if let balanceLabel {
                    Text(balanceLabel)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if entry.status == .needsReview {
                    Text("Review")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.accent)
                } else if entry.status == .reversed {
                    Text("Reversed")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opens an entry for review when it is waiting, otherwise for editing.
struct EntryLink: View {
    let entry: LedgerEntry
    var perspective: Account?
    var balanceAfter: Decimal?

    var body: some View {
        NavigationLink {
            EntryEditView(mode: entry.status == .needsReview ? .review(entry) : .edit(entry))
        } label: {
            EntryRow(entry: entry, perspective: perspective, balanceAfter: balanceAfter)
        }
    }
}

/// The balance before and after an entry, for each account it touched.
struct EntryBalanceSection: View {
    let entry: LedgerEntry

    @Query private var entries: [LedgerEntry]

    var body: some View {
        let accounts = [entry.account, entry.kind == .transfer ? entry.toAccount : nil].compactMap { $0 }
        if !accounts.isEmpty {
            Section {
                ForEach(accounts) { account in
                    if let change = Ledger.balanceChanges(for: account, in: entries)[entry.id] {
                        row(account, change)
                    }
                }
            } header: {
                Text("Balance before and after")
            } footer: {
                if entry.status == .reversed {
                    Text("This transaction was reversed, so it changed nothing.")
                }
            }
            .cardRows()
        }
    }

    private func row(_ account: Account, _ change: BalanceChange) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(account.name)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                MoneyText(amount: change.before)
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("then")
                MoneyText(amount: change.after, showsCurrency: true, currency: account.currency, weight: .semibold)
                Spacer(minLength: 0)
            }
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

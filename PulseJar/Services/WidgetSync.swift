import Foundation
import PulseJarCore
import SwiftData
import WidgetKit

/// Hands the widget its numbers. Called when the app opens or closes, and after a bank message.
@MainActor
enum WidgetSync {
    static func refresh(_ context: ModelContext) {
        let order = [SortDescriptor(\Account.sortOrder), SortDescriptor(\Account.createdAt)]
        guard let accounts = try? context.fetch(FetchDescriptor<Account>(sortBy: order)),
              let entries = try? context.fetch(FetchDescriptor<LedgerEntry>())
        else {
            return
        }
        let month = Period(.month, containing: .now, calendar: .current)
        let monthEntries = entries.filter { month.contains($0.date) && $0.kind != .adjustment }

        let snapshot = WidgetSnapshot(
            monthStart: month.start,
            accounts: accounts.filter { !$0.isArchived }.map { account in
                let effects = monthEntries.map { $0.effect(on: account) }
                return .init(
                    id: account.id,
                    name: account.name,
                    icon: account.kind.icon,
                    currency: account.currency,
                    balanceMinor: Money.minor(Ledger.balance(of: account, in: entries)),
                    monthInMinor: Money.minor(effects.filter { $0 > 0 }.reduce(0, +)),
                    monthOutMinor: Money.minor(-effects.filter { $0 < 0 }.reduce(0, +))
                )
            }
        )
        if WidgetStore.save(snapshot) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

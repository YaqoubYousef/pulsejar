import Foundation

/// An account's balance right before and right after one transaction.
public struct BalanceChange: Equatable, Sendable {
    public var before: Decimal
    public var after: Decimal

    public init(before: Decimal, after: Decimal) {
        self.before = before
        self.after = after
    }
}

/// Walks an account's transactions in order to find the balance around each one.
public enum RunningBalance {
    public struct Step: Sendable {
        public var id: UUID
        public var date: Date
        public var createdAt: Date
        /// How much the transaction changes the account. Zero for cancelled ones.
        public var change: Decimal

        public init(id: UUID, date: Date, createdAt: Date, change: Decimal) {
            self.id = id
            self.date = date
            self.createdAt = createdAt
            self.change = change
        }

        /// Oldest first. Transactions at the same moment keep the order they were recorded in.
        public static func isInOrder(_ lhs: Step, _ rhs: Step) -> Bool {
            if lhs.date != rhs.date {
                return lhs.date < rhs.date
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public static func changes(opening: Decimal, steps: [Step]) -> [UUID: BalanceChange] {
        var balance = opening
        var result: [UUID: BalanceChange] = [:]
        for step in steps.sorted(by: Step.isInOrder) {
            let after = balance + step.change
            result[step.id] = BalanceChange(before: balance, after: after)
            balance = after
        }
        return result
    }
}

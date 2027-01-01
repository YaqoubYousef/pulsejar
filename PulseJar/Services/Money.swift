import Foundation
import PulseJarCore

enum Money {
    static let scale: Decimal = 1000
    /// Currency of new accounts and of totals.
    static let defaultCurrency = "JOD"
    /// Offered when choosing an account's currency. Any other ISO code can be typed.
    static let commonCurrencies = ["JOD", "USD", "EUR", "GBP", "AED", "SAR", "KWD", "QAR", "BHD", "OMR", "EGP", "TRY"]

    /// Adds up amounts per currency, the default currency first.
    static func totals(_ items: [CurrencyAmount]) -> [CurrencyAmount] {
        var sums: [String: Decimal] = [:]
        for item in items {
            sums[item.currency, default: 0] += item.amount
        }
        return sums
            .map { CurrencyAmount(currency: $0.key, amount: $0.value) }
            .sorted { lhs, rhs in
                if (lhs.currency == defaultCurrency) != (rhs.currency == defaultCurrency) {
                    return lhs.currency == defaultCurrency
                }
                return lhs.currency < rhs.currency
            }
    }
    private static let posix = Locale(identifier: "en_US_POSIX")

    static func decimal(_ minor: Int64) -> Decimal {
        Decimal(minor) / scale
    }

    static func minor(_ value: Decimal) -> Int64 {
        var scaled = value * scale
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    /// Parses what the user typed: accepts Arabic digits and `,` or `٫` as the decimal separator.
    static func parse(_ text: String) -> Decimal? {
        let normalized = BankMessageParser.normalizeText(text)
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard !normalized.isEmpty else {
            return nil
        }
        return Decimal(string: normalized, locale: posix)
    }

    /// An exchange rate without trailing zeros, e.g. `0.709`.
    static func rateText(_ rate: Decimal) -> String {
        rate.formatted(.number.precision(.fractionLength(0...6)).grouping(.never).locale(posix))
    }

    /// Plain editable text, e.g. `13.000`.
    static func editableText(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(3)).grouping(.never).locale(posix))
    }
}

struct CurrencyAmount: Identifiable {
    var currency: String
    var amount: Decimal
    var id: String { currency }
}

extension Decimal {
    func money(_ currency: String = Money.defaultCurrency) -> String {
        "\(formatted(.number.precision(.fractionLength(3)))) \(currency)"
    }

    func signedMoney(_ currency: String = Money.defaultCurrency) -> String {
        if self > 0 {
            return "+" + money(currency)
        }
        if self < 0 {
            return "−" + (-self).money(currency)
        }
        return money(currency)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

import Foundation

/// Converts amounts with a fixed rate, rounded to thousandths (fils).
public enum ExchangeRate {
    /// Rates are stored as Int64 millionths, e.g. 0.709 is 709000.
    public static let scale: Decimal = 1_000_000

    public static func decimal(_ micros: Int64) -> Decimal {
        Decimal(micros) / scale
    }

    /// Nil unless the rate is positive and small enough to store.
    public static func micros(_ rate: Decimal) -> Int64? {
        let value = rounded(rate * scale, places: 0)
        guard value >= 1, value <= 1_000_000_000_000 else {
            return nil
        }
        return NSDecimalNumber(decimal: value).int64Value
    }

    /// `rate` is how much one unit of the amount's currency is worth in the target currency.
    public static func convert(_ amount: Decimal, rate: Decimal) -> Decimal {
        rounded(amount * rate, places: 3)
    }

    /// Converts between two currencies whose rates are against the same base currency.
    public static func convert(_ amount: Decimal, from source: Decimal, to target: Decimal) -> Decimal? {
        guard target > 0 else {
            return nil
        }
        return rounded(amount * source / target, places: 3)
    }

    private static func rounded(_ value: Decimal, places: Int) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, places, .plain)
        return output
    }
}

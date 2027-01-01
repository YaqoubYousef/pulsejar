import XCTest
@testable import PulseJarCore

final class ExchangeRateTests: XCTestCase {
    private func decimal(_ text: String) -> Decimal { Decimal(string: text)! }

    func testRateSurvivesStorage() {
        XCTAssertEqual(ExchangeRate.micros(decimal("0.709")), 709_000)
        XCTAssertEqual(ExchangeRate.decimal(709_000), decimal("0.709"))
    }

    func testUnusableRatesAreRejected() {
        XCTAssertNil(ExchangeRate.micros(0))
        XCTAssertNil(ExchangeRate.micros(-1))
        XCTAssertNil(ExchangeRate.micros(decimal("0.0000001")))
        XCTAssertNil(ExchangeRate.micros(decimal("99999999999999999999")))
    }

    func testConvertsAndRoundsToFils() {
        XCTAssertEqual(ExchangeRate.convert(100, rate: decimal("0.709")), decimal("70.9"))
        XCTAssertEqual(ExchangeRate.convert(decimal("-12.345"), rate: decimal("0.709")), decimal("-8.753"))
    }

    func testConvertsBetweenTwoCurrencies() {
        XCTAssertEqual(ExchangeRate.convert(decimal("70.9"), from: 1, to: decimal("0.709")), 100)
        XCTAssertNil(ExchangeRate.convert(10, from: 1, to: 0))
    }
}

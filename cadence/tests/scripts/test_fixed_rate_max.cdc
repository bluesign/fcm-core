import "FCMInterestRates"

access(all) fun main() {
    // Should panic: rate > 100%
    let config = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 1.5)
    FCMInterestRates.FixedRateInterestCurve(config)
}

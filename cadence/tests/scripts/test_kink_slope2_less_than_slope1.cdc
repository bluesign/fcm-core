import "FCMInterestRates"

access(all) fun main() {
    // Should panic: slope2 < slope1
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.60,
        slope2: 0.04  // slope2 < slope1
    )
    FCMInterestRates.KinkInterestCurve(config)
}

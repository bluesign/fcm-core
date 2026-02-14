import "FCMInterestRates"

access(all) fun main() {
    // Should panic: baseRate + slope1 + slope2 > 400%
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 1.5,
        slope1: 1.5,
        slope2: 1.5  // total = 4.5 > 4.0
    )
    FCMInterestRates.KinkInterestCurve(config)
}

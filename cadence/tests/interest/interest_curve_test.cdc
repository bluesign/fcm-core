import Test
import BlockchainHelpers
import "FCMInterestRates"
import "FlowCreditMarketMath"
import "../test_helpers.cdc"

access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// ============================================================================
// FixedRateInterestCurve Tests
// ============================================================================

access(all)
fun test_FixedRateInterestCurve_returns_constant_rate() {
    // Create a fixed rate curve with 5% APY
    let fixedRate: UFix128 = 0.05
    let config = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: fixedRate)
    let curve = FCMInterestRates.FixedRateInterestCurve(config)

    // Test with various credit and debit balances
    let rate1 = curve.interestRate(creditBalance: 100.0, debitBalance: 0.0)
    Test.assertEqual(fixedRate, rate1)

    let rate2 = curve.interestRate(creditBalance: 0.0, debitBalance: 100.0)
    Test.assertEqual(fixedRate, rate2)
}

access(all)
fun test_FixedRateInterestCurve_accepts_zero_rate() {
    // Zero rate should be valid (0% APY)
    let config = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.0)
    let curve = FCMInterestRates.FixedRateInterestCurve(config)
    let rate = curve.interestRate(creditBalance: 100.0, debitBalance: 50.0)
    Test.assertEqual(0.0 as UFix128, rate)
}

// ============================================================================
// KinkInterestCurve Tests
// ============================================================================

access(all)
fun test_KinkInterestCurve_at_zero_utilization() {
    // Create a kink curve with:
    // - 80% optimal utilization
    // - 1% base rate
    // - 4% slope1
    // - 60% slope2
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // At 0% utilization (no debt), should return base rate
    let rate = curve.interestRate(creditBalance: 100.0, debitBalance: 0.0)
    Test.assertEqual(0.01 as UFix128, rate)
}

access(all)
fun test_KinkInterestCurve_before_kink() {
    // Create a kink curve with:
    // - 80% optimal utilization (the kink)
    // - 1% base rate
    // - 4% slope1
    // - 60% slope2
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // At 40% utilization (credit: 60, debit: 40, total: 100)
    // utilization = 40 / 100 = 0.40
    // utilizationFactor = 0.40 / 0.80 = 0.5
    // rate = 0.01 + (0.04 x 0.5) = 0.01 + 0.02 = 0.03
    let rate = curve.interestRate(creditBalance: 60.0, debitBalance: 40.0)
    Test.assertEqual(0.03 as UFix128, rate)
}

access(all)
fun test_KinkInterestCurve_at_kink() {
    // Create a kink curve
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // At 80% utilization (credit: 20, debit: 80, total: 100)
    // utilization = 80 / 100 = 0.80 (exactly at kink)
    // rate = 0.01 + 0.04 = 0.05
    let rate = curve.interestRate(creditBalance: 20.0, debitBalance: 80.0)
    Test.assertEqual(0.05 as UFix128, rate)
}

access(all)
fun test_KinkInterestCurve_after_kink() {
    // Create a kink curve
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // At 90% utilization (credit: 10, debit: 90, total: 100)
    // utilization = 90 / 100 = 0.90
    // excessUtilization = 0.90 - 0.80 = 0.10
    // maxExcess = 1.0 - 0.80 = 0.20
    // excessFactor = 0.10 / 0.20 = 0.5
    // rate = 0.01 + 0.04 + (0.60 x 0.5) = 0.01 + 0.04 + 0.30 = 0.35
    let rate = curve.interestRate(creditBalance: 10.0, debitBalance: 90.0)
    Test.assertEqual(0.35 as UFix128, rate)
}

access(all)
fun test_KinkInterestCurve_at_full_utilization() {
    // Create a kink curve
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // At 100% utilization (credit: 0, debit: 100, total: 100)
    // utilization = 100 / 100 = 1.0
    // excessUtilization = 1.0 - 0.80 = 0.20
    // maxExcess = 1.0 - 0.80 = 0.20
    // excessFactor = 0.20 / 0.20 = 1.0
    // rate = 0.01 + 0.04 + (0.60 x 1.0) = 0.65
    let rate = curve.interestRate(creditBalance: 0.0, debitBalance: 100.0)
    Test.assertEqual(0.65 as UFix128, rate)
}

// ============================================================================
// Edge Cases
// ============================================================================

access(all)
fun test_KinkInterestCurve_with_very_small_balances() {
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // Test with very small balances (fractional tokens)
    let rate = curve.interestRate(creditBalance: 0.01, debitBalance: 0.01)
    // At 50% utilization, rate should be: 0.01 + (0.04 x 0.50 / 0.80) = 0.01 + 0.025 = 0.035
    Test.assertEqual(0.035 as UFix128, rate)
}

access(all)
fun test_KinkInterestCurve_with_large_balances() {
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // Test with large balances (millions of tokens)
    let rate = curve.interestRate(creditBalance: 5_000_000.0, debitBalance: 5_000_000.0)
    // At 50% utilization, rate should be: 0.01 + (0.04 x 0.50 / 0.80) = 0.035
    Test.assertEqual(0.035 as UFix128, rate)
}

// ============================================================================
// Precondition Failure Tests
// ============================================================================
// These tests verify that invalid parameters are rejected by the preconditions

access(all)
fun test_FixedRateInterestCurve_rejects_rate_exceeding_max() {
    // Attempt to create a fixed rate curve with rate > 100%
    // This should fail the precondition: yearlyRate <= 1.0
    let res = _executeScript("../scripts/test_fixed_rate_max.cdc", [])
    Test.expect(res, Test.beFailed())
}

access(all)
fun test_KinkInterestCurve_rejects_optimal_too_low() {
    // Attempt to create a kink curve with optimalUtilization < 1%
    // This should fail the precondition: optimalUtilization >= 0.01
    let res = _executeScript("../scripts/test_kink_optimal_too_low.cdc", [])
    Test.expect(res, Test.beFailed())
}

access(all)
fun test_KinkInterestCurve_rejects_optimal_too_high() {
    // Attempt to create a kink curve with optimalUtilization > 99%
    // This should fail the precondition: optimalUtilization <= 0.99
    let res = _executeScript("../scripts/test_kink_optimal_too_high.cdc", [])
    Test.expect(res, Test.beFailed())
}

access(all)
fun test_KinkInterestCurve_rejects_slope2_less_than_slope1() {
    // Attempt to create a kink curve with slope2 < slope1
    // This should fail the precondition: slope2 >= slope1
    let res = _executeScript("../scripts/test_kink_slope2_less_than_slope1.cdc", [])
    Test.expect(res, Test.beFailed())
}

access(all)
fun test_KinkInterestCurve_rejects_max_rate_exceeded() {
    // Attempt to create a kink curve with baseRate + slope1 + slope2 > 400%
    // This should fail the precondition: baseRate + slope1 + slope2 <= 4.0
    let res = _executeScript("../scripts/test_kink_max_rate.cdc", [])
    Test.expect(res, Test.beFailed())
}

import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "FlowCreditMarketMath"
import "FCMInterestRates"
import "FCMTokenState"
import "../test_helpers.cdc"

// =============================================================================
// Advanced Interest Curve Tests
// =============================================================================
// These tests verify critical edge cases and mathematical correctness:
// 1. Curve configuration validation
// 2. Exact compounding verification - proves compound interest formula is correct
// 3. Rate calculation verification across different utilization levels
// 4. Curve change behavior with config updates
// =============================================================================

// Time constants
access(all) let TEN_DAYS: Fix64 = 864000.0
access(all) let THIRTY_DAYS: Fix64 = 2592000.0   // 30 * 86400
access(all) let ONE_YEAR: Fix64 = 31536000.0     // 365 * 86400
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

// =============================================================================
// Test 1: Fixed Rate Curve with Multiple Rate Values
// =============================================================================
// This test verifies that FixedRateInterestCurve returns the correct rate
// regardless of credit/debit balances.
// =============================================================================
access(all)
fun test_fixed_rate_curve_multiple_rates() {
    // Test various fixed rates
    let testRates: [UFix128] = [0.0, 0.01, 0.05, 0.10, 0.15, 0.50, 1.0]

    for rate in testRates {
        let config = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: rate)
        let curve = FCMInterestRates.FixedRateInterestCurve(config)

        // Test with various balance combinations
        let r1 = curve.interestRate(creditBalance: 0.0, debitBalance: 0.0)
        Test.assertEqual(rate, r1)

        let r2 = curve.interestRate(creditBalance: 100.0, debitBalance: 0.0)
        Test.assertEqual(rate, r2)

        let r3 = curve.interestRate(creditBalance: 0.0, debitBalance: 100.0)
        Test.assertEqual(rate, r3)

        let r4 = curve.interestRate(creditBalance: 50.0, debitBalance: 50.0)
        Test.assertEqual(rate, r4)

        let r5 = curve.interestRate(creditBalance: 1_000_000.0, debitBalance: 500_000.0)
        Test.assertEqual(rate, r5)

        log("Fixed rate \(rate) verified across all balance scenarios")
    }

    log("=== TEST PASSED ===")
    log("Fixed rate curve returns constant rate regardless of balances")
}

// =============================================================================
// Test 2: Kink Curve Rate Progression
// =============================================================================
// This test verifies the kink curve calculates rates correctly as utilization
// moves from 0% through the kink point to 100%.
// =============================================================================
access(all)
fun test_kink_curve_rate_progression() {
    // Configure a standard kink curve:
    // - 80% optimal utilization
    // - 1% base rate
    // - 4% slope1 (applied before kink)
    // - 60% slope2 (applied after kink)
    let config = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config)

    // Test progression of rates from 0% to 100% utilization
    // Utilization = debit / (credit + debit)

    // 0% utilization (no debt): should return base rate
    let rate0 = curve.interestRate(creditBalance: 100.0, debitBalance: 0.0)
    Test.assertEqual(0.01 as UFix128, rate0)
    log("0% utilization rate: \(rate0) (expected 0.01)")

    // 20% utilization: rate = 0.01 + 0.04 * (0.20/0.80) = 0.01 + 0.01 = 0.02
    let rate20 = curve.interestRate(creditBalance: 80.0, debitBalance: 20.0)
    Test.assertEqual(0.02 as UFix128, rate20)
    log("20% utilization rate: \(rate20) (expected 0.02)")

    // 40% utilization: rate = 0.01 + 0.04 * (0.40/0.80) = 0.01 + 0.02 = 0.03
    let rate40 = curve.interestRate(creditBalance: 60.0, debitBalance: 40.0)
    Test.assertEqual(0.03 as UFix128, rate40)
    log("40% utilization rate: \(rate40) (expected 0.03)")

    // 60% utilization: rate = 0.01 + 0.04 * (0.60/0.80) = 0.01 + 0.03 = 0.04
    let rate60 = curve.interestRate(creditBalance: 40.0, debitBalance: 60.0)
    Test.assertEqual(0.04 as UFix128, rate60)
    log("60% utilization rate: \(rate60) (expected 0.04)")

    // 80% utilization (at kink): rate = 0.01 + 0.04 = 0.05
    let rate80 = curve.interestRate(creditBalance: 20.0, debitBalance: 80.0)
    Test.assertEqual(0.05 as UFix128, rate80)
    log("80% utilization (kink) rate: \(rate80) (expected 0.05)")

    // 90% utilization (after kink):
    // excessUtilization = 0.90 - 0.80 = 0.10
    // maxExcess = 1.0 - 0.80 = 0.20
    // excessFactor = 0.10 / 0.20 = 0.5
    // rate = 0.01 + 0.04 + 0.60 * 0.5 = 0.05 + 0.30 = 0.35
    let rate90 = curve.interestRate(creditBalance: 10.0, debitBalance: 90.0)
    Test.assertEqual(0.35 as UFix128, rate90)
    log("90% utilization rate: \(rate90) (expected 0.35)")

    // 100% utilization: rate = 0.01 + 0.04 + 0.60 = 0.65
    let rate100 = curve.interestRate(creditBalance: 0.0, debitBalance: 100.0)
    Test.assertEqual(0.65 as UFix128, rate100)
    log("100% utilization rate: \(rate100) (expected 0.65)")

    log("=== TEST PASSED ===")
    log("Kink curve rate progression verified from 0% to 100% utilization")
}

// =============================================================================
// Test 3: Per-Second Interest Rate Calculation
// =============================================================================
// This test verifies the per-second interest rate calculation is correct.
// Formula: perSecondRate = 1 + yearlyRate / secondsPerYear
// =============================================================================
access(all)
fun test_per_second_interest_rate_calculation() {
    let secondsPerYear: UFix128 = 31536000.0 // 365 * 24 * 60 * 60

    // Test 5% APY
    let rate5 = FCMInterestRates.perSecondInterestRate(yearlyRate: 0.05)
    let expected5: UFix128 = 1.0 + (0.05 / secondsPerYear)
    Test.assertEqual(expected5, rate5)
    log("5% APY per-second rate: \(rate5)")

    // Test 10% APY
    let rate10 = FCMInterestRates.perSecondInterestRate(yearlyRate: 0.10)
    let expected10: UFix128 = 1.0 + (0.10 / secondsPerYear)
    Test.assertEqual(expected10, rate10)
    log("10% APY per-second rate: \(rate10)")

    // Test 15% APY
    let rate15 = FCMInterestRates.perSecondInterestRate(yearlyRate: 0.15)
    let expected15: UFix128 = 1.0 + (0.15 / secondsPerYear)
    Test.assertEqual(expected15, rate15)
    log("15% APY per-second rate: \(rate15)")

    // Test 0% APY
    let rate0 = FCMInterestRates.perSecondInterestRate(yearlyRate: 0.0)
    Test.assertEqual(1.0 as UFix128, rate0)
    log("0% APY per-second rate: \(rate0)")

    log("=== TEST PASSED ===")
    log("Per-second interest rate calculations verified")
}

// =============================================================================
// Test 4: Compound Interest Index Calculation
// =============================================================================
// This test verifies the compound interest index calculation.
// Formula: newIndex = oldIndex * perSecondRate ^ elapsedSeconds
// =============================================================================
access(all)
fun test_compound_interest_index_calculation() {
    let secondsPerYear: UFix128 = 31536000.0
    let oneYearSeconds: UFix64 = 31536000

    // Test 10% APY compounded for 1 year
    // Expected effective rate: (1 + 0.10/31536000)^31536000 - 1 approx 10.517%
    let yearlyRate: UFix128 = 0.10
    let perSecondRate = FCMInterestRates.perSecondInterestRate(yearlyRate: yearlyRate)

    let startIndex: UFix128 = 1.0
    let finalIndex = FCMInterestRates.compoundInterestIndex(
        oldIndex: startIndex,
        perSecondRate: perSecondRate,
        elapsedSeconds: oneYearSeconds
    )

    // The effective annual rate should be approximately 10.517%
    let effectiveRate = finalIndex - 1.0
    log("10% APY compounded for 1 year:")
    log("  Final index: \(finalIndex)")
    log("  Effective annual rate: \(effectiveRate)")

    // Verify within tolerance (should be close to 0.10517)
    let expectedEffectiveRate: UFix128 = 0.10517091807564771
    let tolerance: UFix128 = 0.0001
    let diff = effectiveRate > expectedEffectiveRate
        ? effectiveRate - expectedEffectiveRate
        : expectedEffectiveRate - effectiveRate

    Test.assert(
        diff < tolerance,
        message: "Effective rate should be ~0.10517. Actual: \(effectiveRate)"
    )

    // Test with a starting index > 1 (simulating accumulated interest)
    let startIndex2: UFix128 = 1.5
    let finalIndex2 = FCMInterestRates.compoundInterestIndex(
        oldIndex: startIndex2,
        perSecondRate: perSecondRate,
        elapsedSeconds: oneYearSeconds
    )

    // The ratio should be the same
    let ratio = finalIndex2 / startIndex2
    let expectedRatio = finalIndex / startIndex
    log("Starting from index 1.5:")
    log("  Final index: \(finalIndex2)")
    log("  Ratio: \(ratio)")

    let ratioDiff = ratio > expectedRatio ? ratio - expectedRatio : expectedRatio - ratio
    Test.assert(
        ratioDiff < tolerance,
        message: "Growth ratio should be consistent. Expected: \(expectedRatio), Actual: \(ratio)"
    )

    log("=== TEST PASSED ===")
    log("Compound interest index calculation verified")
}

// =============================================================================
// Test 5: Rate Change Ratios
// =============================================================================
// This test verifies that different interest rates produce proportionally
// different growth amounts over the same time period.
// =============================================================================
access(all)
fun test_rate_change_ratios() {
    let secondsPerYear: UFix64 = 31536000
    let tenDaySeconds: UFix64 = 864000

    // Calculate growth at 5% APY for 10 days
    let rate1: UFix128 = 0.05
    let perSecond1 = FCMInterestRates.perSecondInterestRate(yearlyRate: rate1)
    let index1 = FCMInterestRates.compoundInterestIndex(
        oldIndex: 1.0,
        perSecondRate: perSecond1,
        elapsedSeconds: tenDaySeconds
    )
    let growth1 = index1 - 1.0
    log("5% APY for 10 days - growth factor: \(growth1)")

    // Calculate growth at 15% APY for 10 days
    let rate2: UFix128 = 0.15
    let perSecond2 = FCMInterestRates.perSecondInterestRate(yearlyRate: rate2)
    let index2 = FCMInterestRates.compoundInterestIndex(
        oldIndex: 1.0,
        perSecondRate: perSecond2,
        elapsedSeconds: tenDaySeconds
    )
    let growth2 = index2 - 1.0
    log("15% APY for 10 days - growth factor: \(growth2)")

    // Calculate growth at 10% APY for 10 days
    let rate3: UFix128 = 0.10
    let perSecond3 = FCMInterestRates.perSecondInterestRate(yearlyRate: rate3)
    let index3 = FCMInterestRates.compoundInterestIndex(
        oldIndex: 1.0,
        perSecondRate: perSecond3,
        elapsedSeconds: tenDaySeconds
    )
    let growth3 = index3 - 1.0
    log("10% APY for 10 days - growth factor: \(growth3)")

    // Verify ratios
    // 15% / 5% should be approximately 3x
    let ratio21 = growth2 / growth1
    log("15% / 5% ratio (should be ~3): \(ratio21)")
    Test.assert(
        ratio21 >= 2.9 && ratio21 <= 3.1,
        message: "15%/5% growth ratio should be ~3. Actual: \(ratio21)"
    )

    // 10% / 5% should be approximately 2x
    let ratio31 = growth3 / growth1
    log("10% / 5% ratio (should be ~2): \(ratio31)")
    Test.assert(
        ratio31 >= 1.9 && ratio31 <= 2.1,
        message: "10%/5% growth ratio should be ~2. Actual: \(ratio31)"
    )

    // 15% / 10% should be approximately 1.5x
    let ratio23 = growth2 / growth3
    log("15% / 10% ratio (should be ~1.5): \(ratio23)")
    Test.assert(
        ratio23 >= 1.4 && ratio23 <= 1.6,
        message: "15%/10% growth ratio should be ~1.5. Actual: \(ratio23)"
    )

    log("=== TEST PASSED ===")
    log("Rate change ratios verified")
}

// =============================================================================
// Test 6: Curve Configuration Update
// =============================================================================
// This test verifies that curve configurations can be updated correctly.
// =============================================================================
access(all)
fun test_curve_configuration_update() {
    // Create initial fixed rate curve at 5%
    let config1 = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.05)
    let curve = FCMInterestRates.FixedRateInterestCurve(config1)

    let rate1 = curve.interestRate(creditBalance: 100.0, debitBalance: 50.0)
    Test.assertEqual(0.05 as UFix128, rate1)
    log("Initial rate: \(rate1)")

    // Update to 10%
    let config2 = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.10)
    curve.updateConfig(config2)

    let rate2 = curve.interestRate(creditBalance: 100.0, debitBalance: 50.0)
    Test.assertEqual(0.10 as UFix128, rate2)
    log("After update to 10%: \(rate2)")

    // Update to 15%
    let config3 = FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.15)
    curve.updateConfig(config3)

    let rate3 = curve.interestRate(creditBalance: 100.0, debitBalance: 50.0)
    Test.assertEqual(0.15 as UFix128, rate3)
    log("After update to 15%: \(rate3)")

    log("=== TEST PASSED ===")
    log("Curve configuration updates work correctly")
}

// =============================================================================
// Test 7: Kink Curve Configuration Update
// =============================================================================
// This test verifies that kink curve configurations can be updated correctly.
// =============================================================================
access(all)
fun test_kink_curve_configuration_update() {
    // Create initial kink curve
    let config1 = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.80,
        baseRate: 0.01,
        slope1: 0.04,
        slope2: 0.60
    )
    let curve = FCMInterestRates.KinkInterestCurve(config1)

    // At 50% utilization: rate = 0.01 + 0.04 * (0.50/0.80) = 0.035
    let rate1 = curve.interestRate(creditBalance: 50.0, debitBalance: 50.0)
    Test.assertEqual(0.035 as UFix128, rate1)
    log("Initial rate at 50% util: \(rate1)")

    // Update to different parameters
    let config2 = FCMInterestRates.KinkInterestCurveConfig(
        optimalUtilization: 0.70,
        baseRate: 0.02,
        slope1: 0.06,
        slope2: 0.80
    )
    curve.updateConfig(config2)

    // At 50% utilization with new params: rate = 0.02 + 0.06 * (0.50/0.70) = 0.02 + 0.0428... = 0.0628...
    let rate2 = curve.interestRate(creditBalance: 50.0, debitBalance: 50.0)
    let expectedRate2: UFix128 = 0.02 + (0.06 * (0.50 / 0.70))

    // Check within tolerance due to floating point
    let diff = rate2 > expectedRate2 ? rate2 - expectedRate2 : expectedRate2 - rate2
    Test.assert(
        diff < 0.0001,
        message: "Rate should be ~\(expectedRate2). Actual: \(rate2)"
    )
    log("After update at 50% util: \(rate2) (expected ~\(expectedRate2))")

    log("=== TEST PASSED ===")
    log("Kink curve configuration updates work correctly")
}

// =============================================================================
// Test 8: Scaled Balance Conversions
// =============================================================================
// This test verifies the scaled balance to true balance conversions.
// =============================================================================
access(all)
fun test_scaled_balance_conversions() {
    // With interest index of 1.0, scaled = true
    let scaled1: UFix128 = 100.0
    let index1: UFix128 = 1.0
    let true1 = FCMInterestRates.scaledBalanceToTrueBalance(scaled1, interestIndex: index1)
    Test.assertEqual(100.0 as UFix128, true1)
    log("Index 1.0: scaled 100 -> true \(true1)")

    // With interest index of 1.1 (10% accumulated interest)
    let index2: UFix128 = 1.1
    let true2 = FCMInterestRates.scaledBalanceToTrueBalance(scaled1, interestIndex: index2)
    Test.assertEqual(110.0 as UFix128, true2)
    log("Index 1.1: scaled 100 -> true \(true2)")

    // Reverse: true to scaled
    let scaledBack = FCMInterestRates.trueBalanceToScaledBalance(true2, interestIndex: index2)
    let diff = scaledBack > scaled1 ? scaledBack - scaled1 : scaled1 - scaledBack
    Test.assert(
        diff < 0.0001,
        message: "Round-trip conversion failed. Expected: \(scaled1), Actual: \(scaledBack)"
    )
    log("Index 1.1: true 110 -> scaled \(scaledBack)")

    // With larger interest index (50% accumulated interest)
    let index3: UFix128 = 1.5
    let true3 = FCMInterestRates.scaledBalanceToTrueBalance(scaled1, interestIndex: index3)
    Test.assertEqual(150.0 as UFix128, true3)
    log("Index 1.5: scaled 100 -> true \(true3)")

    log("=== TEST PASSED ===")
    log("Scaled balance conversions work correctly")
}

// =============================================================================
// Test 9: Exact Compounding Verification (1 Year at Various Rates)
// =============================================================================
// This test verifies the exact effective annual rates for different APYs.
// =============================================================================
access(all)
fun test_exact_compounding_various_rates() {
    let oneYearSeconds: UFix64 = 31536000
    let tolerance: UFix128 = 0.0001

    // Test cases: (yearlyRate, expectedEffectiveRate)
    // These are mathematically derived: (1 + r/31536000)^31536000 - 1
    let testCases: [[UFix128]] = [
        [0.05, 0.05127109637602412],   // 5% APY -> ~5.127% effective
        [0.10, 0.10517091807564771],   // 10% APY -> ~10.517% effective
        [0.15, 0.16183424272828306],   // 15% APY -> ~16.183% effective
        [0.20, 0.22140275816016983]    // 20% APY -> ~22.140% effective
    ]

    for testCase in testCases {
        let yearlyRate = testCase[0]
        let expectedEffective = testCase[1]

        let perSecondRate = FCMInterestRates.perSecondInterestRate(yearlyRate: yearlyRate)
        let finalIndex = FCMInterestRates.compoundInterestIndex(
            oldIndex: 1.0,
            perSecondRate: perSecondRate,
            elapsedSeconds: oneYearSeconds
        )
        let actualEffective = finalIndex - 1.0

        let diff = actualEffective > expectedEffective
            ? actualEffective - expectedEffective
            : expectedEffective - actualEffective

        Test.assert(
            diff < tolerance,
            message: "\(yearlyRate * 100.0)% APY: expected effective ~\(expectedEffective), actual: \(actualEffective)"
        )

        log("\(yearlyRate * 100.0)% APY -> \(actualEffective * 100.0)% effective (expected ~\(expectedEffective * 100.0)%)")
    }

    log("=== TEST PASSED ===")
    log("Exact compounding verified for multiple APY rates")
}

// =============================================================================
// Test 10: Zero Time Delta (No Interest Accrual)
// =============================================================================
// This test verifies that with zero elapsed time, no interest accrues.
// =============================================================================
access(all)
fun test_zero_time_delta_no_interest() {
    let perSecondRate = FCMInterestRates.perSecondInterestRate(yearlyRate: 0.10)

    // Zero seconds elapsed should result in no change
    let startIndex: UFix128 = 1.5
    let finalIndex = FCMInterestRates.compoundInterestIndex(
        oldIndex: startIndex,
        perSecondRate: perSecondRate,
        elapsedSeconds: 0
    )

    Test.assertEqual(startIndex, finalIndex)
    log("Zero time delta: index unchanged (\(startIndex) -> \(finalIndex))")

    log("=== TEST PASSED ===")
    log("Zero time delta correctly produces no interest accrual")
}

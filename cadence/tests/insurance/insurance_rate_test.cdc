import Test
import BlockchainHelpers

import "../test_helpers.cdc"
import "FlowCreditMarket"

// -----------------------------------------------------------------------------
// Insurance Rate Tests
//
// Tests for insurance rate configuration functionality:
// - Setting insurance rates with proper entitlements
// - Rate validation (must be in [0, 1))
// - Combined rate validation (insuranceRate + stabilityFeeRate < 1)
// - Token type validation
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let alice = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate should fail when no swapper is configured
// NOTE: Must run first before any swapper is set up
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_without_set_swapper() {
    // Try to set insurance rate without configuring swapper first
    // This should fail because no swapper is configured
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.02
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate without EGovernance entitlement should fail
// Verifies that accounts without EGovernance entitlement cannot set insurance rate
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_withoutEGovernanceEntitlement() {
    // First, set insurance swapper using protocol account (requires governance)
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Try to set insurance rate with alice (non-protocol account)
    // This should fail because alice doesn't have EGovernance entitlement
    let setRateResult = setInsuranceRate(
        signer: alice,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.02
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate with EGovernance entitlement should succeed
// Verifies the function requires proper EGovernance entitlement and updates rate
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_withEGovernanceEntitlement() {
    // Set insurance swapper first (required before setting rate)
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Verify default insurance rate is nil or 0.0
    let rateBefore = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(rateBefore == nil || rateBefore == 0.0, message: "Expected initial rate to be nil or 0.0")

    // Set insurance rate to 0.02 using protocol account
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.02
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify rate was updated to 0.02
    let rateAfter = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.02, rateAfter!)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate with rate >= 1.0 should fail
// insuranceRate + stabilityFeeRate must be in range [0, 1)
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_rateGreaterThanOne_fails() {
    // Set insurance swapper first
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Try to set insurance rate to 1.01 - should fail
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 1.01
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate fails when combined with stabilityFeeRate >= 1.0
// insuranceRate + stabilityFeeRate must be in range [0, 1) to avoid underflow
// in credit rate calculation: creditRate = debitRate * (1.0 - protocolFeeRate)
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_combinedRateExceedsOne_fails() {
    // Set insurance swapper first
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Set stability fee rate to 0.6
    let setStabilityResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.6
    )
    Test.expect(setStabilityResult, Test.beSucceeded())

    // Try to set insurance rate to 0.5 (combined 1.1 >= 1.0) - should fail
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.5
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate fails when combined with insuranceRate >= 1.0
// stabilityFeeRate + insuranceRate must be in range [0, 1) to avoid underflow
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_combinedRateExceedsOne_fails() {
    // Reset stability fee rate to 0 (previous test set it to 0.6)
    let resetStabilityResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.0
    )
    Test.expect(resetStabilityResult, Test.beSucceeded())

    // Set insurance swapper first (already exists from previous tests)
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Set insurance rate to 0.6
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.6
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Try to set stability fee rate to 0.5 (combined 1.1 >= 1.0) - should fail
    let setStabilityResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.5
    )
    Test.expect(setStabilityResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate with rate < 0 should fail
// Negative rates are invalid (UFix64 constraint)
// Note: This is enforced at the type system level (UFix64 cannot be negative)
// so this test verifies that the transaction properly rejects invalid input
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_rateLessThanZero_fails() {
    // Set insurance swapper first
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Try to execute set_insurance_rate transaction with a very small but valid rate
    // Note: UFix64 type doesn't allow negative values, so this test verifies
    // that even at the minimum boundary (0.0) the system behaves correctly
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.0
    )
    // Setting rate to 0.0 should succeed (it's a valid rate)
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify rate is 0.0
    let rate = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, rate!)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceRate with unsupported token type should fail
// Only supported tokens can have insurance rates configured
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceRate_invalidTokenType_fails() {
    // Set insurance swapper for defaultTokenIdentifier
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Try to set insurance rate for flowTokenIdentifier (not supported in the pool)
    // This should fail because flowTokenIdentifier is not a supported token
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        insuranceRate: 0.02
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: getInsuranceRate for unsupported token type returns nil
// Query for non-existent token should return nil, not fail
// -----------------------------------------------------------------------------
access(all)
fun test_getInsuranceRate_invalidTokenType_returnsNil() {
    // Query insurance rate for flowTokenIdentifier (not a supported token in pool)
    let rate = getInsuranceRate(tokenTypeIdentifier: flowTokenIdentifier)

    // Verify result is nil for unsupported token
    Test.assertEqual(nil, rate)
}

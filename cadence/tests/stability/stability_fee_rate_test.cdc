import Test
import BlockchainHelpers

import "FlowCreditMarket"
import "FCMStabilityFee"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Stability Fee Rate Tests
//
// Tests for stability fee rate configuration functionality:
// - Setting stability rates with proper entitlements
// - Rate validation (must be in [0, 1))
// - Combined rate validation (stabilityFeeRate + insuranceRate < 1)
// - Token type validation
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let alice = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate without EGovernance entitlement should fail
// Verifies that accounts without EGovernance entitlement cannot set stability rate
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_withoutEGovernanceEntitlement() {
    // Try to set stability fee rate with alice (non-protocol account)
    // This should fail because alice doesn't have EGovernance entitlement
    let setRateResult = setStabilityFeeRate(
        signer: alice,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate with EGovernance entitlement should succeed
// Verifies the function requires proper EGovernance entitlement and updates rate
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_withEGovernanceEntitlement() {
    // Verify default stability fee rate is nil or 0.0
    let rateBefore = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(rateBefore == nil || rateBefore == 0.0, message: "Expected initial rate to be nil or 0.0")

    // Set stability fee rate to 0.05 using protocol account
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify rate was updated to 0.05
    let rateAfter = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.05, rateAfter!)
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate with rate >= 1.0 should fail
// stabilityFeeRate must be in range [0, 1)
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_rateGreaterThanOne_fails() {
    // Try to set stability fee rate to 1.01 - should fail
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 1.01
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate with rate = 0.0 should succeed
// Zero rate is valid
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_zeroRate_succeeds() {
    // Set stability fee rate to 0.0 - should succeed
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.0
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify rate is 0.0
    let rate = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, rate!)
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate with unsupported token type should fail
// Only supported tokens can have stability rates configured
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_invalidTokenType_fails() {
    // Try to set stability fee rate for flowTokenIdentifier (not supported in the pool)
    // This should fail because flowTokenIdentifier is not a supported token
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setRateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: getStabilityFeeRate for unsupported token type returns nil
// Query for non-existent token should return nil, not fail
// -----------------------------------------------------------------------------
access(all)
fun test_getStabilityFeeRate_invalidTokenType_returnsNil() {
    // Query stability fee rate for flowTokenIdentifier (not a supported token in pool)
    let rate = getStabilityFeeRate(tokenTypeIdentifier: flowTokenIdentifier)

    // Verify result is nil for unsupported token
    Test.assert(rate == nil, message: "Rate should be nil for unsupported token")
}

// -----------------------------------------------------------------------------
// Test: setStabilityFeeRate can update existing rate
// Verifies that an existing rate can be changed
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_updateExistingRate_succeeds() {
    // Set initial rate to 0.05
    let setResult1 = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setResult1, Test.beSucceeded())

    let rateAfterFirst = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.05, rateAfterFirst!)

    // Update to new rate 0.10
    let setResult2 = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.10
    )
    Test.expect(setResult2, Test.beSucceeded())

    // Verify rate was updated
    let rateAfterUpdate = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.10, rateAfterUpdate!)
}

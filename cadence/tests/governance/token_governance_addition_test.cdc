import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Token Governance Addition Test
// Tests for adding supported tokens and handling duplicate additions.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let alice = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Adding a new supported token succeeds
// Verifies that a new token can be added to the pool
// -----------------------------------------------------------------------------
access(all)
fun test_addSupportedToken_succeeds() {
    // Add FLOW token support
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )

    // Verify token is now supported by setting deposit cap (helper does internal assertion)
    setDepositCapacityCap(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        cap: 1_000_000.0
    )
}

// -----------------------------------------------------------------------------
// Test: Adding a duplicate token fails
// Verifies that adding an already-supported token fails
// -----------------------------------------------------------------------------
access(all)
fun test_addSupportedToken_duplicateFails() {
    // First add FLOW token
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )

    // Try to add FLOW token again - should fail
    let duplicateResult = addSupportedTokenZeroRateCurveWithResult(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    Test.expect(duplicateResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Adding supported token without governance entitlement fails
// Verifies that only governance accounts can add tokens
// -----------------------------------------------------------------------------
access(all)
fun test_addSupportedToken_withoutGovernance_fails() {
    // Alice (non-protocol account) tries to add token support
    // This should fail because alice doesn't have EGovernance entitlement
    let addResult = addSupportedTokenZeroRateCurveWithResult(
        signer: alice,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    Test.expect(addResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Adding token with invalid collateral factor fails
// Collateral factor should be in valid range
// -----------------------------------------------------------------------------
access(all)
fun test_addSupportedToken_invalidCollateralFactor_fails() {
    // Try to add with collateral factor > 1.0
    let addResult = addSupportedTokenZeroRateCurveWithResult(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 1.5,
        borrowFactor: 1.0
    )
    Test.expect(addResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Default token (MOET) is already supported after pool creation
// Verifies that the pool's default token is automatically supported
// -----------------------------------------------------------------------------
access(all)
fun test_defaultToken_alreadySupported() {
    // Try to add the default token again - should fail because it's already supported
    let addResult = addSupportedTokenZeroRateCurveWithResult(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        collateralFactor: 1.0,
        borrowFactor: 1.0
    )
    Test.expect(addResult, Test.beFailed())
}

import Test
import BlockchainHelpers

import "../test_helpers.cdc"
import "FlowCreditMarket"

// -----------------------------------------------------------------------------
// Insurance Swapper Tests
//
// Tests for insurance swapper configuration functionality:
// - Setting/updating/removing insurance swappers
// - Access control (EGovernance entitlement)
// - Input/output type validation
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let alice = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)
    // Note: The default token is automatically added during pool creation and extensions
    // attach their attachments during onRegistered, so no need to call addSupportedTokenZeroRateCurve
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper with valid configuration should succeed
// Verifies that a valid insurance swapper can be set for a token type
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_success() {
    // Verify no swapper exists initially
    let existsBefore = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(false, existsBefore)

    // Set insurance swapper for defaultTokenIdentifier with priceRatio 1.0
    let setResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setResult, Test.beSucceeded())

    // Verify swapper is now configured
    let existsAfter = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfter)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper can update existing swapper
// Verifies that an existing swapper can be replaced with a new one
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_updateExistingSwapper_success() {
    // Set initial swapper with priceRatio 1.0
    let setResult1 = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setResult1, Test.beSucceeded())

    let existsAfterFirst = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfterFirst)

    // Update to new swapper with priceRatio 2.0
    let setResult2 = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 2.0
    )
    Test.expect(setResult2, Test.beSucceeded())

    // Verify swapper is still configured
    let existsAfterUpdate = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfterUpdate)
}

// -----------------------------------------------------------------------------
// Test: removeInsuranceSwapper should remove configured swapper
// Verifies that an insurance swapper can be removed after being set
// -----------------------------------------------------------------------------
access(all)
fun test_removeInsuranceSwapper_success() {
    // Set a swapper
    let setResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setResult, Test.beSucceeded())

    // Verify swapper is configured
    let existsAfterSet = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfterSet)

    // Remove swapper
    let removeResult = removeInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(removeResult, Test.beSucceeded())

    // Verify swapper is no longer configured
    let existsAfterRemove = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(false, existsAfterRemove)
}

// -----------------------------------------------------------------------------
// Test: test_remove_insuranceSwapper_failed should not remove configured swapper
// Verifies that an insurance swapper cannot be removed when insurance rate is being set
// -----------------------------------------------------------------------------
access(all)
fun test_remove_insuranceSwapper_failed() {
    // Set a swapper
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Verify swapper is configured
    let existsAfterSet = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfterSet)

    // Set insurance rate to 0.001
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.001
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Try to remove swapper - should fail because insurance rate is non-zero
    let removeResult = removeInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(removeResult, Test.beFailed())

    // Verify swapper still exists
    let existsAfterFailedRemove = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, existsAfterFailedRemove)
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper without EGovernance entitlement should fail
// Verifies that accounts without EGovernance entitlement cannot set swapper
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_withoutEGovernanceEntitlement_fails() {
    // Try to set swapper using alice (non-protocol account)
    // This should fail because alice doesn't have a Pool or EGovernance entitlement
    let setResult = setInsuranceSwapper(
        signer: alice,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper with invalid token identifier should fail
// Verifies that non-existent token types are rejected
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_invalidTokenTypeIdentifier_fails() {
    // Try to set swapper for "InvalidTokenType" - should fail
    let setResult = _executeTransaction(
        "../transactions/flow-credit-market/pool-governance/set_insurance_swapper_mock.cdc",
        ["InvalidTokenType", 1.0, "InvalidTokenType", defaultTokenIdentifier],
        protocolAccount
    )
    Test.expect(setResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper with empty token identifier should fail
// Verifies that empty string token identifiers are rejected
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_emptyTokenTypeIdentifier_fails() {
    // Try to set swapper for empty string "" - should fail
    let setResult = _executeTransaction(
        "../transactions/flow-credit-market/pool-governance/set_insurance_swapper_mock.cdc",
        ["", 1.0, "", defaultTokenIdentifier],
        protocolAccount
    )
    Test.expect(setResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper with wrong output type should fail
// Swapper must output MOET (insurance fund denomination)
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_wrongOutputType_fails() {
    // Try to set a swapper that outputs flowTokenIdentifier instead of MOET
    // Swapper output type must be MOET for insurance
    let setResult = _executeTransaction(
        "../transactions/flow-credit-market/pool-governance/set_insurance_swapper_mock.cdc",
        [defaultTokenIdentifier, 1.0, defaultTokenIdentifier, flowTokenIdentifier],
        protocolAccount
    )
    Test.expect(setResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: setInsuranceSwapper with wrong input type should fail
// Swapper input type must match the token type being configured
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapper_wrongInputType_fails() {
    // Try to set a swapper with wrong input type
    // Input type (flowTokenIdentifier) doesn't match the token type being configured (defaultTokenIdentifier)
    let setResult = _executeTransaction(
        "../transactions/flow-credit-market/pool-governance/set_insurance_swapper_mock.cdc",
        [defaultTokenIdentifier, 1.0, flowTokenIdentifier, defaultTokenIdentifier],
        protocolAccount
    )
    Test.expect(setResult, Test.beFailed())
}

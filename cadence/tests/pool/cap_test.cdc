import Test
import BlockchainHelpers

import "FlowCreditMarket"
import "FCMEntitlements"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Pool Capability Tests
//
// Tests for capability-based access control:
// - Position creation requires EParticipant entitlement
// - Beta capability grant/claim workflow
// - Reserve balance verification
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let alice = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    let exists = poolExists(address: protocolAccount.address)
    Test.assert(exists, message: "Pool should exist after creation")

    // Verify reserve balance is zero initially
    let reserveBal = getReserveBalance(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, reserveBal)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Position Creation Fails Without EParticipant
// -----------------------------------------------------------------------------
// Verifies that position creation fails when user doesn't have EParticipant capability
access(all)
fun test_position_creation_fails_without_eparticipant() {
    // Transfer Flow tokens to alice (who does NOT have beta access)
    transferFlowTokens(to: alice, amount: 100.0)

    // Alice tries to create a wrapped position WITHOUT having beta capability
    // This should fail because alice doesn't have EParticipant entitlement
    let createResult = _executeTransaction(
        "../transactions/mock-flow-credit-market-consumer/create_wrapped_position.cdc",
        [100.0, /storage/flowTokenVault, true],
        alice
    )
    Test.expect(createResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Position Creation Succeeds With EParticipant
// -----------------------------------------------------------------------------
// Verifies that position creation succeeds when user has proper EParticipant capability
access(all)
fun test_position_creation_succeeds_with_eparticipant() {
    // Add Flow as supported collateral
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)

    // Grant beta access to consumer account
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 100.0)

    // Consumer account creates a wrapped position WITH beta capability
    // This should succeed because consumerAccount has EParticipant entitlement
    let createResult = _executeTransaction(
        "../transactions/mock-flow-credit-market-consumer/create_wrapped_position.cdc",
        [100.0, /storage/flowTokenVault, true],
        consumerAccount
    )
    Test.expect(createResult, Test.beSucceeded())
}

// -----------------------------------------------------------------------------
// Test: Negative Capability Test
// -----------------------------------------------------------------------------
// Verifies that governance operations fail without proper capability
access(all)
fun test_negative_cap() {
    // Alice (non-protocol account without governance capability) tries to add supported token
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
// Test: Beta Capability Grant Workflow
// -----------------------------------------------------------------------------
// Verifies the beta capability grant workflow:
// - Protocol account grants beta capability to consumerAccount
// - Position creation succeeds after grant
// Note: MockFlowCreditMarketConsumer loads the capability from its contract account (consumerAccount),
// so the grant must be to consumerAccount for position creation to work.
access(all)
fun test_beta_capability_grant_workflow() {
    // Add Flow as supported collateral
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)

    // Verify consumerAccount cannot create position before grant
    // (MockFlowCreditMarketConsumer loads capability from its own storage at consumerAccount)
    transferFlowTokens(to: consumerAccount, amount: 100.0)
    let failedResult = _executeTransaction(
        "../transactions/mock-flow-credit-market-consumer/create_wrapped_position.cdc",
        [50.0, /storage/flowTokenVault, true],
        consumerAccount
    )
    Test.expect(failedResult, Test.beFailed())

    // Grant beta access to consumerAccount (where MockFlowCreditMarketConsumer is deployed)
    let grantResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(grantResult, Test.beSucceeded())

    // Now consumerAccount can create a position
    let successResult = _executeTransaction(
        "../transactions/mock-flow-credit-market-consumer/create_wrapped_position.cdc",
        [50.0, /storage/flowTokenVault, true],
        consumerAccount
    )
    Test.expect(successResult, Test.beSucceeded())

    // Verify position was created by checking position health
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health > 0.0, message: "Position should have health > 0")
}

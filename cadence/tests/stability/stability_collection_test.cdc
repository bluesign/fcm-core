import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "FCMStabilityFee"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Stability Collection Tests
//
// Tests for stability fee collection functionality:
// - Collection with zero rate
// - Collection with zero debit balance
// - Collection updates timestamp
// - Full collection workflow
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Add FlowToken as a supported collateral type
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: collectStability when rate is zero
// When stability fee rate is 0, no collection should occur
// -----------------------------------------------------------------------------
access(all)
fun test_collectStability_zeroRate_collectsNothing() {
    // Verify default stability fee rate is 0
    let rate = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(rate == nil || rate == 0.0, message: "Expected rate to be nil or 0.0")

    // Get initial stability fund balance
    let balanceBefore = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceBefore == nil || balanceBefore == 0.0, message: "Expected balance to be nil or 0.0")

    // Move time
    Test.moveTime(by: 86400.0)

    // Collect stability - should succeed but collect nothing
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify balance unchanged
    let balanceAfter = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceAfter == nil || balanceAfter == 0.0, message: "Expected balance to remain nil or 0.0")
}

// -----------------------------------------------------------------------------
// Test: collectStability when totalDebitBalance == 0
// When no borrows have occurred, no stability can be collected
// -----------------------------------------------------------------------------
access(all)
fun test_collectStability_zeroDebitBalance_collectsNothing() {
    // Set stability fee rate
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Get initial stability fund balance
    let balanceBefore = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceBefore == nil || balanceBefore == 0.0, message: "Expected balance to be nil or 0.0")

    // Move time
    Test.moveTime(by: 86400.0)

    // Collect stability - should succeed but collect nothing (no debit balance)
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify balance unchanged
    let balanceAfter = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceAfter == nil || balanceAfter == 0.0, message: "Expected balance to remain nil or 0.0")
}

// -----------------------------------------------------------------------------
// Test: collectStability updates last collection time
// Verifies timestamp is updated after collection
// -----------------------------------------------------------------------------
access(all)
fun test_collectStability_updatesTimestamp() {
    // Set stability fee rate
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Get initial timestamp
    let timestampBefore = getLastStabilityCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(timestampBefore != nil, message: "Timestamp should exist")

    // Move time
    Test.moveTime(by: 86400.0)

    // Collect stability
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify timestamp was updated
    let timestampAfter = getLastStabilityCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(timestampAfter != nil, message: "Timestamp should exist after collection")
    Test.assert(timestampAfter! > timestampBefore!, message: "Timestamp should be updated after collection")
}

// -----------------------------------------------------------------------------
// Test: collectStability full workflow with position
// Creates a position with collateral, auto-borrows, then collects stability
// -----------------------------------------------------------------------------
access(all)
fun test_collectStability_fullWorkflow_withPosition() {
    // Grant beta access and create position with auto-borrow
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 500.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position was created with some debt
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health > 0.0, message: "Position should have health > 0")

    // Set stability fee rate
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Get initial stability fund balance
    let balanceBefore = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)

    // Move time by 1 year to accrue meaningful interest
    Test.moveTime(by: 31536000.0)

    // Collect stability
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Note: With zero interest rate (from zero rate curve), no interest accrues
    // so no stability can be collected. This test verifies the flow works.
    let balanceAfter = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    // Balance should not decrease
    if balanceBefore != nil && balanceAfter != nil {
        Test.assert(balanceAfter! >= balanceBefore!, message: "Stability balance should not decrease")
    }
}

// -----------------------------------------------------------------------------
// Test: collectStability for unsupported token type fails
// Only supported tokens can have stability collected
// -----------------------------------------------------------------------------
access(all)
fun test_collectStability_unsupportedToken_fails() {
    // Try to collect stability for a non-existent token type identifier
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: "A.0000000000000000.NonExistent.Vault"
    )
    Test.expect(collectResult, Test.beFailed())
}

import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "FCMStabilityFee"
import "../test_helpers.cdc"

access(all) let moetReceiverPath = /public/moetReceiver

// -----------------------------------------------------------------------------
// Withdraw Stability Funds Tests
//
// Tests for stability fund withdrawal functionality:
// - Withdrawal fails without proper authorization
// - Withdrawal fails with zero amount
// - Withdrawal fails when fund doesn't exist
// - Withdrawal succeeds with proper authorization
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let treasury = Test.createAccount()
access(all) let attacker = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Setup MOET vault for treasury
    setupMoetVault(treasury, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: withdrawStabilityFund fails when no fund exists
// Verifies withdrawing from non-existent fund fails
// -----------------------------------------------------------------------------
access(all)
fun test_withdrawStabilityFund_noFund_fails() {
    // Try to withdraw when no stability fund exists for the token
    let withdrawResult = withdrawStabilityFund(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        amount: 1.0,
        recipient: treasury.address,
        recipientPath: moetReceiverPath
    )
    Test.expect(withdrawResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: withdrawStabilityFund fails with zero amount
// Verifies zero withdrawal amount is rejected
// -----------------------------------------------------------------------------
access(all)
fun test_withdrawStabilityFund_zeroAmount_fails() {
    // Try to withdraw zero amount
    let withdrawResult = withdrawStabilityFund(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        amount: 0.0,
        recipient: treasury.address,
        recipientPath: moetReceiverPath
    )
    Test.expect(withdrawResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: withdrawStabilityFund fails without governance authorization
// Verifies only governance can withdraw
// -----------------------------------------------------------------------------
access(all)
fun test_withdrawStabilityFund_nonGovernance_fails() {
    // Setup MOET vault for attacker
    setupMoetVault(attacker, beFailed: false)

    // Non-governance account tries to withdraw - should fail
    let withdrawResult = withdrawStabilityFund(
        signer: attacker,
        tokenTypeIdentifier: defaultTokenIdentifier,
        amount: 1.0,
        recipient: attacker.address,
        recipientPath: moetReceiverPath
    )
    Test.expect(withdrawResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Stability fund balance tracking
// Verifies stability fund balance is properly tracked
// -----------------------------------------------------------------------------
access(all)
fun test_stabilityFundBalance_tracking() {
    // Initial balance should be nil or 0
    let balanceBefore = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceBefore == nil || balanceBefore == 0.0, message: "Initial balance should be nil or 0.0")

    // Set stability fee rate (required for collection)
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Move time and collect (even though no interest, verifies tracking works)
    Test.moveTime(by: 86400.0)
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Balance should still be 0 (no interest income with zero rate curve)
    let balanceAfter = getStabilityFundBalance(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(balanceAfter == nil || balanceAfter == 0.0, message: "Balance should be nil or 0.0 with zero interest")
}

// -----------------------------------------------------------------------------
// Test: Last stability collection time tracking
// Verifies timestamp is properly tracked
// -----------------------------------------------------------------------------
access(all)
fun test_lastStabilityCollectionTime_tracking() {
    // Set stability fee rate
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Get initial timestamp
    let t1 = getLastStabilityCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(t1 != nil, message: "Timestamp should exist after setting rate")

    // Move time
    Test.moveTime(by: 3600.0)

    // Collect
    let collectResult = collectStability(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Timestamp should be updated
    let t2 = getLastStabilityCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(t2 != nil, message: "Timestamp should exist after collection")
    Test.assert(t2! > t1!, message: "Timestamp should increase after collection")
}

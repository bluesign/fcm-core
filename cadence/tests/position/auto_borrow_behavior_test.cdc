import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "FCMTypes"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Auto Borrow Behavior Test
// -----------------------------------------------------------------------------
// Tests the auto-borrowing behavior when pushToDrawDownSink is set to true vs false.
// Verifies that:
// 1. When pushToDrawDownSink=true, system auto-borrows to reach target health
// 2. When pushToDrawDownSink=false, no auto-borrowing occurs
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()

    // Set mock oracle price for Flow token
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)

    // Create pool
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Add Flow token as collateral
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
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Auto-borrow with pushToDrawDownSink=true
// Verifies that when creating a position with auto-borrow enabled, the system
// automatically borrows MOET up to target health
// -----------------------------------------------------------------------------
access(all)
fun testAutoBorrowBehaviorWithTargetHealth() {
    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Verify initial MOET balance is 0
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceBefore == nil || moetBalanceBefore == 0.0,
        message: "Expected initial MOET balance to be 0")

    // Create position with pushToDrawDownSink=true (auto-borrow enabled)
    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position health is at target (1.3)
    let positionId: UInt64 = 0
    let health = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, health),
        message: "Expected health at target (~1.3), got: ".concat(health.toString()))

    // Verify user received borrowed MOET
    // Expected: 1000 Flow * 0.8 collateral factor / 1.3 target health = ~615.38 MOET
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfter > 600.0, message: "Expected MOET balance > 600")
    Test.assert(moetBalanceAfter < 620.0, message: "Expected MOET balance < 620")

    // Verify position has debt (MOET in debit state)
    let details = getPositionDetails(pid: positionId, beFailed: false)
    let debitBalance = getDebitBalanceForType(details: details, vaultType: Type<@MOET.Vault>())
    Test.assert(debitBalance > 600.0, message: "Expected debit balance > 600")
}

// -----------------------------------------------------------------------------
// Test: No auto-borrow with pushToDrawDownSink=false
// Verifies that when creating a position with auto-borrow disabled, no
// automatic borrowing occurs
// -----------------------------------------------------------------------------
access(all)
fun testNoAutoBorrowWhenPushToDrawDownSinkFalse() {
    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Verify initial MOET balance is 0
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceBefore == nil || moetBalanceBefore == 0.0,
        message: "Expected initial MOET balance to be 0")

    // Create position with pushToDrawDownSink=false (auto-borrow disabled)
    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: false
    )

    // Verify MOET balance unchanged (no auto-borrow occurred)
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceAfter == nil || moetBalanceAfter == 0.0,
        message: "Expected MOET balance to remain 0 when auto-borrow disabled")

    // Verify position health is at ceiling (no debt)
    let positionId: UInt64 = 0
    let health = getPositionHealth(pid: positionId, beFailed: false)
    Test.assertEqual(ceilingHealth, health)

    // Verify position has no debt
    let details = getPositionDetails(pid: positionId, beFailed: false)
    let debitBalance = getDebitBalanceForType(details: details, vaultType: Type<@MOET.Vault>())
    Test.assertEqual(0.0, debitBalance)

    // Verify collateral is deposited
    let creditBalance = getCreditBalanceForType(details: details, vaultType: Type<@FlowToken.Vault>())
    Test.assertEqual(1000.0, creditBalance)
}

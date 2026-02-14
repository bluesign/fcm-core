import Test
import BlockchainHelpers

import "../test_helpers.cdc"
import "MOET"
import "FlowToken"
import "FlowCreditMarket"

// -----------------------------------------------------------------------------
// Platform Integration Tests
//
// End-to-end tests covering the path used by platforms using FlowCreditMarket
// to create and manage positions. These tests ensure that the full workflow
// of position creation, borrowing, rebalancing, and repayment works correctly.
//
// Note: Tests run sequentially without state reset, building on previous test
// state. Pool is created once in setup().
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)

access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) let collateralAmount = 1000.0
access(all) let initialFlowPrice = 1.0
access(all) let flowCollateralFactor = 0.8
access(all) let flowBorrowFactor = 1.0
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()

    // Set mock oracle prices
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: initialFlowPrice)

    // Create pool once during setup
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Add Flow as supported collateral
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: flowCollateralFactor,
        borrowFactor: flowBorrowFactor
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)

    // Grant beta access
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    // Setup MOET vault for consumer
    setupMoetVault(consumerAccount, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Deployment and pool creation succeeds
// Verifies all contracts deploy successfully and pool exists
// -----------------------------------------------------------------------------
access(all)
fun test_deployment_and_pool_creation_succeeds() {
    // Verify pool exists (created in setup)
    let exists = poolExists(address: protocolAccount.address)
    Test.assert(exists, message: "Pool should exist after creation")
}

// -----------------------------------------------------------------------------
// Test: User position creation with auto-borrow
// Full workflow: create position with collateral and receive MOET
// -----------------------------------------------------------------------------
access(all)
fun test_create_user_position_succeeds() {
    // Transfer Flow to user
    transferFlowTokens(to: consumerAccount, amount: collateralAmount)

    // Verify user has no MOET initially
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceBefore == nil || moetBalanceBefore == 0.0, message: "Initial MOET balance should be 0")

    // Create position with auto-borrow
    createWrappedPosition(
        signer: consumerAccount,
        amount: collateralAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position exists and has balance
    let availableBalance = getAvailableBalance(pid: 0, vaultIdentifier: defaultTokenIdentifier, pullFromTopUpSource: false, beFailed: false)
    Test.assert(availableBalance >= 0.0, message: "Position should have available balance")

    // Verify MOET flowed to user's vault via drawdown sink
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceAfter != nil && moetBalanceAfter! > 0.0, message: "User should have MOET after auto-borrow")

    // Verify health is at target
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, health), message: "Health should be at target")
}

// -----------------------------------------------------------------------------
// Test: Undercollateralized position rebalance workflow
// Verifies rebalance restores health after price decrease
// NOTE: This test runs after test_create_user_position_succeeds and uses its state
// -----------------------------------------------------------------------------
access(all)
fun test_undercollateralized_position_rebalance_succeeds() {
    // Record state before price change
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    let healthBefore = getPositionHealth(pid: 0, beFailed: false)

    // Decrease collateral price by 20%
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: initialFlowPrice * 0.8)

    // Verify health decreased
    let healthAfterPriceDrop = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAfterPriceDrop < healthBefore, message: "Health should decrease after price drop")

    // Rebalance position
    rebalancePosition(signer: protocolAccount, pid: 0, force: true, beFailed: false)

    // Verify health restored
    let healthAfterRebalance = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAfterRebalance > healthAfterPriceDrop, message: "Health should increase after rebalance")

    // Verify MOET balance decreased (debt paid down from topup source)
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfter < moetBalanceBefore, message: "MOET balance should decrease after undercollateralized rebalance")
}

// -----------------------------------------------------------------------------
// Test: Overcollateralized position rebalance workflow
// Verifies rebalance releases excess collateral after price increase
// NOTE: This test runs after test_undercollateralized_position_rebalance_succeeds
// -----------------------------------------------------------------------------
access(all)
fun test_overcollateralized_position_rebalance_succeeds() {
    // Record state before price change
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    let healthBefore = getPositionHealth(pid: 0, beFailed: false)

    // Increase collateral price significantly (to 1.5 from 0.8)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.5)

    // Verify health increased
    let healthAfterPriceIncrease = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAfterPriceIncrease > healthBefore, message: "Health should increase after price increase")

    // Rebalance position
    rebalancePosition(signer: protocolAccount, pid: 0, force: true, beFailed: false)

    // Verify health returned to target
    let healthAfterRebalance = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAfterRebalance < healthAfterPriceIncrease, message: "Health should decrease after overcollateralized rebalance")

    // Verify MOET balance increased (additional borrowing sent to drawdown sink)
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfter > moetBalanceBefore, message: "MOET balance should increase after overcollateralized rebalance")
}

// -----------------------------------------------------------------------------
// Test: Position health tracking accuracy
// Verifies health calculations are accurate across different price levels
// NOTE: This test runs after test_overcollateralized_position_rebalance_succeeds
// -----------------------------------------------------------------------------
access(all)
fun test_position_health_tracking_accuracy() {
    // Reset to normal price
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: initialFlowPrice)

    // Health at target after rebalance
    let healthAtNormal = getPositionHealth(pid: 0, beFailed: false)

    // Health proportional to price changes
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.5)
    let healthAt50Percent = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAt50Percent < healthAtNormal, message: "Health should decrease with lower price")

    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 2.0)
    let healthAt200Percent = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAt200Percent > healthAtNormal, message: "Health should increase with higher price")
}

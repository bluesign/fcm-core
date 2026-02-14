import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "MockFlowCreditMarketConsumer"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Position Lifecycle Happy Path Test
// -----------------------------------------------------------------------------
// This test verifies the full position lifecycle:
// 1. Open a wrapped position with auto-borrow (pushToDrawDownSink=true)
// 2. Verify MOET was borrowed based on collateral factor and target health
// 3. Verify position health is at target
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

    // Create and store pool
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Add Flow token as supported collateral with:
    // - collateralFactor: 0.8 (80% of collateral value can be borrowed against)
    // - borrowFactor: 1.0 (full value counts toward debt)
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )

    // Set deposit capacity for Flow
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
// Test: Position lifecycle with auto-borrow
// Opens a position with collateral and verifies MOET is auto-borrowed
// -----------------------------------------------------------------------------
access(all)
fun testPositionLifecycleHappyPath() {
    // Transfer Flow tokens to consumer account (1000 Flow)
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Verify initial MOET balance is 0
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceBefore == nil || moetBalanceBefore == 0.0,
        message: "Expected initial MOET balance to be nil or 0.0")

    // Open wrapped position with auto-borrow (pushToDrawDownSink=true)
    // This will:
    // 1. Create a position with 1000 Flow as collateral
    // 2. Auto-borrow MOET up to target health (1.3)
    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify user received borrowed MOET
    // Expected borrow amount: 1000 Flow * 0.8 collateral factor / 1.3 target health = ~615.38 MOET
    let moetBalanceAfter = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceAfter != nil, message: "Expected MOET balance to be non-nil after borrow")
    Test.assert(moetBalanceAfter! > 600.0, message: "Expected MOET balance > 600 after auto-borrow")
    Test.assert(moetBalanceAfter! < 620.0, message: "Expected MOET balance < 620 after auto-borrow")

    // Get the position ID (should be 0 for first position)
    let positionId: UInt64 = 0

    // Verify position health is at target (1.3)
    let health = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, health),
        message: "Expected health to be at target (~1.3), got: ".concat(health.toString()))
}

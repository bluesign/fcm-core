import Test
import BlockchainHelpers

import "MOET"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Rebalance Undercollateralised Test
// -----------------------------------------------------------------------------
// Tests rebalancing behavior when a position becomes undercollateralized due to
// price decrease. The system should pay down debt to restore the target health ratio.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()

    // Set initial price for Flow token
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
// Test: Rebalance when position becomes undercollateralized due to price decrease
// -----------------------------------------------------------------------------
access(all)
fun testRebalanceUndercollateralised() {
    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Open wrapped position with auto-borrow
    // At price 1.0, 1000 Flow * 0.8 collateral factor / 1.3 target health = ~615.38 MOET borrowed
    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Record health after position creation (should be at target ~1.3)
    let positionId: UInt64 = 0
    let healthAfterCreate = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, healthAfterCreate),
        message: "Expected health at target after creation")

    // Record MOET balance after borrow
    let moetBalanceAfterBorrow = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfterBorrow > 600.0, message: "Expected borrowed MOET > 600")

    // Decrease Flow price by 20% to 0.8 (enough to push health below minHealth 1.1)
    // At 0.8 price: effective collateral = 1000 * 0.8 * 0.8 = 640
    // Health = 640 / 615.38 = ~1.04 (below minHealth 1.1)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.8)

    // Verify health decreased below minHealth (1.1)
    let healthAfterPriceDrop = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(healthAfterPriceDrop < intMinHealth,
        message: "Expected health < minHealth after price drop, got: ".concat(healthAfterPriceDrop.toString()))

    // Execute rebalance - this should pay down debt to restore target health
    rebalancePosition(signer: protocolAccount, pid: positionId, force: true, beFailed: false)

    // Verify health after rebalance is back at target
    let healthAfterRebalance = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, healthAfterRebalance),
        message: "Expected health at target after rebalance, got: ".concat(healthAfterRebalance.toString()))

    // Verify user's MOET balance decreased (debt was paid down)
    let moetBalanceAfterRebalance = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfterRebalance < moetBalanceAfterBorrow,
        message: "Expected MOET balance to decrease after undercollateralized rebalance")

    // Calculate expected paydown:
    // Effective collateral after drop: 1000 * 0.8 * 0.8 = 640
    // Target debt at health 1.3: 640 / 1.3 = ~492.3
    // Original debt: ~615.38
    // Paydown: ~615.38 - 492.3 = ~123 MOET
    let paidDown = moetBalanceAfterBorrow - moetBalanceAfterRebalance
    Test.assert(paidDown > 100.0, message: "Expected paydown > 100 MOET, got: ".concat(paidDown.toString()))
    Test.assert(paidDown < 150.0, message: "Expected paydown < 150 MOET, got: ".concat(paidDown.toString()))
}

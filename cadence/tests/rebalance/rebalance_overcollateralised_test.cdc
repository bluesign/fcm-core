import Test
import BlockchainHelpers
import "FlowCreditMarket"

import "MOET"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Rebalance Overcollateralised Test
// -----------------------------------------------------------------------------
// Tests rebalancing behavior when a position becomes overcollateralized due to
// price increase. The system should draw down excess collateral value to restore
// the target health ratio.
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
// Test: Rebalance when position becomes overcollateralized due to price increase
// -----------------------------------------------------------------------------
access(all)
fun testRebalanceOvercollateralised() {
    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Record initial MOET balance (should be 0)
    let moetBalanceBefore = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalanceBefore == nil || moetBalanceBefore == 0.0,
        message: "Expected initial MOET balance to be 0")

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

    // Increase Flow price by 30% to 1.3 (enough to push health above maxHealth 1.5)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.3)

    // Verify health increased above maxHealth (1.5)
    let healthAfterPriceIncrease = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(healthAfterPriceIncrease > intMaxHealth,
        message: "Expected health > maxHealth after price increase, got: ".concat(healthAfterPriceIncrease.toString()))

    // Execute rebalance - this should draw down excess to restore target health
    rebalancePosition(signer: protocolAccount, pid: positionId, force: true, beFailed: false)

    // Verify health after rebalance is back at target
    let healthAfterRebalance = getPositionHealth(pid: positionId, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, healthAfterRebalance),
        message: "Expected health at target after rebalance, got: ".concat(healthAfterRebalance.toString()))

    // Verify user received additional MOET (draw down)
    let moetBalanceAfterRebalance = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)!
    Test.assert(moetBalanceAfterRebalance > moetBalanceAfterBorrow,
        message: "Expected MOET balance to increase after overcollateralized rebalance")
}

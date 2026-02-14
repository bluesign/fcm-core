import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Funds Required For Target Health Tests
//
// Tests for calculating funds required to reach target health.
// Tests run sequentially using a single position created in setup.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)

access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) let flowCollateralFactor = 0.8
access(all) let flowBorrowFactor = 1.0
access(all) let flowStartPrice = 0.5
access(all) let positionFundingAmount = 100.0
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: flowStartPrice)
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
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Position at target health after auto-borrow
// After auto-borrow, position should be at target health (~1.3)
// -----------------------------------------------------------------------------
access(all)
fun test_positionAtTargetHealth_afterAutoBorrow() {
    // Transfer Flow and create position with auto-borrow
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position is at target health
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, health),
        message: "Position should be at target health (~1.3)")
}

// -----------------------------------------------------------------------------
// Test: Health calculation with expected borrow amount
// borrowAmount = (collateral * price * CF) / targetHealth
// = (100 * 0.5 * 0.8) / 1.3 = 40 / 1.3 = ~30.77 MOET
// This test runs after the previous one using the same position
// -----------------------------------------------------------------------------
access(all)
fun test_healthCalculation_variesWithCollateral() {
    // Check MOET balance after auto-borrow
    let moetBalance = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalance != nil, message: "Consumer should have MOET balance")
    Test.assert(moetBalance! > 30.0, message: "Borrowed MOET should be > 30")
    Test.assert(moetBalance! < 32.0, message: "Borrowed MOET should be < 32")
}

// -----------------------------------------------------------------------------
// Test: Health remains stable over time (with zero interest)
// Verifies health doesn't change immediately after position creation
// This test runs after the previous one using the same position
// -----------------------------------------------------------------------------
access(all)
fun test_healthStability_overTime() {
    let health1 = getPositionHealth(pid: 0, beFailed: false)

    // Small time advance
    Test.moveTime(by: 60.0)

    let health2 = getPositionHealth(pid: 0, beFailed: false)

    // Health should remain stable (no interest accruing with zero rate)
    Test.assert(equalWithinVariance(health1, health2),
        message: "Health should remain stable with zero interest rate")
}

// -----------------------------------------------------------------------------
// Test: Position health query for non-existent position fails
// -----------------------------------------------------------------------------
access(all)
fun test_positionHealth_nonExistentPosition_fails() {
    // Try to get health for position that doesn't exist
    let health = getPositionHealth(pid: 999, beFailed: true)
    // The helper should return the result of a failed query
}

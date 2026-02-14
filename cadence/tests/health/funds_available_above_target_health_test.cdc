import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Funds Available Above Target Health Tests
//
// Tests for calculating funds available above target health.
// Tests run sequentially using a single position created in setup.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)

access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) let flowCollateralFactor = 0.8
access(all) let flowBorrowFactor = 1.0
access(all) let flowStartPrice = 1.0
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
// When pushToDrawDownSink is true, position reaches target health
// -----------------------------------------------------------------------------
access(all)
fun test_positionAtTargetHealth_afterAutoBorrow() {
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

    // Verify MOET was borrowed
    let moetBalance = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalance != nil, message: "Consumer should have MOET balance")
    // Expected: (100 * 1.0 * 0.8) / 1.3 = ~61.54 MOET
    Test.assert(moetBalance! > 60.0, message: "Borrowed MOET should be > 60")
    Test.assert(moetBalance! < 63.0, message: "Borrowed MOET should be < 63")
}

// -----------------------------------------------------------------------------
// Test: Verify borrow amount calculation
// borrowAmount = (collateral * price * CF) / targetHealth
// This test runs after the previous one using the same position state
// -----------------------------------------------------------------------------
access(all)
fun test_borrowAmount_calculation() {
    // Check MOET balance matches expected
    let moetBalance = getBalance(address: consumerAccount.address, vaultIdentifier: defaultTokenIdentifier)
    Test.assert(moetBalance != nil, message: "Should have MOET balance after auto-borrow")

    // Expected borrow: (100 FLOW * 1.0 price * 0.8 CF) / 1.3 targetHealth = 61.54 MOET
    let expectedBorrow = (positionFundingAmount * flowStartPrice * flowCollateralFactor) / targetHealth
    let tolerance = 1.0 // Allow 1 MOET tolerance

    Test.assert(moetBalance! > expectedBorrow - tolerance,
        message: "Borrowed amount should be close to expected")
    Test.assert(moetBalance! < expectedBorrow + tolerance,
        message: "Borrowed amount should be close to expected")
}

// -----------------------------------------------------------------------------
// Test: Health calculation formula
// health = effectiveCollateralValue / debtValue
// At target: effectiveCollateral = debt * targetHealth
// This test runs after the previous ones using the same position
// -----------------------------------------------------------------------------
access(all)
fun test_healthCalculation_formula() {
    let health = getPositionHealth(pid: 0, beFailed: false)

    // Health should equal targetHealth (1.3) after auto-borrow
    let tolerance = intTargetHealth * 0.01 // 1% tolerance
    Test.assert(health >= intTargetHealth - tolerance,
        message: "Health should be at or near target health")
    Test.assert(health <= intTargetHealth + tolerance,
        message: "Health should be at or near target health")
}

// -----------------------------------------------------------------------------
// Test: Position health stability over time (with zero interest)
// With zero interest rate, health should remain constant
// This test runs after the previous ones using the same position
// -----------------------------------------------------------------------------
access(all)
fun test_healthStability_overTime() {
    let healthT0 = getPositionHealth(pid: 0, beFailed: false)

    // Advance time by 1 day
    Test.moveTime(by: 86400.0)

    let healthT1 = getPositionHealth(pid: 0, beFailed: false)

    // Advance time by 1 week
    Test.moveTime(by: 604800.0)

    let healthT2 = getPositionHealth(pid: 0, beFailed: false)

    // With zero interest rate, health should remain constant
    Test.assert(equalWithinVariance(healthT0, healthT1),
        message: "Health should remain constant after 1 day")
    Test.assert(equalWithinVariance(healthT0, healthT2),
        message: "Health should remain constant after 1 week")
}

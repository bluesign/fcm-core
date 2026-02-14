import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FCMTypes"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Zero Debt Withdrawal Test
// -----------------------------------------------------------------------------
// Tests that when a position has zero debt, the full collateral is available
// for withdrawal.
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
// Test: Zero debt allows full collateral withdrawal
// Verifies that when a position has no debt, the full collateral is available
// for withdrawal
// -----------------------------------------------------------------------------
access(all)
fun testZeroDebtFullWithdrawalAvailable() {
    // Transfer Flow tokens to consumer account
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    // Create position WITHOUT auto-borrow (no debt)
    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: false
    )

    let positionId: UInt64 = 0

    // Verify position health is at ceiling (no debt means infinite health)
    let health = getPositionHealth(pid: positionId, beFailed: false)
    Test.assertEqual(ceilingHealth, health)

    // Verify available balance equals original collateral (1000)
    // With zero debt, full collateral should be available for withdrawal
    let available = getAvailableBalance(
        pid: positionId,
        vaultIdentifier: flowTokenIdentifier,
        pullFromTopUpSource: true,
        beFailed: false
    )
    Test.assertEqual(1000.0, available)

    // Verify position details show the collateral
    let details = getPositionDetails(pid: positionId, beFailed: false)
    let creditBalance = getCreditBalanceForType(details: details, vaultType: Type<@FlowToken.Vault>())
    Test.assertEqual(1000.0, creditBalance)

    // Verify no debt exists
    let debitBalance = getDebitBalanceForType(details: details, vaultType: Type<@MOET.Vault>())
    Test.assertEqual(0.0, debitBalance)
}

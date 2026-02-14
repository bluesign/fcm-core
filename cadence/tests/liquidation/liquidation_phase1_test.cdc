import Test
import BlockchainHelpers
import "../test_helpers.cdc"
import "FlowCreditMarket"
import "FCMTypes"
import "MOET"
import "FlowToken"
import "FlowCreditMarketMath"

// -----------------------------------------------------------------------------
// Liquidation Phase 1 Tests - Keeper-based Liquidation (Repay for Seize)
//
// Tests for the keeper liquidation mechanism where third-party liquidators
// repay debt and seize collateral with a liquidation bonus.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let liquidator = Test.createAccount()
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) let moetVaultStoragePath = /storage/moetVault
access(all) let flowReceiverPath = /public/flowTokenReceiver
access(all) let moetReceiverPath = /public/moetReceiver

access(all) let flowCollateralFactor = 0.8
access(all) let flowBorrowFactor = 1.0
access(all) let initialFlowPrice = 1.0
access(all) let positionFundingAmount = 1000.0
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()

    // Set mock oracle prices
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: initialFlowPrice)

    // Create pool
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

    // Setup liquidator accounts
    setupMoetVault(liquidator, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Quote liquidation for healthy position returns zero
// Healthy positions should not be liquidatable
// -----------------------------------------------------------------------------
access(all)
fun test_liquidation_healthy_position_returns_zero_quote() {
    // Create position with collateral
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position is healthy (at target health ~1.3)
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health >= 1.0, message: "Position should be healthy")

    // Quote liquidation - should return zero for healthy position
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    Test.assertEqual(0.0, quote.requiredRepay)
    Test.assertEqual(0.0, quote.seizeAmount)
}

// -----------------------------------------------------------------------------
// Test: Quote liquidation for undercollateralized position
// Position with HF < 1.0 should return positive quote
// -----------------------------------------------------------------------------
access(all)
fun test_liquidation_undercollateralized_returns_positive_quote() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Drop price to make position undercollateralized
    // At 0.7 price: effective collateral = 1000 * 0.7 * 0.8 = 560
    // Debt ~ 615, so HF ~ 560/615 ~ 0.91 (< 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Verify position is undercollateralized
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health < 1.0, message: "Position should be undercollateralized, got: ".concat(health.toString()))

    // Quote liquidation - should return positive values
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    Test.assert(quote.requiredRepay > 0.0, message: "Required repay should be positive")
    Test.assert(quote.seizeAmount > 0.0, message: "Seize amount should be positive")
    Test.assert(quote.newHF > health, message: "New HF should be higher than current")
}

// -----------------------------------------------------------------------------
// Test: Liquidation brings health back to target
// After liquidation, health should be at or near the liquidation target (1.05)
// -----------------------------------------------------------------------------
access(all)
fun test_liquidation_restores_health_to_target() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Drop price to make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    let healthBefore = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthBefore < 1.0, message: "Position should be undercollateralized")

    // Get quote
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    // Mint MOET to liquidator for repayment
    mintMoet(signer: protocolAccount, to: liquidator.address, amount: quote.requiredRepay + 10.0, beFailed: false)

    // Execute liquidation
    let liquidateResult = liquidateRepayForSeize(
        signer: liquidator,
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        maxRepayAmount: quote.requiredRepay + 10.0,
        seizeTypeIdentifier: flowTokenIdentifier,
        minSeizeAmount: 0.0,
        repayVaultStoragePath: moetVaultStoragePath,
        seizeReceiverPublicPath: flowReceiverPath,
        beFailed: false
    )
    Test.expect(liquidateResult, Test.beSucceeded())

    // Verify health is at target (1.05 is default liquidation target)
    let healthAfter = getPositionHealth(pid: 0, beFailed: false)
    let liquidationTargetHealth: UFix128 = 1.05

    // Allow some tolerance for rounding
    Test.assert(healthAfter >= liquidationTargetHealth - 0.01,
        message: "Health should be at or near liquidation target, got: ".concat(healthAfter.toString()))
}

// -----------------------------------------------------------------------------
// Test: Liquidator receives seized collateral with bonus
// Verify liquidator gets appropriate collateral amount
// -----------------------------------------------------------------------------
access(all)
fun test_liquidator_receives_seized_collateral() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Drop price to make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Get quote
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    // Record liquidator Flow balance before
    let flowBalanceBefore = getBalance(address: liquidator.address, vaultIdentifier: flowTokenIdentifier)

    // Mint MOET to liquidator for repayment
    mintMoet(signer: protocolAccount, to: liquidator.address, amount: quote.requiredRepay + 10.0, beFailed: false)

    // Execute liquidation
    let liquidateResult = liquidateRepayForSeize(
        signer: liquidator,
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        maxRepayAmount: quote.requiredRepay + 10.0,
        seizeTypeIdentifier: flowTokenIdentifier,
        minSeizeAmount: 0.0,
        repayVaultStoragePath: moetVaultStoragePath,
        seizeReceiverPublicPath: flowReceiverPath,
        beFailed: false
    )
    Test.expect(liquidateResult, Test.beSucceeded())

    // Verify liquidator received seized collateral
    let flowBalanceAfter = getBalance(address: liquidator.address, vaultIdentifier: flowTokenIdentifier)
    let receivedFlow = (flowBalanceAfter ?? 0.0) - (flowBalanceBefore ?? 0.0)

    Test.assert(receivedFlow > 0.0, message: "Liquidator should receive Flow tokens")
    // Due to liquidation bonus, received amount should include the bonus
    Test.assert(receivedFlow >= quote.seizeAmount * 0.95, message: "Received Flow should be close to quote seize amount")
}

// -----------------------------------------------------------------------------
// Test: Position debt reduced after liquidation
// Verify position's debt balance is reduced after liquidation
// -----------------------------------------------------------------------------
access(all)
fun test_position_debt_reduced_after_liquidation() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Get position details before
    let detailsBefore = getPositionDetails(pid: 0, beFailed: false)
    let debtBefore = getDebitBalanceForType(details: detailsBefore, vaultType: Type<@MOET.Vault>())

    // Drop price to make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Get quote
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    // Mint MOET to liquidator for repayment
    mintMoet(signer: protocolAccount, to: liquidator.address, amount: quote.requiredRepay + 10.0, beFailed: false)

    // Execute liquidation
    let liquidateResult = liquidateRepayForSeize(
        signer: liquidator,
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        maxRepayAmount: quote.requiredRepay + 10.0,
        seizeTypeIdentifier: flowTokenIdentifier,
        minSeizeAmount: 0.0,
        repayVaultStoragePath: moetVaultStoragePath,
        seizeReceiverPublicPath: flowReceiverPath,
        beFailed: false
    )
    Test.expect(liquidateResult, Test.beSucceeded())

    // Get position details after
    let detailsAfter = getPositionDetails(pid: 0, beFailed: false)
    let debtAfter = getDebitBalanceForType(details: detailsAfter, vaultType: Type<@MOET.Vault>())

    // Debt should be reduced
    Test.assert(debtAfter < debtBefore, message: "Debt should be reduced after liquidation")
}

// -----------------------------------------------------------------------------
// Test: Position collateral reduced after liquidation
// Verify position's collateral balance is reduced after liquidation
// -----------------------------------------------------------------------------
access(all)
fun test_position_collateral_reduced_after_liquidation() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Get position details before
    let detailsBefore = getPositionDetails(pid: 0, beFailed: false)
    let collateralBefore = getCreditBalanceForType(details: detailsBefore, vaultType: Type<@FlowToken.Vault>())

    // Drop price to make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Get quote
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    // Mint MOET to liquidator for repayment
    mintMoet(signer: protocolAccount, to: liquidator.address, amount: quote.requiredRepay + 10.0, beFailed: false)

    // Execute liquidation
    let liquidateResult = liquidateRepayForSeize(
        signer: liquidator,
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        maxRepayAmount: quote.requiredRepay + 10.0,
        seizeTypeIdentifier: flowTokenIdentifier,
        minSeizeAmount: 0.0,
        repayVaultStoragePath: moetVaultStoragePath,
        seizeReceiverPublicPath: flowReceiverPath,
        beFailed: false
    )
    Test.expect(liquidateResult, Test.beSucceeded())

    // Get position details after
    let detailsAfter = getPositionDetails(pid: 0, beFailed: false)
    let collateralAfter = getCreditBalanceForType(details: detailsAfter, vaultType: Type<@FlowToken.Vault>())

    // Collateral should be reduced
    Test.assert(collateralAfter < collateralBefore, message: "Collateral should be reduced after liquidation")
}

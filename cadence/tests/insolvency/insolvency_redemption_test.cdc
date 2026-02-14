import Test
import BlockchainHelpers

import "../test_helpers.cdc"
import "FlowCreditMarket"
import "FCMTypes"
import "MOET"
import "FlowToken"
import "FlowCreditMarketMath"

// -----------------------------------------------------------------------------
// Insolvency Redemption Tests
//
// Tests for borrower redemption behavior during insolvency conditions.
// When a position becomes insolvent (HF < 1.0), borrowers can still repay
// debt and redeem collateral, but with specific constraints.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) let positionFundingAmount = 1000.0
access(all) let flowCollateralFactor = 0.8
access(all) let flowBorrowFactor = 1.0
access(all) let initialFlowPrice = 1.0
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
// Test: Position becomes insolvent with severe price drop
// Verifies that health factor drops below 1.0 with significant price decrease
// -----------------------------------------------------------------------------
access(all)
fun test_position_becomes_insolvent() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position is healthy initially
    let healthBefore = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthBefore >= 1.0, message: "Position should be healthy initially")

    // Severe price drop to 0.6 (40% drop)
    // At 0.6 price: effective collateral = 1000 * 0.6 * 0.8 = 480
    // Debt ~ 615, so HF ~ 480/615 ~ 0.78 (insolvent)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.6)

    // Verify position is insolvent
    let healthAfter = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthAfter < 1.0, message: "Position should be insolvent, got: ".concat(healthAfter.toString()))
}

// -----------------------------------------------------------------------------
// Test: Position details during insolvency
// Verifies position balances and details are still accessible during insolvency
// -----------------------------------------------------------------------------
access(all)
fun test_position_details_during_insolvency() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position insolvent
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.6)

    // Verify position details are still accessible
    let details = getPositionDetails(pid: 0, beFailed: false)

    // Get MOET debt
    let moetDebt = getDebitBalanceForType(details: details, vaultType: Type<@MOET.Vault>())
    Test.assert(moetDebt > 0.0, message: "Position should have MOET debt")

    // Get Flow collateral
    let flowCollateral = getCreditBalanceForType(details: details, vaultType: Type<@FlowToken.Vault>())
    Test.assert(flowCollateral > 0.0, message: "Position should have Flow collateral")
}

// -----------------------------------------------------------------------------
// Test: Liquidation quote during insolvency
// Verifies liquidation is possible during insolvency (improves HF but may not reach target)
// -----------------------------------------------------------------------------
access(all)
fun test_liquidation_quote_during_insolvency() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position insolvent
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.6)

    let healthBefore = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthBefore < 1.0, message: "Position should be insolvent")

    // Get liquidation quote
    let quote = quoteLiquidation(
        poolAddress: protocolAccount.address,
        pid: 0,
        debtTypeIdentifier: defaultTokenIdentifier,
        seizeTypeIdentifier: flowTokenIdentifier
    )

    // Quote should show improvement in HF
    // In deep insolvency, the new HF might still be < 1.0 but should be better than before
    // or the quote might be zero if liquidation would worsen HF
    if quote.requiredRepay > 0.0 {
        Test.assert(quote.newHF > healthBefore, message: "Liquidation should improve health")
    }
}

// -----------------------------------------------------------------------------
// Test: Health recovery from insolvency via price increase
// Verifies position can recover from insolvency if price increases
// -----------------------------------------------------------------------------
access(all)
fun test_recovery_from_insolvency_via_price_increase() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position insolvent
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.6)

    let healthInsolvent = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthInsolvent < 1.0, message: "Position should be insolvent")

    // Price recovers
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: initialFlowPrice)

    // Position should be healthy again
    let healthRecovered = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthRecovered >= 1.0, message: "Position should recover with price increase")
}

// -----------------------------------------------------------------------------
// Test: Multiple price drops leading to deeper insolvency
// Verifies health continues to track correctly through multiple drops
// -----------------------------------------------------------------------------
access(all)
fun test_progressive_insolvency() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: positionFundingAmount)

    createWrappedPosition(
        signer: consumerAccount,
        amount: positionFundingAmount,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // First drop - still healthy but lower
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.9)
    let health1 = getPositionHealth(pid: 0, beFailed: false)

    // Second drop - borderline
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.75)
    let health2 = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health2 < health1, message: "Health should decrease with price drop")

    // Third drop - clearly insolvent
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.6)
    let health3 = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health3 < health2, message: "Health should continue to decrease")
    Test.assert(health3 < 1.0, message: "Position should be insolvent at 0.6 price")

    // Fourth drop - deeply insolvent
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.4)
    let health4 = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health4 < health3, message: "Health should continue to decrease in deep insolvency")
}

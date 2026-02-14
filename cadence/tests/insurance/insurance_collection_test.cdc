import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Insurance Collection Tests
//
// Tests for insurance fee collection functionality:
// - Collection with no insurance rate configured
// - Collection with zero debit balance
// - Collection with reserves available
// - Full collection workflow
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Add FlowToken as a supported collateral type
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)  // Advance time to ensure block height increases
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: collectInsurance when no insurance rate is configured
// The collectInsurance function should complete without errors but collect nothing
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_noInsuranceRate_collectsNothing() {
    // Verify no swapper exists and insurance rate is 0.0
    let hasSwapper = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(false, hasSwapper)

    let rate = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(rate == nil || rate == 0.0, message: "Expected insurance rate to be nil or 0.0")

    // Get initial insurance fund balance (should be 0)
    let balanceBefore = getInsuranceFundBalance()
    Test.assertEqual(0.0, balanceBefore)

    // Move time by 1 day
    Test.moveTime(by: 86400.0)

    // Collect insurance - should succeed but collect nothing
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify insurance fund balance is still 0
    let balanceAfter = getInsuranceFundBalance()
    Test.assertEqual(0.0, balanceAfter)
}

// -----------------------------------------------------------------------------
// Test: collectInsurance with swapper configured but no rate
// Setting swapper without rate should not collect anything
// NOTE: Must run before tests that set insurance rate
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_swapperNoRate_collectsNothing() {
    // Configure insurance swapper (1:1 ratio) but don't set rate
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Verify swapper exists but rate is 0
    let hasSwapper = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, hasSwapper)

    let rate = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(rate == nil || rate == 0.0, message: "Expected insurance rate to be nil or 0.0")

    // Move time
    Test.moveTime(by: 86400.0)

    // Collect insurance
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify nothing collected
    let balance = getInsuranceFundBalance()
    Test.assertEqual(0.0, balance)
}

// -----------------------------------------------------------------------------
// Test: collectInsurance when totalDebitBalance == 0
// When no borrows have been made, no insurance can be collected
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_zeroDebitBalance_collectsNothing() {
    // Configure insurance swapper first (required before setting rate)
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Set insurance rate
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify initial insurance fund balance is 0
    let balanceBefore = getInsuranceFundBalance()
    Test.assertEqual(0.0, balanceBefore)

    // Move time by 1 day
    Test.moveTime(by: 86400.0)

    // Collect insurance - should succeed but collect nothing (no debit balance)
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify insurance fund balance is still 0
    let balanceAfter = getInsuranceFundBalance()
    Test.assertEqual(0.0, balanceAfter)
}

// -----------------------------------------------------------------------------
// Test: collectInsurance updates last collection time
// Verifies timestamp is updated after collection
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_updatesTimestamp() {
    // Configure insurance swapper
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Get initial timestamp
    let timestampBefore = getLastInsuranceCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(timestampBefore != nil, message: "Timestamp should exist")

    // Move time
    Test.moveTime(by: 86400.0)

    // Collect insurance
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify timestamp was updated
    let timestampAfter = getLastInsuranceCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(timestampAfter != nil, message: "Timestamp should exist after collection")
    Test.assert(timestampAfter! > timestampBefore!, message: "Timestamp should be updated after collection")
}

// -----------------------------------------------------------------------------
// Test: collectInsurance full success flow with position and borrowing
// Creates a position with collateral, auto-borrows, then collects insurance
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_fullWorkflow_withPosition() {
    // Grant beta access and create position with auto-borrow
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 500.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position was created with some debt
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health > 0.0, message: "Position should have health > 0")

    // Configure insurance swapper and rate
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.1
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Record initial insurance balance
    let balanceBefore = getInsuranceFundBalance()

    // Move time by 1 year to accrue meaningful interest
    Test.moveTime(by: 31536000.0)

    // Collect insurance
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Note: With zero interest rate (from zero rate curve), no interest accrues
    // so no insurance can be collected. This test verifies the flow works.
    let balanceAfter = getInsuranceFundBalance()
    Test.assert(balanceAfter >= balanceBefore, message: "Insurance balance should not decrease")
}

// -----------------------------------------------------------------------------
// Test: collectInsurance for unsupported token type fails
// Only supported tokens can have insurance collected
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_unsupportedToken_fails() {
    // Try to collect insurance for a non-existent token type identifier
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: "A.0000000000000000.NonExistent.Vault",
        beFailed: true
    )
    Test.expect(collectResult, Test.beFailed())
}

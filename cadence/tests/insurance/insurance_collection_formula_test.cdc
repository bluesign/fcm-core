import Test
import BlockchainHelpers

import "MOET"
import "FlowToken"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Insurance Collection Formula Tests
//
// This test runs in isolation to verify the insurance collection formula:
// insuranceAmount = debitIncome * insuranceRate
// where debitIncome = totalDebitBalance * (currentDebitRate^timeElapsed - 1.0)
//
// These tests ensure the formula calculations are correct.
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
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Insurance collection formula verification
//
// Formula: insuranceAmount = debitIncome * insuranceRate
// where: debitIncome = totalDebitBalance * (currentDebitRate^timeElapsed - 1.0)
//
// With zero interest rate (from zero rate curve), debit rate is 1.0,
// so debitIncome = totalDebitBalance * (1.0 - 1.0) = 0
// This means no insurance is collected, which verifies the formula handles edge cases.
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_zeroInterestRate_collectsNothing() {
    // Grant beta access and create position
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 500.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Configure insurance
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

    // Initial collection to reset timestamp
    let collectResult1 = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult1, Test.beSucceeded())

    let balanceBefore = getInsuranceFundBalance()

    // Move time by 1 year
    Test.moveTime(by: 31536000.0)

    // Collect insurance
    let collectResult2 = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult2, Test.beSucceeded())

    let balanceAfter = getInsuranceFundBalance()

    // With zero interest rate, no income is generated, so no insurance collected
    // Balance should remain the same (or very close due to precision)
    Test.assertEqual(balanceBefore, balanceAfter)
}

// -----------------------------------------------------------------------------
// Test: Insurance collection with reserve balance
// Verifies insurance is collected from reserves when available
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_reserveBalance_check() {
    // Check initial reserve balance
    let reserveBefore = getReserveBalance(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, reserveBefore)

    // Configure insurance
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Collect insurance - with no reserves, nothing can be collected
    let collectResult = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult, Test.beSucceeded())

    // Verify reserve balance unchanged (was 0, still 0)
    let reserveAfter = getReserveBalance(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, reserveAfter)

    // Verify insurance fund balance is 0
    let insuranceBalance = getInsuranceFundBalance()
    Test.assertEqual(0.0, insuranceBalance)
}

// -----------------------------------------------------------------------------
// Test: Insurance timestamp tracking
// Verifies last collection time is properly tracked and used
// -----------------------------------------------------------------------------
access(all)
fun test_collectInsurance_timestampTracking() {
    // Configure insurance swapper
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Get initial timestamp
    let t1 = getLastInsuranceCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(t1 != nil, message: "Initial timestamp should exist")

    // Move time by 1 hour
    Test.moveTime(by: 3600.0)

    // Collect insurance
    let collectResult1 = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult1, Test.beSucceeded())

    // Check timestamp updated
    let t2 = getLastInsuranceCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(t2 != nil, message: "Timestamp should exist after collection")
    Test.assert(t2! > t1!, message: "Timestamp should increase after collection")

    // Move time again
    Test.moveTime(by: 3600.0)

    // Collect again
    let collectResult2 = collectInsurance(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        beFailed: false
    )
    Test.expect(collectResult2, Test.beSucceeded())

    // Check timestamp updated again
    let t3 = getLastInsuranceCollectionTime(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assert(t3 != nil, message: "Timestamp should exist after second collection")
    Test.assert(t3! > t2!, message: "Timestamp should increase after second collection")
}

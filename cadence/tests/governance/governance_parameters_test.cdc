import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Governance Parameters Test
// Tests for setInsuranceRate, setInsuranceSwapper, setDepositCapacityCap,
// and related governance parameter operations.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) let alice = Test.createAccount()

access(all) let flowVaultStoragePath = /storage/flowTokenVault
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Set insurance swapper and rate workflow
// Verifies the complete workflow of setting swapper then rate
// -----------------------------------------------------------------------------
access(all)
fun test_setInsuranceSwapperAndRate_workflow() {
    // 1. Set insurance swapper
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // 2. Verify swapper exists
    let hasSwapper = insuranceSwapperExists(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(true, hasSwapper)

    // 3. Set insurance rate
    let setRateResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.02
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // 4. Verify rate was set
    let rate = getInsuranceRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.02, rate!)
}

// -----------------------------------------------------------------------------
// Test: Set stability fee rate
// Verifies stability fee rate can be configured
// -----------------------------------------------------------------------------
access(all)
fun test_setStabilityFeeRate_workflow() {
    // Set stability fee rate
    let setRateResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setRateResult, Test.beSucceeded())

    // Verify rate was set
    let rate = getStabilityFeeRate(tokenTypeIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.05, rate!)
}

// -----------------------------------------------------------------------------
// Test: Set deposit capacity cap
// Verifies deposit capacity cap can be configured for tokens
// -----------------------------------------------------------------------------
access(all)
fun test_setDepositCapacityCap_workflow() {
    // Add Flow as supported token first
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )

    // Set deposit capacity cap (helper does internal assertion)
    setDepositCapacityCap(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        cap: 1_000_000.0
    )
}

// -----------------------------------------------------------------------------
// Test: Combined insurance and stability rates must be < 1.0
// Verifies that total protocol fee rate validation works
// -----------------------------------------------------------------------------
access(all)
fun test_combinedRates_mustBeLessThanOne() {
    // Set insurance swapper first
    let setSwapperResult = setInsuranceSwapper(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        priceRatio: 1.0
    )
    Test.expect(setSwapperResult, Test.beSucceeded())

    // Set stability fee rate to 0.6
    let setStabilityResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.6
    )
    Test.expect(setStabilityResult, Test.beSucceeded())

    // Try to set insurance rate to 0.5 (combined 1.1 >= 1.0) - should fail
    let setInsuranceResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.5
    )
    Test.expect(setInsuranceResult, Test.beFailed())

    // Set a valid insurance rate instead
    let setValidInsuranceResult = setInsuranceRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        insuranceRate: 0.3
    )
    Test.expect(setValidInsuranceResult, Test.beSucceeded())
}

// -----------------------------------------------------------------------------
// Test: Full governance parameter workflow with position
// Exercises governance params with actual position creation
// -----------------------------------------------------------------------------
access(all)
fun test_governanceParams_withPosition() {
    // Add Flow as supported token
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
    )
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: flowTokenIdentifier, cap: 1_000_000.0)

    // Set stability fee rate
    let setStabilityResult = setStabilityFeeRate(
        signer: protocolAccount,
        tokenTypeIdentifier: defaultTokenIdentifier,
        stabilityFeeRate: 0.05
    )
    Test.expect(setStabilityResult, Test.beSucceeded())

    // Grant beta access and create position
    let betaResult = grantBeta(protocolAccount, consumerAccount)
    Test.expect(betaResult, Test.beSucceeded())

    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 100.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Verify position was created with health at target
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(equalWithinVariance(intTargetHealth, health),
        message: "Expected health to be at target (~1.3)")
}

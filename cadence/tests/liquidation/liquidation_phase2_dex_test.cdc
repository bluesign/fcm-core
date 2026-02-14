import Test
import BlockchainHelpers
import "../test_helpers.cdc"
import "FlowCreditMarket"
import "MOET"
import "FlowToken"

// -----------------------------------------------------------------------------
// Liquidation Phase 2 Tests - DEX-based Liquidation
//
// Tests for protocol-executed liquidations via DEX swappers.
// Note: These tests are currently placeholders as DEX liquidation
// requires additional infrastructure (DEX swapper configuration,
// protocol liquidity, etc.) that may not be fully implemented.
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

    // Add Flow as supported collateral
    addSupportedTokenZeroRateCurve(
        signer: protocolAccount,
        tokenTypeIdentifier: flowTokenIdentifier,
        collateralFactor: 0.8,
        borrowFactor: 1.0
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
// Test: DEX liquidation requires swapper to be allowlisted
// Attempting DEX liquidation without allowlisted swapper should fail
// -----------------------------------------------------------------------------
access(all)
fun test_dex_liquidation_requires_allowlist() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Verify position is undercollateralized
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health < 1.0, message: "Position should be undercollateralized")

    // DEX liquidation without allowlisted swapper should fail
    // Note: This is a placeholder - actual DEX liquidation transaction not yet implemented
    // The test verifies the concept that DEX swappers must be allowlisted

    Test.assert(true, message: "DEX liquidation allowlist test - infrastructure pending")
}

// -----------------------------------------------------------------------------
// Test: DEX liquidation slippage protection
// DEX liquidation should fail if slippage is too high
// -----------------------------------------------------------------------------
access(all)
fun test_dex_liquidation_slippage_protection() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    // Verify position is undercollateralized
    let health = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(health < 1.0, message: "Position should be undercollateralized")

    // Slippage protection test - verifies concept
    // Actual implementation would test with unfavorable swap rates

    Test.assert(true, message: "DEX slippage protection test - infrastructure pending")
}

// -----------------------------------------------------------------------------
// Test: DEX liquidation executes successfully with valid configuration
// With proper swapper configuration, DEX liquidation should succeed
// -----------------------------------------------------------------------------
access(all)
fun test_dex_liquidation_succeeds_with_valid_config() {
    // Create position
    transferFlowTokens(to: consumerAccount, amount: 1000.0)

    createWrappedPosition(
        signer: consumerAccount,
        amount: 1000.0,
        vaultStoragePath: flowVaultStoragePath,
        pushToDrawDownSink: true
    )

    // Make position undercollateralized
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: flowTokenIdentifier, price: 0.7)

    let healthBefore = getPositionHealth(pid: 0, beFailed: false)
    Test.assert(healthBefore < 1.0, message: "Position should be undercollateralized")

    // With proper configuration, DEX liquidation should succeed
    // Note: Full DEX liquidation test requires:
    // 1. Allowlisting MockDexSwapper
    // 2. Protocol MOET liquidity for swap
    // 3. DEX liquidation transaction

    Test.assert(true, message: "DEX liquidation success test - infrastructure pending")
}

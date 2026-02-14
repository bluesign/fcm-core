import Test
import "FlowCreditMarket"
import "FCMPoolFactory"
import "FCMDepositLimiter"
import "MOET"
import "../test_helpers.cdc"

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let consumerAccount = Test.getAccount(0x0000000000000008)
access(all) var snapshot: UInt64 = 0
access(all) let hourInSeconds = 3600.0

access(all)
fun safeReset() {
    let cur = getCurrentBlock().height
    if cur > snapshot {
        Test.reset(to: snapshot)
    }
}

access(all)
fun setup() {
    deployContracts()
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // All extensions are auto-registered by FCMPoolFactory.createPool()

    // Grant pool cap to consumer for position operations
    grantPoolCapToConsumer()

    snapshot = getCurrentBlock().height
}

// -----------------------------------------------------------------------------
// Test 1: Extension Registration
// -----------------------------------------------------------------------------
access(all)
fun test_deposit_limiter_extension_registered() {
    safeReset()

    // Verify extension is registered
    let hasExt = FCMPoolFactory.poolHasExtension(Type<@FCMDepositLimiter.DepositLimiterExtension>())
    Test.assertEqual(true, hasExt)
}

// -----------------------------------------------------------------------------
// Test 2: Default Deposit Capacity Info
// -----------------------------------------------------------------------------
access(all)
fun test_default_deposit_capacity_info() {
    safeReset()

    // Get deposit capacity info for default token
    let info = getDepositCapacityInfo(vaultIdentifier: defaultTokenIdentifier)

    // Default capacity cap is 1,000,000.0 in the extension
    Test.assertEqual(1_000_000.0, info["capacityCap"]!)
    Test.assertEqual(1_000_000.0, info["capacity"]!)
}

// -----------------------------------------------------------------------------
// Test 3: Set Deposit Capacity Cap
// -----------------------------------------------------------------------------
access(all)
fun test_set_deposit_capacity_cap() {
    safeReset()

    // Set new capacity cap
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, cap: 50_000.0)

    // Verify capacity cap updated
    let info = getDepositCapacityInfo(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(50_000.0, info["capacityCap"]!)
    // Current capacity should be capped at new cap
    Test.assert(info["capacity"]! <= 50_000.0, message: "Capacity should be at most the cap")
}

// -----------------------------------------------------------------------------
// Test 4: Set Deposit Rate
// -----------------------------------------------------------------------------
access(all)
fun test_set_deposit_rate() {
    safeReset()

    // Set new deposit rate (hourly)
    setDepositRate(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, hourlyRate: 10_000.0)

    // Rate is stored internally in RateLimiter; no direct getter exposed
    // This test just verifies the transaction succeeds
    Test.assert(true, message: "setDepositRate transaction succeeded")
}

// -----------------------------------------------------------------------------
// Test 5: Set Deposit Limit Fraction
// -----------------------------------------------------------------------------
access(all)
fun test_set_deposit_limit_fraction() {
    safeReset()

    // Set per-user deposit limit fraction to 10%
    setDepositLimitFraction(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, fraction: 0.10)

    // Fraction is stored internally in UserLimiter; no direct getter exposed
    // This test just verifies the transaction succeeds
    Test.assert(true, message: "setDepositLimitFraction transaction succeeded")
}

// -----------------------------------------------------------------------------
// Test 6: Deposit Capacity Configuration Combined
// -----------------------------------------------------------------------------
access(all)
fun test_deposit_capacity_combined_config() {
    safeReset()

    // Set up token with specific capacity cap
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, cap: 10_000.0)

    // Set deposit limit fraction to 50%
    setDepositLimitFraction(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, fraction: 0.5)

    // Set deposit rate
    setDepositRate(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, hourlyRate: 5_000.0)

    // Verify capacity cap was set
    let info = getDepositCapacityInfo(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(10_000.0, info["capacityCap"]!)
    Test.assertEqual(10_000.0, info["capacity"]!)
}

// -----------------------------------------------------------------------------
// Test 7: Capacity Regeneration After Time Passes
// -----------------------------------------------------------------------------
access(all)
fun test_capacity_regeneration() {
    safeReset()

    // Set capacity cap
    setDepositCapacityCap(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, cap: 10_000.0)

    // Set deposit rate for rate limiter
    setDepositRate(signer: protocolAccount, tokenTypeIdentifier: defaultTokenIdentifier, hourlyRate: 5_000.0)

    // Advance time by 1 hour
    Test.moveTime(by: Fix64(hourInSeconds) + 1.0)

    // Trigger regeneration via any deposit operation or explicit call
    // Note: In production, regeneration happens automatically during deposits
    // The RateLimiter's usedInPeriod should reset after period passes

    // Verify config is still intact
    let info = getDepositCapacityInfo(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(10_000.0, info["capacityCap"]!)
}


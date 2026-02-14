import Test
import BlockchainHelpers

import "MOET"
import "FlowCreditMarket"
import "../test_helpers.cdc"

// -----------------------------------------------------------------------------
// Reserve Withdrawal Test
// Tests for governance-controlled reserve withdrawal functionality.
// -----------------------------------------------------------------------------

access(all) let protocolAccount = Test.getAccount(0x0000000000000007)
access(all) let treasury = Test.createAccount()
access(all) let attacker = Test.createAccount()
access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    setMockOraclePrice(signer: protocolAccount, forTokenIdentifier: defaultTokenIdentifier, price: 1.0)
    createAndStorePool(signer: protocolAccount, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Setup MOET vault for treasury
    setupMoetVault(treasury, beFailed: false)
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

// -----------------------------------------------------------------------------
// Test: Reserve withdrawal by non-governance account should fail
// Verifies that only governance accounts can withdraw reserves
// -----------------------------------------------------------------------------
access(all)
fun test_reserveWithdrawal_nonGovernance_fails() {
    // Setup MOET vault for attacker
    setupMoetVault(attacker, beFailed: false)

    // Non-governance account attempts withdrawal - should fail
    let withdrawResult = _executeTransaction(
        "../../transactions/flow-credit-market/pool-governance/withdraw_reserve.cdc",
        [protocolAccount.address, defaultTokenIdentifier, 10.0, attacker.address],
        attacker
    )
    Test.expect(withdrawResult, Test.beFailed())
}

// -----------------------------------------------------------------------------
// Test: Reserve withdrawal by governance account should succeed
// Verifies that governance can withdraw from reserves
// -----------------------------------------------------------------------------
access(all)
fun test_reserveWithdrawal_governance_succeeds() {
    // Governance admin performs withdrawal
    let withdrawResult = _executeTransaction(
        "../../transactions/flow-credit-market/pool-governance/withdraw_reserve.cdc",
        [protocolAccount.address, defaultTokenIdentifier, 10.0, treasury.address],
        protocolAccount
    )
    Test.expect(withdrawResult, Test.beSucceeded())
}

// -----------------------------------------------------------------------------
// Test: Reserve withdrawal to treasury with correct parameters
// Full workflow test for reserve withdrawal
// -----------------------------------------------------------------------------
access(all)
fun test_reserveWithdrawal_fullWorkflow() {
    // 1. Verify initial reserve balance
    let reserveBalanceBefore = getReserveBalance(vaultIdentifier: defaultTokenIdentifier)
    Test.assertEqual(0.0, reserveBalanceBefore)

    // 2. Non-governance cannot withdraw
    setupMoetVault(attacker, beFailed: false)
    let attackerResult = _executeTransaction(
        "../../transactions/flow-credit-market/pool-governance/withdraw_reserve.cdc",
        [protocolAccount.address, defaultTokenIdentifier, 1.0, attacker.address],
        attacker
    )
    Test.expect(attackerResult, Test.beFailed())

    // 3. Governance can withdraw (even if no reserves, this tests auth)
    let govResult = _executeTransaction(
        "../../transactions/flow-credit-market/pool-governance/withdraw_reserve.cdc",
        [protocolAccount.address, defaultTokenIdentifier, 0.0, treasury.address],
        protocolAccount
    )
    Test.expect(govResult, Test.beSucceeded())
}

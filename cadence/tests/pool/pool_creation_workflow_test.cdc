import Test
import BlockchainHelpers
import "FlowCreditMarket"
import "../test_helpers.cdc"

access(all) var snapshot: UInt64 = 0

access(all)
fun setup() {
    deployContracts()
    snapshot = getCurrentBlockHeight()
    Test.moveTime(by: 1.0)
}

access(all)
fun beforeEach() {
    Test.reset(to: snapshot)
}

access(all)
fun test_pool_creation_succeeds() {
    let admin = Test.getAccount(0x0000000000000007)

    // Pool should not exist before creation
    Test.assertEqual(false, poolExists(address: admin.address))

    // Create pool
    createAndStorePool(signer: admin, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Pool should exist after creation
    Test.assertEqual(true, poolExists(address: admin.address))
}

access(all)
fun test_pool_creation_fails_when_pool_already_exists() {
    let admin = Test.getAccount(0x0000000000000007)

    // Create pool first
    createAndStorePool(signer: admin, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: false)

    // Second creation should fail
    createAndStorePool(signer: admin, defaultTokenIdentifier: defaultTokenIdentifier, beFailed: true)
}

import "FlowCreditMarket"
import "FCMEntitlements"

/// Grants beta access to a consumer account for testing.
/// Note: This grants EPosition, EParticipant, and EImplementation entitlements
/// to enable full position functionality through FCMConnectors.
transaction() {

    prepare(
        admin: auth(Capabilities, Storage) &Account,
        tester: auth(Storage) &Account
    ) {
        let poolCap: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EParticipant, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool> =
            admin.capabilities.storage.issue<
                auth(FCMEntitlements.EPosition, FCMEntitlements.EParticipant, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool
            >(FlowCreditMarket.PoolStoragePath)
        // assert(poolCap.check(), message: "Failed to issue Pool capability")

        if tester.storage.type(at: FlowCreditMarket.PoolCapStoragePath) != nil {
            tester.storage.load<Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EParticipant, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>>(
                from: FlowCreditMarket.PoolCapStoragePath
            )
        }

        tester.storage.save(poolCap, to: FlowCreditMarket.PoolCapStoragePath)
    }
}

import "FlowCreditMarket"
import "FCMEntitlements"

transaction(grantee: Address) {

    prepare(admin: auth(IssueStorageCapabilityController, PublishInboxCapability) &Account) {
        let poolCap: Capability<auth(FCMEntitlements.EParticipant, FCMEntitlements.EPosition) &FlowCreditMarket.Pool> =
            admin.capabilities.storage.issue<
                auth(FCMEntitlements.EParticipant, FCMEntitlements.EPosition) &FlowCreditMarket.Pool
            >(FlowCreditMarket.PoolStoragePath)

        assert(poolCap.check(), message: "Failed to issue beta capability")

        admin.inbox.publish(poolCap, name: "FlowCreditMarketBetaCap", recipient: grantee)
    }
}

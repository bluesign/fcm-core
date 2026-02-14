import "FlowCreditMarket"
import "FCMEntitlements"
import "FCMGovernanceExt"

transaction {
    prepare(signer: auth(Storage) &Account) {
        let poolRef = signer.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!

        let ext <- FCMGovernanceExt.createExtension()
        poolRef.addExtension(<-ext)
    }
}

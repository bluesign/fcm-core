import "FlowCreditMarket"
import "FCMEntitlements"
import "FCMStabilityFee"

transaction {
    prepare(signer: auth(Storage) &Account) {
        let poolRef = signer.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!

        let ext <- FCMStabilityFee.createExtension()
        poolRef.addExtension(<-ext)
    }
}

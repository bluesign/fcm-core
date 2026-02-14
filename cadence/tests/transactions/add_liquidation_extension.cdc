import "FlowCreditMarket"
import "FCMEntitlements"
import "FCMLiquidationExt"

transaction {
    prepare(signer: auth(Storage) &Account) {
        let poolRef = signer.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!

        let ext <- FCMLiquidationExt.createExtension()
        poolRef.addExtension(<-ext)
    }
}

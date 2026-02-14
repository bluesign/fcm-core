import "FlowCreditMarket"
import "FCMEntitlements"
import "Burner"

transaction(extensionTypeIdentifier: String) {
    prepare(signer: auth(Storage) &Account) {
        let poolRef = signer.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!

        let extType = CompositeType(extensionTypeIdentifier)!
        let ext <- poolRef.removeExtension(extType)
        Burner.burn(<-ext)
    }
}

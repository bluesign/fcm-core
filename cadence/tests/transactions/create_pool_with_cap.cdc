import "FlowCreditMarket"
import "FCMEntitlements"
import "MOET"
import "MockOracle"

transaction {
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Create pool
        let pool <- FlowCreditMarket.createPool(
            defaultToken: Type<@MOET.Vault>(),
            priceOracle: MockOracle.PriceOracle()
        )

        // Save pool to storage
        signer.storage.save(<-pool, to: FlowCreditMarket.PoolStoragePath)

        // Issue capability and set it on the pool
        let cap = signer.capabilities.storage.issue<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            FlowCreditMarket.PoolStoragePath
        )

        let poolRef = signer.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!
        poolRef.setPoolCap(cap)
    }
}

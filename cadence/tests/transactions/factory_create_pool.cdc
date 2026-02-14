import "FCMPoolFactory"
import "MOET"
import "MockOracle"

transaction {
    prepare(signer: &Account) {
        FCMPoolFactory.createPool(
            defaultToken: Type<@MOET.Vault>(),
            priceOracle: MockOracle.PriceOracle()
        )
    }
}

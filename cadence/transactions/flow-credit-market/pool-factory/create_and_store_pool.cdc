import "DeFiActions"
import "FCMPoolFactory"
import "MockOracle"

/// Creates the protocol pool via FCMPoolFactory
///
/// @param defaultTokenIdentifier: The Type identifier (e.g. resource.getType().identifier) of the Pool's default token
///
transaction(defaultTokenIdentifier: String) {

    prepare(signer: &Account) {
        let defaultToken = CompositeType(defaultTokenIdentifier) ?? panic("Invalid defaultTokenIdentifier \(defaultTokenIdentifier)")
        let oracle = MockOracle.PriceOracle()

        FCMPoolFactory.createPool(defaultToken: defaultToken, priceOracle: oracle)
    }
}

import "MockOracle"

transaction(tokenTypeIdentifier: String, price: UFix64) {
    prepare(signer: &Account) {
        let tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")
        MockOracle.setPrice(forToken: tokenType, price: price)
    }
}

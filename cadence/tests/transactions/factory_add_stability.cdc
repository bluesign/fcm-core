import "FCMPoolFactory"

transaction {
    prepare(signer: &Account) {
        FCMPoolFactory.addStabilityExtension()
    }
}

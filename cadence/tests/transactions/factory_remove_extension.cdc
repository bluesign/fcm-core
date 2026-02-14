import "FCMPoolFactory"

transaction(extensionTypeIdentifier: String) {
    prepare(signer: &Account) {
        let extensionType = CompositeType(extensionTypeIdentifier)
            ?? panic("Unknown extension type: ".concat(extensionTypeIdentifier))
        FCMPoolFactory.removeExtension(extensionType)
    }
}


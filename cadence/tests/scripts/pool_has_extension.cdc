import "FCMPoolFactory"

access(all) fun main(extensionTypeIdentifier: String): Bool {
    let extType = CompositeType(extensionTypeIdentifier)
    if extType == nil {
        return false
    }
    return FCMPoolFactory.poolHasExtension(extType!)
}

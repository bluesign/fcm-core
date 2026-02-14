import "FlowCreditMarket"
import "FCMStabilityFee"

/// Returns the current balance of the stability fund for a given token type
///
/// @param tokenTypeIdentifier: The Type identifier of the token vault (e.g., "A.0x07.MOET.Vault")
/// @return The current stability balance for the token type
access(all) fun main(tokenTypeIdentifier: String): UFix64 {
    let tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")

    let protocolAddress = Type<@FlowCreditMarket.Pool>().address!
    let pool = getAccount(protocolAddress).capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not find Pool at path \(FlowCreditMarket.PoolPublicPath)")

    let ext = pool.borrowExtensionPublic(Type<@FCMStabilityFee.StabilityExtension>())
        ?? panic("StabilityExtension not found")
    let stabilityExt = ext as! &FCMStabilityFee.StabilityExtension

    return stabilityExt.getStabilityFundBalance(tokenType: tokenType)
}

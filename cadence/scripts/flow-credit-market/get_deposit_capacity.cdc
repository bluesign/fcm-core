import "FlowCreditMarket"
import "FCMDepositLimiter"

/// Returns the deposit capacity info for a specific token type.
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
/// @return A dictionary with "capacity" (current available) and "capacityCap" (maximum)
///
access(all) fun main(tokenTypeIdentifier: String): {String: UFix64} {
    let tokenType = CompositeType(tokenTypeIdentifier)
        ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")

    let protocolAddress = Type<@FlowCreditMarket.Pool>().address!
    let pool = getAccount(protocolAddress).capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not find Pool at path \(FlowCreditMarket.PoolPublicPath)")

    if let ext = pool.borrowExtensionPublic(Type<@FCMDepositLimiter.DepositLimiterExtension>()) {
        let depExt = ext as! &FCMDepositLimiter.DepositLimiterExtension
        return depExt.getDepositCapacityInfo(tokenType: tokenType)
    }
    return {"capacity": UFix64.max, "capacityCap": UFix64.max}
}

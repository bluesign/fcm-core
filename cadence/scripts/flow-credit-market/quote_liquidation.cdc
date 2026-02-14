import "FlowCreditMarket"
import "FCMTypes"
import "FCMLiquidationExt"

/// Script to quote a liquidation for a position
/// Returns the required repay amount, seize amount, and projected new health factor
access(all) fun main(
    poolAddress: Address,
    pid: UInt64,
    debtTypeIdentifier: String,
    seizeTypeIdentifier: String
): FCMTypes.LiquidationQuote {
    let pool = getAccount(poolAddress)
        .capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not borrow Pool reference")

    let ext = pool.borrowExtensionPublic(Type<@FCMLiquidationExt.LiquidationExtension>())
        ?? panic("LiquidationExtension not found")
    let liquidationExt = ext as! &FCMLiquidationExt.LiquidationExtension

    let debtType = CompositeType(debtTypeIdentifier)
        ?? panic("Invalid debt type identifier")
    let seizeType = CompositeType(seizeTypeIdentifier)
        ?? panic("Invalid seize type identifier")

    return liquidationExt.quoteLiquidation(pid: pid, debtType: debtType, seizeType: seizeType)
}

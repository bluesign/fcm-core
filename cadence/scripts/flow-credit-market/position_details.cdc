import "FlowCreditMarket"
import "FCMTypes"
import "FCMPoolHealth"

/// Returns the position details for a given position id, reverting if the position does not exist
///
/// @param pid: The Position ID
///
access(all)
fun main(pid: UInt64): FCMTypes.PositionDetails {
    let protocolAddress = Type<@FlowCreditMarket.Pool>().address!
    let pool = getAccount(protocolAddress).capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not find a configured FlowCreditMarket Pool in account \(protocolAddress) at path \(FlowCreditMarket.PoolPublicPath)")

    return FCMPoolHealth.getPositionDetails(pool: pool, pid: pid)
}

import "FlowCreditMarket"
import "FCMPoolHealth"

/// Returns the amount of funds available to withdraw while maintaining target health,
/// after a hypothetical deposit of the specified amount.
///
/// @param pid: The position ID
/// @param withdrawType: The vault type identifier to withdraw (e.g., "A.0x07.MOET.Vault")
/// @param targetHealth: The target health ratio to maintain
/// @param depositType: The vault type identifier being deposited
/// @param depositAmount: The hypothetical deposit amount
///
access(all)
fun main(
    pid: UInt64,
    withdrawType: String,
    targetHealth: UFix128,
    depositType: String,
    depositAmount: UFix64
): UFix64 {
    let _withdrawType = CompositeType(withdrawType) ?? panic("Invalid Vault identifier withdrawType \(withdrawType)")
    let _depositType = CompositeType(depositType) ?? panic("Invalid Vault identifier depositType \(depositType)")

    let protocolAddress = Type<@FlowCreditMarket.Pool>().address!
    let pool = getAccount(protocolAddress).capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not reference FlowCreditMarket Pool at address \(protocolAddress) at PublicPath \(FlowCreditMarket.PoolPublicPath)")

    return FCMPoolHealth.fundsAvailableAboveTargetHealthAfterDepositing(
        pool: pool,
        pid: pid,
        withdrawType: _withdrawType,
        targetHealth: targetHealth,
        depositType: _depositType,
        depositAmount: depositAmount
    )
}

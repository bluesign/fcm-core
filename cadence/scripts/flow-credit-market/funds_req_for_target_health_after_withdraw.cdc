import "FlowCreditMarket"
import "FCMPoolHealth"

/// Returns the amount of funds required to deposit to achieve target health,
/// after a hypothetical withdrawal of the specified amount.
///
/// @param pid: The position ID
/// @param depositType: The vault type identifier to deposit (e.g., "A.0x07.MOET.Vault")
/// @param targetHealth: The target health ratio to achieve
/// @param withdrawType: The vault type identifier being withdrawn
/// @param withdrawAmount: The hypothetical withdrawal amount
///
access(all)
fun main(
    pid: UInt64,
    depositType: String,
    targetHealth: UFix128,
    withdrawType: String,
    withdrawAmount: UFix64
): UFix64 {
    let _depositType = CompositeType(depositType) ?? panic("Invalid Vault identifier depositType \(depositType)")
    let _withdrawType = CompositeType(withdrawType) ?? panic("Invalid Vault identifier withdrawType \(withdrawType)")

    let protocolAddress = Type<@FlowCreditMarket.Pool>().address!
    let pool = getAccount(protocolAddress).capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        ?? panic("Could not reference FlowCreditMarket Pool at address \(protocolAddress) at PublicPath \(FlowCreditMarket.PoolPublicPath)")

    return FCMPoolHealth.fundsRequiredForTargetHealthAfterWithdrawing(
        pool: pool,
        pid: pid,
        depositType: _depositType,
        targetHealth: targetHealth,
        withdrawType: _withdrawType,
        withdrawAmount: withdrawAmount
    )
}

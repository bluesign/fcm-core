import "FlowCreditMarket"
import "MOET"

access(all) fun main(): UFix64 {
    // Pool is published at service account (0x0000000000000007)
    let poolCap = getAccount(0x0000000000000007).capabilities.get<&FlowCreditMarket.Pool>(
        FlowCreditMarket.PoolPublicPath
    )
    let poolRef = poolCap.borrow()!
    return poolRef.getLiquidationBonus(type: Type<@MOET.Vault>())
}

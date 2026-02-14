import "FlowCreditMarket"
import "FCMLiquidationExt"

access(all) fun main(tokenTypeIdentifier: String): Bool {
    // Pool is published at service account (0x0000000000000007)
    let poolCap = getAccount(0x0000000000000007).capabilities.get<&FlowCreditMarket.Pool>(
        FlowCreditMarket.PoolPublicPath
    )
    if !poolCap.check() {
        return false
    }
    let poolRef = poolCap.borrow()!
    let tokenType = CompositeType(tokenTypeIdentifier)!
    if let tokenState = poolRef.borrowTokenState(type: tokenType) {
        return tokenState[FCMLiquidationExt.LiquidationAttachment] != nil
    }
    return false
}

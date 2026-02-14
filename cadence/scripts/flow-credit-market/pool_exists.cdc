import "FlowCreditMarket"

access(all) fun main(address: Address): Bool {
    return getAccount(address)
        .capabilities
        .get<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
        .check()
}

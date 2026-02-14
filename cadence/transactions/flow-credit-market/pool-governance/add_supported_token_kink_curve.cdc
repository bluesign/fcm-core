import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMInterestRates"
import "FCMEntitlements"

/// Adds a token type as supported to the stored pool with a kink interest curve.
/// This uses KinkInterestCurve for utilization-based variable interest rates,
/// modeled after Aave v3's DefaultReserveInterestRateStrategyV2.
///
transaction(
    tokenTypeIdentifier: String,
    collateralFactor: UFix64,
    borrowFactor: UFix64,
    optimalUtilization: UFix128,
    baseRate: UFix128,
    slope1: UFix128,
    slope2: UFix128
) {
    let tokenType: Type
    let govExt: auth(FCMEntitlements.EGovernance) &FCMGovernanceExt.GovernanceExtension

    prepare(signer: auth(BorrowValue) &Account) {
        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")

        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow reference to Pool from \(FlowCreditMarket.PoolStoragePath) - ensure a Pool has been configured")

        let ext = pool.borrowExtension(Type<@FCMGovernanceExt.GovernanceExtension>())
            ?? panic("GovernanceExtension not found on Pool")
        self.govExt = ext as! auth(FCMEntitlements.EGovernance) &FCMGovernanceExt.GovernanceExtension
    }

    execute {
        self.govExt.addSupportedToken(
            tokenType: self.tokenType,
            collateralFactor: collateralFactor,
            borrowFactor: borrowFactor,
            interestCurve: FCMInterestRates.KinkInterestCurve(
                FCMInterestRates.KinkInterestCurveConfig(
                    optimalUtilization: optimalUtilization,
                    baseRate: baseRate,
                    slope1: slope1,
                    slope2: slope2
                )
            )
        )
    }
}

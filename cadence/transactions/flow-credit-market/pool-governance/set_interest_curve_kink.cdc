import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMInterestRates"
import "FCMEntitlements"

/// Updates the interest curve for an existing supported token to a KinkInterestCurve.
/// This allows changing from the default zero-rate curve to a utilization-based variable rate.
///
transaction(
    tokenTypeIdentifier: String,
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
        self.govExt.setInterestCurve(
            tokenType: self.tokenType,
            interestCurve: FCMInterestRates.KinkInterestCurve(
                optimalUtilization: optimalUtilization,
                baseRate: baseRate,
                slope1: slope1,
                slope2: slope2
            )
        )
    }
}

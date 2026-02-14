import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMInterestRates"
import "FCMEntitlements"

/// Updates the interest curve for an existing supported token to a FixedRateInterestCurve.
/// This sets a constant yearly interest rate regardless of utilization.
///
transaction(
    tokenTypeIdentifier: String,
    yearlyRate: UFix128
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
            interestCurve: FCMInterestRates.FixedRateInterestCurve(
                FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: yearlyRate)
            )
        )
    }
}

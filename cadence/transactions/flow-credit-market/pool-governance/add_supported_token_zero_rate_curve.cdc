import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMInterestRates"
import "FCMEntitlements"

/// Adds a token type as supported to the pool with a zero-rate interest curve (0% APY).
/// This uses FixedRateInterestCurve with yearlyRate: 0.0, suitable for testing or
/// scenarios where no interest should accrue.
/// All extension attachments are automatically added via the onTokenAdded callback.
///
transaction(
    tokenTypeIdentifier: String,
    collateralFactor: UFix64,
    borrowFactor: UFix64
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
        // Adding the supported token will trigger notifyTokenAdded on all extensions
        self.govExt.addSupportedToken(
            tokenType: self.tokenType,
            collateralFactor: collateralFactor,
            borrowFactor: borrowFactor,
            interestCurve: FCMInterestRates.FixedRateInterestCurve(
                FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.0)
            )
        )
    }
}

import "FlowCreditMarket"
import "FCMStabilityFee"
import "FCMEntitlements"

/// Sets the stability fee rate for a specific token type.
///
/// Only governance-authorized accounts can execute this transaction.
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
/// @param stabilityFeeRate: The fee rate as a fraction in [0, 1)
///
/// Emits: StabilityFeeRateUpdated
transaction(
    tokenTypeIdentifier: String,
    stabilityFeeRate: UFix64
) {
    let stabExt: auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMStabilityFee.StabilityExtension>())
            ?? panic("StabilityExtension not found on Pool")
        self.stabExt = ext as! auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")
    }

    execute {
        self.stabExt.setRate(tokenType: self.tokenType, rate: stabilityFeeRate)
    }
}

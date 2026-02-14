import "FlowCreditMarket"
import "FCMInsuranceFee"
import "FCMEntitlements"

/// Sets the insurance fee rate for a specific token type.
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
/// @param insuranceRate: The fee rate as a fraction in [0, 1)
///
/// Emits: InsuranceRateUpdated
transaction(
    tokenTypeIdentifier: String,
    insuranceRate: UFix64
) {
    let insExt: auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMInsuranceFee.InsuranceExtension>())
            ?? panic("InsuranceExtension not found on Pool")
        self.insExt = ext as! auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")
    }

    execute {
        self.insExt.setRate(tokenType: self.tokenType, rate: insuranceRate)
    }
}

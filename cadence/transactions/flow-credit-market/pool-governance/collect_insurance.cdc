import "FlowCreditMarket"
import "FCMInsuranceFee"
import "FCMEntitlements"

/// Manually triggers insurance collection for a specific token type.
/// This withdraws accrued insurance from reserves, swaps to MOET via the configured swapper,
/// and deposits the result into the pool's insurance fund.
///
/// Parameters:
/// - tokenTypeIdentifier: String identifier of the token type (e.g., "A.0x07.MOET.Vault")
transaction(tokenTypeIdentifier: String) {
    let insExt: auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        ) ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMInsuranceFee.InsuranceExtension>())
            ?? panic("InsuranceExtension not found on Pool")
        self.insExt = ext as! auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier: \(tokenTypeIdentifier)")
    }

    execute {
        self.insExt.collect(tokenType: self.tokenType)
    }
}

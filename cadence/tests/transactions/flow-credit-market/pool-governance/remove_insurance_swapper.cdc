import "FlowCreditMarket"
import "FCMEntitlements"
import "FCMInsuranceFee"

/// TEST-ONLY: Removes the insurance swapper for a given token type.
///
/// **Important:** This transaction intentionally does **not** set the
/// insurance rate to `0.0` before removing the insurance swapper.
///
/// As a result, this transaction **may fail** if the insurance rate for the
/// given token type is still set and greater than zero. This reflects the
/// expected protocol behavior when insurance accrual remains enabled but
/// no swapper is configured.
///
/// This transaction exists solely for **testing purposes** to validate
/// failure scenarios and invariants around insurance configuration.
/// It MUST NOT be used as a reference for production or governance flows.
///
/// @param tokenTypeIdentifier: The fully-qualified Cadence type identifier
transaction(tokenTypeIdentifier: String) {
    let insuranceExt: auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        ) ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMInsuranceFee.InsuranceExtension>())
            ?? panic("InsuranceExtension not found on Pool")
        self.insuranceExt = ext as! auth(FCMEntitlements.EGovernance) &FCMInsuranceFee.InsuranceExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")
    }

    execute {
        self.insuranceExt.setSwapper(tokenType: self.tokenType, swapper: nil)
    }
}

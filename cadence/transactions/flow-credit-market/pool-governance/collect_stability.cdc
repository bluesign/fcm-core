import "FlowCreditMarket"
import "FCMStabilityFee"
import "FCMEntitlements"

/// Manually triggers stability collection for a specific token type.
/// This withdraws accrued stability from reserves and deposits the result into the pool's stability fund.
///
/// Only governance-authorized accounts can execute this transaction.
///
/// Prerequisites:
/// - Token must have debit balance (totalDebitBalance > 0)
/// - Reserves must have available balance
/// - Time must have elapsed since last collection
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
transaction(tokenTypeIdentifier: String) {
    let stabExt: auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        ) ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMStabilityFee.StabilityExtension>())
            ?? panic("StabilityExtension not found on Pool")
        self.stabExt = ext as! auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier: \(tokenTypeIdentifier)")
    }

    execute {
        self.stabExt.collect(tokenType: self.tokenType)
    }
}

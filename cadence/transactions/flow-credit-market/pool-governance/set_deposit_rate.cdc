import "FlowCreditMarket"
import "FCMDepositLimiter"
import "FCMEntitlements"

/// Sets the deposit rate (hourly rate limit) for a specific token type.
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
/// @param hourlyRate: The maximum deposit amount allowed per hour
///
/// Emits: DepositLimiterConfigUpdated
transaction(tokenTypeIdentifier: String, hourlyRate: UFix64) {
    let depExt: auth(FCMEntitlements.EGovernance) &FCMDepositLimiter.DepositLimiterExtension
    let tokenType: Type

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMDepositLimiter.DepositLimiterExtension>())
            ?? panic("DepositLimiterExtension not found on Pool")
        self.depExt = ext as! auth(FCMEntitlements.EGovernance) &FCMDepositLimiter.DepositLimiterExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")
    }

    execute {
        self.depExt.setDepositRate(tokenType: self.tokenType, hourlyRate: hourlyRate)
    }
}

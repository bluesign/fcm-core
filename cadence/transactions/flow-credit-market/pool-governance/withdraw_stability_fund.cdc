import "FlowCreditMarket"
import "FungibleToken"
import "FCMStabilityFee"
import "FCMEntitlements"

/// Withdraws stability funds collected from stability fees for a specific token type.
///
/// Only governance-authorized accounts can execute this transaction.
///
/// @param tokenTypeIdentifier: The fully qualified type identifier of the token (e.g., "A.0x1.FlowToken.Vault")
/// @param amount: The amount to withdraw from the stability fund
/// @param recipient: The address to receive the withdrawn funds
/// @param recipientPath: The public path where the recipient's Receiver capability is published
transaction(
    tokenTypeIdentifier: String,
    amount: UFix64,
    recipient: Address,
    recipientPath: PublicPath
) {
    let stabExt: auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension
    let tokenType: Type
    let recipient: &{FungibleToken.Receiver}

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMStabilityFee.StabilityExtension>())
            ?? panic("StabilityExtension not found on Pool")
        self.stabExt = ext as! auth(FCMEntitlements.EGovernance) &FCMStabilityFee.StabilityExtension

        self.tokenType = CompositeType(tokenTypeIdentifier)
            ?? panic("Invalid tokenTypeIdentifier \(tokenTypeIdentifier)")

        self.recipient = getAccount(recipient)
            .capabilities.borrow<&{FungibleToken.Receiver}>(recipientPath)
            ?? panic("Could not borrow receiver ref")
    }

    execute {
        self.stabExt.withdrawStabilityFund(
            tokenType: self.tokenType,
            amount: amount,
            recipient: self.recipient
        )
    }
}

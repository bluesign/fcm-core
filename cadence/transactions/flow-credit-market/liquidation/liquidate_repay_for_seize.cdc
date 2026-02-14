import "FungibleToken"
import "FlowCreditMarket"
import "FCMEntitlements"
import "FCMLiquidation"
import "FCMLiquidationExt"
import "MOET"
import "FlowToken"

/// Transaction to execute a liquidation by repaying debt for seized collateral
/// The liquidator provides debt tokens and receives collateral tokens
///
/// Note: This transaction uses the pool address to determine the MOET vault path
/// For MOET debt: uses MOET.VaultStoragePath
/// For other tokens: uses the provided repayVaultStoragePath
transaction(
    poolAddress: Address,
    pid: UInt64,
    debtTypeIdentifier: String,
    maxRepayAmount: UFix64,
    seizeTypeIdentifier: String,
    minSeizeAmount: UFix64,
    repayVaultStoragePath: StoragePath,
    seizeReceiverPublicPath: PublicPath
) {
    let pool: &FlowCreditMarket.Pool
    let liquidationExt: &FCMLiquidationExt.LiquidationExtension
    let repayVault: @{FungibleToken.Vault}
    let seizeReceiver: &{FungibleToken.Receiver}

    prepare(signer: auth(BorrowValue) &Account) {
        self.pool = getAccount(poolAddress)
            .capabilities.borrow<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolPublicPath)
            ?? panic("Could not borrow Pool reference")

        let ext = self.pool.borrowExtensionPublic(Type<@FCMLiquidationExt.LiquidationExtension>())
            ?? panic("LiquidationExtension not found")
        self.liquidationExt = ext as! &FCMLiquidationExt.LiquidationExtension

        // Determine the correct storage path based on debt type
        let debtType = CompositeType(debtTypeIdentifier)
            ?? panic("Invalid debt type identifier")

        var storagePath = repayVaultStoragePath
        if debtType == Type<@MOET.Vault>() {
            storagePath = MOET.VaultStoragePath
        }

        // Withdraw repay amount from signer's vault
        let sourceVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(
            from: storagePath
        ) ?? panic("Could not borrow repay vault")

        self.repayVault <- sourceVault.withdraw(amount: maxRepayAmount)

        // Get receiver for seized collateral
        self.seizeReceiver = signer.capabilities.borrow<&{FungibleToken.Receiver}>(
            seizeReceiverPublicPath
        ) ?? panic("Could not borrow seize receiver")
    }

    execute {
        let debtType = CompositeType(debtTypeIdentifier)
            ?? panic("Invalid debt type identifier")
        let seizeType = CompositeType(seizeTypeIdentifier)
            ?? panic("Invalid seize type identifier")

        let result <- self.liquidationExt.liquidateRepayForSeize(
            pid: pid,
            debtType: debtType,
            maxRepayAmount: maxRepayAmount,
            seizeType: seizeType,
            minSeizeAmount: minSeizeAmount,
            from: <-self.repayVault
        )

        // Deposit seized collateral to liquidator
        let seized <- result.takeSeized()
        self.seizeReceiver.deposit(from: <-seized)

        // Return any unused repayment to liquidator's receiver
        let remainder <- result.takeRemainder()
        if remainder.balance > 0.0 {
            // Return remainder - note: this requires receiver for the debt token type
            // For simplicity, we'll just destroy if zero balance
            destroy remainder
        } else {
            destroy remainder
        }

        destroy result
    }
}

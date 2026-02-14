import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMEntitlements"

/// Enables or disables debug logging for the pool
///
/// NOTE: This transaction requires a setDebugLogging function to be implemented
/// on the GovernanceExtension. This is a placeholder for when that functionality
/// is added.
transaction(
    enabled: Bool
) {
    let govExt: auth(FCMEntitlements.EGovernance) &FCMGovernanceExt.GovernanceExtension

    prepare(signer: auth(BorrowValue) &Account) {
        let pool = signer.storage.borrow<auth(FCMEntitlements.EGovernance) &FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath)
            ?? panic("Could not borrow Pool at \(FlowCreditMarket.PoolStoragePath)")

        let ext = pool.borrowExtension(Type<@FCMGovernanceExt.GovernanceExtension>())
            ?? panic("GovernanceExtension not found on Pool")
        self.govExt = ext as! auth(FCMEntitlements.EGovernance) &FCMGovernanceExt.GovernanceExtension
    }

    execute {
        // TODO: Implement when setDebugLogging is added to GovernanceExtension
        panic("setDebugLogging not yet implemented in FCMGovernanceExt")
    }
}

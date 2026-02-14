import "FungibleToken"

/// FCMEntitlements
///
/// Core entitlements shared across all FlowCreditMarket modules.
/// This contract defines the entitlements used for access control.
///
access(all) contract FCMEntitlements {

    // ==================== ENTITLEMENTS ====================

    /// Entitlement for position-level operations (deposits, withdrawals, rebalancing)
    access(all) entitlement EPosition

    /// Entitlement for governance operations (adding tokens, setting parameters)
    access(all) entitlement EGovernance

    /// Entitlement for internal implementation details (state modifications)
    access(all) entitlement EImplementation

    /// Entitlement for participant operations (creating positions, depositing)
    access(all) entitlement EParticipant

    // ==================== ENTITLEMENT MAPPINGS ====================

    /// Entitlement mapping enabling authorized references on nested resources within InternalPosition
    access(all) entitlement mapping ImplementationUpdates {
        EImplementation -> Mutate
        EImplementation -> FungibleToken.Withdraw
    }
}

import "FCMPoolFactory"

/// Adds the DepositLimiterExtension to the pool via FCMPoolFactory.
///
/// This extension provides deposit capacity limiting functionality with:
/// - CapacityLimiter: Global deposit capacity cap
/// - UserLimiter: Per-user fractional limits
/// - RateLimiter: Time-based rate limiting
///
/// Emits: ExtensionAdded
transaction() {
    prepare(signer: &Account) {
        // No preparation needed - factory handles everything
    }

    execute {
        FCMPoolFactory.addDepositLimiterExtension()
    }
}

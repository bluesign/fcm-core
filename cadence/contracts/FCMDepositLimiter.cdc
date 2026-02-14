import "FCMEntitlements"
import "FCMTokenState"
import "FlowCreditMarket"

/// FCMDepositLimiter
///
/// Extension providing deposit capacity limiting for FlowCreditMarket.Pool.
/// Implements composable limiting with three strategies:
/// - CapacityLimiter: Global deposit capacity cap
/// - UserLimiter: Per-user fractional limits
/// - RateLimiter: Time-based rate limiting with periodic regeneration
///
/// Uses DepositLimiterAttachment on TokenState for per-token limiting.
///
access(all) contract FCMDepositLimiter {

    // ==================== EVENTS ====================

    access(all) event CapacityConsumed(
        poolUUID: UInt64,
        tokenType: String,
        pid: UInt64,
        amount: UFix64,
        remainingCapacity: UFix64
    )

    access(all) event RateLimitReset(
        poolUUID: UInt64,
        tokenType: String,
        newPeriodStart: UFix64
    )

    access(all) event DepositLimiterConfigUpdated(
        poolUUID: UInt64,
        tokenType: String,
        limiterType: String
    )

    // ==================== CONFIG INTERFACE ====================

    /// DepositLimiterConfig
    ///
    /// Interface for limiter configuration structs.
    access(all) struct interface DepositLimiterConfig {
        /// Returns the limiter type this config is valid for
        access(all) view fun limiterType(): Type
    }

    // ==================== LIMITER INTERFACE ====================

    /// DepositLimiter
    ///
    /// Interface for deposit limiting strategies.
    access(all) struct interface DepositLimiter {
        /// Check if deposit is allowed
        access(all) view fun canDeposit(amount: UFix64, pid: UInt64): Bool

        /// Get available amount for position
        access(all) view fun availableFor(pid: UInt64): UFix64

        /// Record a deposit consumption
        access(all) fun consume(amount: UFix64, pid: UInt64, tokenType: String, poolUUID: UInt64)

        /// Reset/regenerate limits (called periodically)
        access(all) fun regenerate(tokenType: String, poolUUID: UInt64)

        /// Update configuration
        access(all) fun updateConfig(_ config: {DepositLimiterConfig})
    }

    // ==================== CAPACITY LIMITER ====================

    /// CapacityLimiterConfig
    access(all) struct CapacityLimiterConfig: DepositLimiterConfig {
        access(all) let capacityCap: UFix64

        init(capacityCap: UFix64) {
            self.capacityCap = capacityCap
        }

        access(all) view fun limiterType(): Type {
            return Type<CapacityLimiter>()
        }
    }

    /// CapacityLimiter
    ///
    /// Limits total deposits to a fixed capacity cap.
    access(all) struct CapacityLimiter: DepositLimiter {
        /// Current available capacity
        access(all) var capacity: UFix64

        /// Maximum capacity
        access(all) var capacityCap: UFix64

        init(_ config: CapacityLimiterConfig) {
            self.capacity = config.capacityCap
            self.capacityCap = config.capacityCap
        }

        access(all) view fun canDeposit(amount: UFix64, pid: UInt64): Bool {
            return amount <= self.capacity
        }

        access(all) view fun availableFor(pid: UInt64): UFix64 {
            return self.capacity
        }

        access(all) fun consume(amount: UFix64, pid: UInt64, tokenType: String, poolUUID: UInt64) {
            pre {
                amount <= self.capacity: "Exceeds capacity"
            }
            self.capacity = self.capacity - amount

            emit CapacityConsumed(
                poolUUID: poolUUID,
                tokenType: tokenType,
                pid: pid,
                amount: amount,
                remainingCapacity: self.capacity
            )
        }

        access(all) fun regenerate(tokenType: String, poolUUID: UInt64) {
            // Capacity doesn't auto-regenerate; use updateConfig for manual reset
        }

        access(all) fun updateConfig(_ config: {DepositLimiterConfig}) {
            if let capacityConfig = config as? CapacityLimiterConfig {
                self.capacityCap = capacityConfig.capacityCap
                if self.capacity > self.capacityCap {
                    self.capacity = self.capacityCap
                }
            }
        }

        access(all) fun reset() {
            self.capacity = self.capacityCap
        }
    }

    // ==================== USER LIMITER ====================

    /// UserLimiterConfig
    access(all) struct UserLimiterConfig: DepositLimiterConfig {
        access(all) let fraction: UFix64
        access(all) let referenceCap: UFix64

        init(fraction: UFix64, referenceCap: UFix64) {
            pre {
                fraction > 0.0 && fraction <= 1.0: "Fraction must be in (0, 1]"
            }
            self.fraction = fraction
            self.referenceCap = referenceCap
        }

        access(all) view fun limiterType(): Type {
            return Type<UserLimiter>()
        }
    }

    /// UserLimiter
    ///
    /// Limits deposits per user as a fraction of a reference cap.
    access(all) struct UserLimiter: DepositLimiter {
        /// Per-user limit as fraction (e.g., 0.05 = 5%)
        access(all) var fraction: UFix64

        /// Reference cap for calculating user limit
        access(all) var referenceCap: UFix64

        /// Per-position usage tracking
        access(all) var usage: {UInt64: UFix64}

        init(_ config: UserLimiterConfig) {
            self.fraction = config.fraction
            self.referenceCap = config.referenceCap
            self.usage = {}
        }

        access(all) view fun userLimit(): UFix64 {
            return self.fraction * self.referenceCap
        }

        access(all) view fun canDeposit(amount: UFix64, pid: UInt64): Bool {
            let limit = self.userLimit()
            let used = self.usage[pid] ?? 0.0
            return (used + amount) <= limit
        }

        access(all) view fun availableFor(pid: UInt64): UFix64 {
            let limit = self.userLimit()
            let used = self.usage[pid] ?? 0.0
            return limit > used ? limit - used : 0.0
        }

        access(all) view fun getUsage(pid: UInt64): UFix64 {
            return self.usage[pid] ?? 0.0
        }

        access(all) fun consume(amount: UFix64, pid: UInt64, tokenType: String, poolUUID: UInt64) {
            let limit = self.userLimit()
            let used = self.usage[pid] ?? 0.0
            assert((used + amount) <= limit, message: "Exceeds user limit")
            self.usage[pid] = used + amount
        }

        access(all) fun regenerate(tokenType: String, poolUUID: UInt64) {
            self.usage = {}
        }

        access(all) fun updateConfig(_ config: {DepositLimiterConfig}) {
            if let userConfig = config as? UserLimiterConfig {
                self.fraction = userConfig.fraction
                self.referenceCap = userConfig.referenceCap
            }
        }
    }

    // ==================== RATE LIMITER ====================

    /// RateLimiterConfig
    access(all) struct RateLimiterConfig: DepositLimiterConfig {
        access(all) let limitPerPeriod: UFix64
        access(all) let periodSeconds: UFix64

        init(limitPerPeriod: UFix64, periodSeconds: UFix64) {
            self.limitPerPeriod = limitPerPeriod
            self.periodSeconds = periodSeconds
        }

        access(all) view fun limiterType(): Type {
            return Type<RateLimiter>()
        }
    }

    /// RateLimiter
    ///
    /// Limits deposits per time period (e.g., tokens per hour).
    access(all) struct RateLimiter: DepositLimiter {
        /// Maximum tokens allowed per period
        access(all) var limitPerPeriod: UFix64

        /// Period duration in seconds
        access(all) var periodSeconds: UFix64

        /// Amount used in current period
        access(all) var usedInPeriod: UFix64

        /// Start of current period
        access(all) var periodStart: UFix64

        init(_ config: RateLimiterConfig) {
            self.limitPerPeriod = config.limitPerPeriod
            self.periodSeconds = config.periodSeconds
            self.usedInPeriod = 0.0
            self.periodStart = getCurrentBlock().timestamp
        }

        access(all) view fun remainingInPeriod(): UFix64 {
            return self.limitPerPeriod > self.usedInPeriod
                ? self.limitPerPeriod - self.usedInPeriod
                : 0.0
        }

        access(all) view fun canDeposit(amount: UFix64, pid: UInt64): Bool {
            return amount <= self.remainingInPeriod()
        }

        access(all) view fun availableFor(pid: UInt64): UFix64 {
            return self.remainingInPeriod()
        }

        access(all) fun consume(amount: UFix64, pid: UInt64, tokenType: String, poolUUID: UInt64) {
            pre {
                amount <= self.remainingInPeriod(): "Exceeds rate limit"
            }
            self.usedInPeriod = self.usedInPeriod + amount
        }

        access(all) fun regenerate(tokenType: String, poolUUID: UInt64) {
            let currentTime = getCurrentBlock().timestamp
            let elapsed = currentTime - self.periodStart

            if elapsed >= self.periodSeconds {
                self.usedInPeriod = 0.0
                self.periodStart = currentTime

                emit RateLimitReset(
                    poolUUID: poolUUID,
                    tokenType: tokenType,
                    newPeriodStart: currentTime
                )
            }
        }

        access(all) fun updateConfig(_ config: {DepositLimiterConfig}) {
            if let rateConfig = config as? RateLimiterConfig {
                self.limitPerPeriod = rateConfig.limitPerPeriod
                self.periodSeconds = rateConfig.periodSeconds
            }
        }
    }

    // ==================== TOKEN STATE ATTACHMENT ====================

    /// DepositLimiterAttachment
    ///
    /// Attachment that adds composite deposit limiting functionality to TokenState.
    /// Combines multiple limiters - all must allow for deposit to succeed.
    access(all) attachment DepositLimiterAttachment for FCMTokenState.TokenState {
        access(self) var limiters: {Type: {DepositLimiter}}

        init(_ limiters: [{DepositLimiter}]) {
            self.limiters = {}
            for limiter in limiters {
                self.limiters[limiter.getType()] = limiter
            }
        }

        /// Updates a limiter configuration
        access(Mutate) fun updateConfig(_ config: {DepositLimiterConfig}) {
            var limiter = self.limiters[config.limiterType()]
                ?? panic("No limiter found for config type")
            limiter.updateConfig(config)
            // Write the modified copy back to the dictionary
            self.limiters[config.limiterType()] = limiter
        }

        /// Regenerates all limiters based on time
        access(all) fun regenerate(poolUUID: UInt64) {
            for t in self.limiters.keys {
                var limiter = self.limiters[t]!
                limiter.regenerate(tokenType: base.tokenType.identifier, poolUUID: poolUUID)
                self.limiters[t] = limiter
            }
        }

        /// Calculates the per-user deposit limit
        access(all) view fun getUserDepositLimit(): UFix64 {
            if let userLimiter = self.limiters[Type<UserLimiter>()] as? UserLimiter {
                return userLimiter.userLimit()
            }
            return UFix64.max
        }

        /// Consumes deposit capacity across all limiters
        access(all) fun consume(_ amount: UFix64, pid: UInt64, poolUUID: UInt64) {
            for t in self.limiters.keys {
                var limiter = self.limiters[t]!
                limiter.consume(amount: amount, pid: pid, tokenType: base.tokenType.identifier, poolUUID: poolUUID)
                self.limiters[t] = limiter
            }
        }

        /// Returns available deposit for a position (minimum across all limiters)
        access(all) view fun availableFor(pid: UInt64): UFix64 {
            var minAvailable = UFix64.max
            for limiter in self.limiters.values {
                let available = limiter.availableFor(pid: pid)
                if available < minAvailable {
                    minAvailable = available
                }
            }
            return minAvailable
        }

        /// Returns the global deposit limit (capacity limiter's current capacity)
        access(all) view fun depositLimit(): UFix64 {
            if let capacityLimiter = self.limiters[Type<CapacityLimiter>()] as? CapacityLimiter {
                return capacityLimiter.capacity
            }
            return UFix64.max
        }

        /// Returns the capacity cap
        access(all) view fun depositCapacityCap(): UFix64 {
            if let capacityLimiter = self.limiters[Type<CapacityLimiter>()] as? CapacityLimiter {
                return capacityLimiter.capacityCap
            }
            return UFix64.max
        }

        /// Returns whether a deposit of the given amount can be made by the position
        access(all) view fun canDeposit(amount: UFix64, pid: UInt64): Bool {
            for limiter in self.limiters.values {
                if !limiter.canDeposit(amount: amount, pid: pid) {
                    return false
                }
            }
            return true
        }

        /// Returns a specific limiter by type
        access(all) view fun getLimiter(_ type: Type): {DepositLimiter}? {
            return self.limiters[type]
        }
    }

    // ==================== EXTENSION RESOURCE ====================

    /// DepositLimiterExtension
    ///
    /// Resource providing deposit limiting operations for a Pool.
    access(all) resource DepositLimiterExtension: FlowCreditMarket.IPoolExtension {

        /// Capability to access the pool
        access(self) var poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>?

        /// Default capacity cap for new token states
        access(all) var defaultCapacityCap: UFix64

        /// Default user limit fraction for new token states
        access(all) var defaultUserFraction: UFix64

        /// Default rate limit per period for new token states
        access(all) var defaultRateLimitPerPeriod: UFix64

        /// Default rate limit period in seconds
        access(all) var defaultRateLimitPeriodSeconds: UFix64

        init() {
            self.poolCap = nil
            self.defaultCapacityCap = 1_000_000.0
            self.defaultUserFraction = 0.05
            self.defaultRateLimitPerPeriod = 1_000_000.0
            self.defaultRateLimitPeriodSeconds = 3600.0
        }

        /// Borrow the pool reference
        access(self) fun borrowPool(): auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool {
            return self.poolCap!.borrow() ?? panic("Pool capability invalid")
        }

        // ==================== IPoolExtension ====================

        access(FCMEntitlements.EImplementation) fun onRegistered(poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>) {
            self.poolCap = poolCap
            // Attach to all existing token states
            self.attachToAllTokenStates()
        }

        /// Called when a new token is added to the pool.
        access(FCMEntitlements.EImplementation) fun onTokenAdded(tokenType: Type) {
            self.attachToTokenState(tokenType: tokenType)
        }

        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool {
            return true
        }

        // ==================== VIEW FUNCTIONS ====================

        /// Returns deposit capacity info for a token type
        access(all) fun getDepositCapacityInfo(tokenType: Type): {String: UFix64} {
            let pool = self.poolCap!.borrow() ?? panic("Pool capability invalid")
            let tokenState = pool.borrowTokenState(type: tokenType)
            if tokenState == nil {
                return {"capacity": 0.0, "capacityCap": 0.0}
            }

            let depositLimiter = tokenState![DepositLimiterAttachment]

            var capacity: UFix64 = UFix64.max
            var capacityCap: UFix64 = UFix64.max

            if let limiter = depositLimiter {
                capacity = limiter.depositLimit()
                capacityCap = limiter.depositCapacityCap()
            }

            return {
                "capacity": capacity,
                "capacityCap": capacityCap
            }
        }

        /// Returns available deposit for a position
        access(all) fun availableFor(tokenType: Type, pid: UInt64): UFix64 {
            let pool = self.poolCap!.borrow() ?? panic("Pool capability invalid")
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let limiter = tokenState[DepositLimiterAttachment] {
                    return limiter.availableFor(pid: pid)
                }
            }
            return UFix64.max
        }

        /// Check if deposit can be made
        access(all) fun canDeposit(tokenType: Type, amount: UFix64, pid: UInt64): Bool {
            let pool = self.poolCap!.borrow() ?? panic("Pool capability invalid")
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let limiter = tokenState[DepositLimiterAttachment] {
                    return limiter.canDeposit(amount: amount, pid: pid)
                }
            }
            return true
        }

        // ==================== GOVERNANCE FUNCTIONS ====================

        /// Set default configuration for new token states
        access(FCMEntitlements.EGovernance) fun setDefaults(
            capacityCap: UFix64?,
            userFraction: UFix64?,
            rateLimitPerPeriod: UFix64?,
            rateLimitPeriodSeconds: UFix64?
        ) {
            if let cap = capacityCap {
                self.defaultCapacityCap = cap
            }
            if let fraction = userFraction {
                self.defaultUserFraction = fraction
            }
            if let limit = rateLimitPerPeriod {
                self.defaultRateLimitPerPeriod = limit
            }
            if let period = rateLimitPeriodSeconds {
                self.defaultRateLimitPeriodSeconds = period
            }
        }

        /// Attach DepositLimiterAttachment to a TokenState with default config
        access(FCMEntitlements.EImplementation) fun attachToTokenState(tokenType: Type) {
            self.attachToTokenStateWithConfig(
                tokenType: tokenType,
                capacityCap: self.defaultCapacityCap,
                userFraction: self.defaultUserFraction,
                rateLimitPerPeriod: self.defaultRateLimitPerPeriod,
                rateLimitPeriodSeconds: self.defaultRateLimitPeriodSeconds
            )
        }

        /// Attach DepositLimiterAttachment to a TokenState with custom config
        access(FCMEntitlements.EImplementation) fun attachToTokenStateWithConfig(
            tokenType: Type,
            capacityCap: UFix64,
            userFraction: UFix64,
            rateLimitPerPeriod: UFix64,
            rateLimitPeriodSeconds: UFix64
        ) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowTokenState(type: tokenType)!
            // Only attach if not already attached
            if tokenState[DepositLimiterAttachment] == nil {
                var state = pool._takeTokenState(tokenType: tokenType)!
                let limiters: [{DepositLimiter}] = [
                    CapacityLimiter(CapacityLimiterConfig(capacityCap: capacityCap)),
                    UserLimiter(UserLimiterConfig(fraction: userFraction, referenceCap: capacityCap)),
                    RateLimiter(RateLimiterConfig(limitPerPeriod: rateLimitPerPeriod, periodSeconds: rateLimitPeriodSeconds))
                ]
                let withAttachment = attach DepositLimiterAttachment(limiters) to state
                pool._setTokenState(tokenType: tokenType, state: withAttachment)
            }
        }

        /// Attach DepositLimiterAttachment to all existing TokenStates
        access(all) fun attachToAllTokenStates() {
            let pool = self.borrowPool()
            for tokenType in pool.getSupportedTokenTypes() {
                self.attachToTokenState(tokenType: tokenType)
            }
        }

        /// Update deposit limiter configuration for a token
        access(FCMEntitlements.EGovernance) fun updateLimiterConfig(tokenType: Type, config: {DepositLimiterConfig}) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let limiterAttachment = tokenState[DepositLimiterAttachment]
                ?? panic("DepositLimiterAttachment missing")
            limiterAttachment.updateConfig(config)

            emit DepositLimiterConfigUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                limiterType: config.limiterType().identifier
            )
        }

        /// Set deposit capacity cap
        access(FCMEntitlements.EGovernance) fun setDepositCapacityCap(tokenType: Type, cap: UFix64) {
            self.updateLimiterConfig(
                tokenType: tokenType,
                config: CapacityLimiterConfig(capacityCap: cap)
            )
        }

        /// Set deposit rate (rate limit per period)
        access(FCMEntitlements.EGovernance) fun setDepositRate(tokenType: Type, hourlyRate: UFix64) {
            self.updateLimiterConfig(
                tokenType: tokenType,
                config: RateLimiterConfig(limitPerPeriod: hourlyRate, periodSeconds: 3600.0)
            )
        }

        /// Set deposit limit fraction (per-user limit)
        access(FCMEntitlements.EGovernance) fun setDepositLimitFraction(tokenType: Type, fraction: UFix64) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowTokenState(type: tokenType)!
            let limiterAttachment = tokenState[DepositLimiterAttachment]
                ?? panic("DepositLimiterAttachment missing")

            // Get current reference cap from capacity limiter
            var referenceCap = self.defaultCapacityCap
            if let capacityLimiter = limiterAttachment.getLimiter(Type<CapacityLimiter>()) as? CapacityLimiter {
                referenceCap = capacityLimiter.capacityCap
            }

            self.updateLimiterConfig(
                tokenType: tokenType,
                config: UserLimiterConfig(fraction: fraction, referenceCap: referenceCap)
            )
        }

        /// Regenerate deposit capacity for a token
        access(all) fun regenerateCapacity(tokenType: Type) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenState(type: tokenType)
            tokenState[DepositLimiterAttachment]!.regenerate(poolUUID: pool.uuid)
        }

        /// Regenerate deposit capacity for all tokens
        access(all) fun regenerateAllCapacities() {
            let pool = self.borrowPool()
            for tokenType in pool.getSupportedTokenTypes() {
                let tokenState = pool.borrowUpdatedTokenState(type: tokenType)
                tokenState[DepositLimiterAttachment]?.regenerate(poolUUID: pool.uuid)
            }
        }

        /// Consume deposit capacity (called during deposit operations)
        access(all) fun consumeCapacity(tokenType: Type, amount: UFix64, pid: UInt64) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowUpdatedTokenState(type: tokenType)
            let limiterAttachment = tokenState[DepositLimiterAttachment]
            if limiterAttachment != nil {
                limiterAttachment!.consume(amount, pid: pid, poolUUID: pool.uuid)
            }
        }
    }

    /// Create a new DepositLimiterExtension
    access(account) fun createExtension(): @DepositLimiterExtension {
        return <- create DepositLimiterExtension()
    }

    init() {}
}

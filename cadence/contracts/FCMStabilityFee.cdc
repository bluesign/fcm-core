import "FungibleToken"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMInterestRates"
import "FCMTokenState"
import "FlowCreditMarket"

/// FCMStabilityFee
///
/// Extension providing stability fund operations for FlowCreditMarket.Pool.
/// Implements IProtocolFeeCollector to contribute to protocol fee rate.
/// Uses StabilityFeeAttachment on TokenState for per-token rate and collection time.
/// Stores stability funds per token type.
///
access(all) contract FCMStabilityFee {

    // ==================== EVENTS ====================

    access(all) event StabilityFeeRateUpdated(poolUUID: UInt64, tokenType: String, rate: UFix64)
    access(all) event StabilityFeeCollected(poolUUID: UInt64, tokenType: String, amount: UFix64)
    access(all) event StabilityFundWithdrawn(poolUUID: UInt64, tokenType: String, amount: UFix64)

    // ==================== TOKEN STATE ATTACHMENT ====================

    /// StabilityFeeAttachment
    ///
    /// Attachment on TokenState storing per-token stability fee data.
    access(all) attachment StabilityFeeAttachment for FCMTokenState.TokenState {

        /// The stability fee rate for this token (e.g., 0.05 = 5%)
        access(all) var rate: UFix64

        /// Timestamp of the last collection for this token
        access(all) var lastCollectionTime: UFix64

        init() {
            self.rate = 0.0
            self.lastCollectionTime = getCurrentBlock().timestamp
        }

        /// Get the rate
        access(all) view fun getRate(): UFix64 {
            return self.rate
        }

        /// Set the rate
        access(Mutate) fun setRate(_ rate: UFix64) {
            self.rate = rate
        }

        /// Get the last collection timestamp
        access(all) view fun getLastCollectionTime(): UFix64 {
            return self.lastCollectionTime
        }

        /// Update last collection time
        access(Mutate) fun setLastCollectionTime(_ time: UFix64) {
            self.lastCollectionTime = time
        }
    }

    // ==================== EXTENSION RESOURCE ====================

    /// StabilityExtension
    ///
    /// Resource providing stability fund operations for a Pool.
    /// Implements IProtocolFeeCollector so Pool can query the rate and collect fees.
    /// Stores stability funds per token type.
    access(all) resource StabilityExtension: FlowCreditMarket.IPoolExtension, FlowCreditMarket.IProtocolFeeCollector {

        /// Capability to access the pool
        access(self) var poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>?

        /// Stability funds per token type
        access(self) var stabilityFunds: @{Type: {FungibleToken.Vault}}

        init() {
            self.poolCap = nil
            self.stabilityFunds <- {}
        }

        /// Borrow the pool reference
        access(self) fun borrowPool(): auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool {
            return self.poolCap!.borrow() ?? panic("Pool capability invalid")
        }

        // ==================== IPoolExtension ====================

        access(FCMEntitlements.EImplementation) fun onRegistered(poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>) {
            self.poolCap = poolCap
            let pool = self.borrowPool()
            // Attach to all existing token states
            for tokenType in pool.getSupportedTokenTypes() {
                self.attachToTokenState(tokenType: tokenType)
            }
        }

        /// Called when a new token is added to the pool.
        access(FCMEntitlements.EImplementation) fun onTokenAdded(tokenType: Type) {
            self.attachToTokenState(tokenType: tokenType)
        }

        /// Check if extension can be removed - requires all stability funds to be empty
        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool {
            for tokenType in self.stabilityFunds.keys {
                let vaultRef = &self.stabilityFunds[tokenType] as &{FungibleToken.Vault}?
                if vaultRef != nil && vaultRef!.balance > 0.0 {
                    return false
                }
            }
            return true
        }

        // ==================== IProtocolFeeCollector ====================

        /// Returns the protocol fee rate for this extension for a given token type
        access(all) fun getRate(tokenType: Type): UFix64 {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let stabAttachment = tokenState[StabilityFeeAttachment] {
                    return stabAttachment.getRate()
                }
            }
            return 0.0
        }

        /// Returns the protocol fee rate for this extension for a given token type, or nil if not supported
        access(all) fun getRateOptional(tokenType: Type): UFix64? {
            let pool = self.borrowPool()
            if !pool.isTokenSupported(tokenType: tokenType) {
                return nil
            }
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let stabAttachment = tokenState[StabilityFeeAttachment] {
                    return stabAttachment.getRate()
                }
            }
            return nil
        }

        /// Collect stability fees for a token type (implements IProtocolFeeCollector)
        access(FCMEntitlements.EGovernance) fun collect(tokenType: Type) {
            let pool = self.borrowPool()
            if !pool.isTokenSupported(tokenType: tokenType) {
                return
            }

            let currentTime = getCurrentBlock().timestamp

            // Get token state and attachment (authorized for Mutate)
            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let stabAttachment = tokenState[StabilityFeeAttachment]
            if stabAttachment == nil {
                return
            }

            let rate = stabAttachment!.getRate()
            let lastTime = stabAttachment!.getLastCollectionTime()

            // Skip if no time elapsed or rate is zero
            if currentTime <= lastTime || rate == 0.0 {
                stabAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Get interest info
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]
            if interestAttachment == nil {
                stabAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Check if reserves exist
            if !pool.hasReserve(type: tokenType) {
                stabAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Calculate stability amount: percentage of debit income
            let timeElapsed = currentTime - lastTime
            let currentDebitRate = interestAttachment!.getCurrentDebitRate()
            let interestIncome = tokenState.totalDebitBalance * (FlowCreditMarketMath.powUFix128(currentDebitRate, timeElapsed) - 1.0)
            let stabilityAmount = interestIncome * UFix128(rate)
            let stabilityAmountUFix64 = FlowCreditMarketMath.toUFix64RoundDown(stabilityAmount)

            stabAttachment!.setLastCollectionTime(currentTime)

            if stabilityAmountUFix64 == 0.0 {
                return
            }

            // Withdraw from reserves
            let reserveRef = pool._borrowReserve(type: tokenType)!
            if reserveRef.balance == 0.0 {
                return
            }

            let amountToCollect = stabilityAmountUFix64 > reserveRef.balance
                ? reserveRef.balance
                : stabilityAmountUFix64
            let collectedVault <- reserveRef.withdraw(amount: amountToCollect)

            // Deposit to stability fund
            if self.stabilityFunds[tokenType] == nil {
                self.stabilityFunds[tokenType] <-! collectedVault
            } else {
                let fundRef = &self.stabilityFunds[tokenType] as &{FungibleToken.Vault}?
                fundRef!.deposit(from: <-collectedVault)
            }

            emit StabilityFeeCollected(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                amount: amountToCollect
            )
        }

        // ==================== VIEW FUNCTIONS ====================

        access(all) fun getLastCollectionTime(tokenType: Type): UFix64? {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let stabAttachment = tokenState[StabilityFeeAttachment] {
                    return stabAttachment.getLastCollectionTime()
                }
            }
            return nil
        }

        access(all) view fun getStabilityFundBalance(tokenType: Type): UFix64 {
            if let fundRef = &self.stabilityFunds[tokenType] as &{FungibleToken.Vault}? {
                return fundRef.balance
            }
            return 0.0
        }

        // ==================== GOVERNANCE FUNCTIONS ====================

        /// Set the stability fee rate for a token type
        /// Note: Combined protocol fee rate (insurance + stability) must be < 1.0
        access(FCMEntitlements.EGovernance) fun setRate(tokenType: Type, rate: UFix64) {
            pre {
                rate < 1.0: "Rate must be less than 100%"
            }

            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let stabAttachment = tokenState[StabilityFeeAttachment]
                ?? panic("StabilityFeeAttachment not found for token type")

            // Check that combined protocol fee rate won't exceed 1.0
            let currentRate = stabAttachment.getRate()
            let currentTotalRate = pool.getTotalProtocolFeeRate(tokenType: tokenType)
            let newTotalRate = currentTotalRate - currentRate + rate
            assert(newTotalRate < 1.0, message: "Combined protocol fee rate must be less than 100%")

            stabAttachment.setRate(rate)

            emit StabilityFeeRateUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                rate: rate
            )
        }

        /// Withdraw from stability fund
        access(FCMEntitlements.EGovernance) fun withdrawStabilityFund(
            tokenType: Type,
            amount: UFix64,
            recipient: &{FungibleToken.Receiver}
        ) {
            pre {
                self.stabilityFunds[tokenType] != nil: "No stability fund for token type"
                amount > 0.0: "Amount must be positive"
            }

            let pool = self.borrowPool()
            let fundRef = &self.stabilityFunds[tokenType] as auth(FungibleToken.Withdraw) &{FungibleToken.Vault}?
            assert(fundRef!.balance >= amount, message: "Insufficient stability fund balance")

            let withdrawn <- fundRef!.withdraw(amount: amount)
            recipient.deposit(from: <-withdrawn)

            emit StabilityFundWithdrawn(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                amount: amount
            )
        }

        /// Attach StabilityFeeAttachment to a TokenState
        access(FCMEntitlements.EImplementation) fun attachToTokenState(tokenType: Type) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Token type not supported")

            let tokenState = pool.borrowTokenState(type: tokenType)!
            // Only attach if not already attached
            if tokenState[StabilityFeeAttachment] == nil {
                var state = pool._takeTokenState(tokenType: tokenType)!
                let withAttachment = attach StabilityFeeAttachment() to state
                pool._setTokenState(tokenType: tokenType, state: withAttachment)
            }
        }
    }

    /// Create a new StabilityExtension
    access(account) fun createExtension(): @StabilityExtension {
        return <- create StabilityExtension()
    }

    init() {}
}

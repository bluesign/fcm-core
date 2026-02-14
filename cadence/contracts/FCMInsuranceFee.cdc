import "FungibleToken"
import "DeFiActions"
import "MOET"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMInterestRates"
import "FCMTokenState"
import "FlowCreditMarket"

/// FCMInsuranceFee
///
/// Extension providing insurance fund operations for FlowCreditMarket.Pool.
/// Implements IProtocolFeeCollector to contribute to protocol fee rate.
/// Uses InsuranceFeeAttachment on TokenState for per-token rate and collection time.
///
access(all) contract FCMInsuranceFee {

    // ==================== EVENTS ====================

    access(all) event InsuranceRateUpdated(poolUUID: UInt64, tokenType: String, rate: UFix64)
    access(all) event InsuranceSwapperUpdated(poolUUID: UInt64, tokenType: String, hasSwapper: Bool)
    access(all) event InsuranceFeeCollected(poolUUID: UInt64, tokenType: String, tokenAmount: UFix64, moetAmount: UFix64)

    // ==================== TOKEN STATE ATTACHMENT ====================

    /// InsuranceFeeAttachment
    ///
    /// Attachment on TokenState storing per-token insurance data.
    access(all) attachment InsuranceFeeAttachment for FCMTokenState.TokenState {

        /// The insurance fee rate for this token (e.g., 0.001 = 0.1%)
        access(all) var rate: UFix64

        /// Timestamp of the last collection for this token
        access(all) var lastCollectionTime: UFix64

        /// Swapper for converting this token to MOET
        access(all) var swapper: {DeFiActions.Swapper}?

        init() {
            self.rate = 0.0
            self.lastCollectionTime = getCurrentBlock().timestamp
            self.swapper = nil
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

        /// Check if swapper is configured
        access(all) view fun hasSwapper(): Bool {
            return self.swapper != nil
        }

        /// Get the swapper
        access(all) view fun getSwapper(): {DeFiActions.Swapper}? {
            return self.swapper
        }

        /// Set the swapper
        access(Mutate) fun setSwapper(_ swapper: {DeFiActions.Swapper}?) {
            if let s = swapper {
                assert(s.inType() == base.tokenType, message: "Swapper input must match token type")
                assert(s.outType() == Type<@MOET.Vault>(), message: "Swapper output must be MOET")
            }
            self.swapper = swapper
        }
    }

    // ==================== EXTENSION RESOURCE ====================

    /// InsuranceExtension
    ///
    /// Resource providing insurance fund operations for a Pool.
    /// Implements IProtocolFeeCollector so Pool can query the rate and collect fees.
    access(all) resource InsuranceExtension: FlowCreditMarket.IPoolExtension, FlowCreditMarket.IProtocolFeeCollector {

        /// Capability to access the pool
        access(self) var poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>?

        /// Insurance fund (stored as MOET)
        access(self) var insuranceFund: @MOET.Vault

        init() {
            self.poolCap = nil
            self.insuranceFund <- MOET.createEmptyVault(vaultType: Type<@MOET.Vault>())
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

        /// Check if extension can be removed - requires insurance fund to be empty
        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool {
            return self.insuranceFund.balance == 0.0
        }

        // ==================== IProtocolFeeCollector ====================

        /// Returns the protocol fee rate for this extension for a given token type
        access(all) fun getRate(tokenType: Type): UFix64 {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let insAttachment = tokenState[InsuranceFeeAttachment] {
                    return insAttachment.getRate()
                }
            }
            return 0.0
        }

        /// Collect insurance fees for a token type (implements IProtocolFeeCollector)
        access(FCMEntitlements.EGovernance) fun collect(tokenType: Type) {
            let pool = self.borrowPool()
            if !pool.isTokenSupported(tokenType: tokenType) {
                return
            }

            let currentTime = getCurrentBlock().timestamp

            // Get token state and attachment (authorized for Mutate)
            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let insAttachment = tokenState[InsuranceFeeAttachment]
            if insAttachment == nil {
                return
            }

            let rate = insAttachment!.getRate()
            let lastTime = insAttachment!.getLastCollectionTime()

            // Skip if no time elapsed or rate is zero
            if currentTime <= lastTime || rate == 0.0 {
                insAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Need swapper to collect
            let swapper = insAttachment!.getSwapper()
            if swapper == nil {
                insAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Get interest info
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]
            if interestAttachment == nil {
                insAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Check if reserves exist
            if !pool.hasReserve(type: tokenType) {
                insAttachment!.setLastCollectionTime(currentTime)
                return
            }

            // Calculate insurance amount: percentage of debit income
            let timeElapsed = currentTime - lastTime
            let currentDebitRate = interestAttachment!.getCurrentDebitRate()
            let interestIncome = tokenState.totalDebitBalance * (FlowCreditMarketMath.powUFix128(currentDebitRate, timeElapsed) - 1.0)
            let insuranceAmount = interestIncome * UFix128(rate)
            let insuranceAmountUFix64 = FlowCreditMarketMath.toUFix64RoundDown(insuranceAmount)

            insAttachment!.setLastCollectionTime(currentTime)

            if insuranceAmountUFix64 == 0.0 {
                return
            }

            // Withdraw from reserves
            let reserveRef = pool._borrowReserve(type: tokenType)!
            if reserveRef.balance == 0.0 {
                return
            }

            let amountToCollect = insuranceAmountUFix64 > reserveRef.balance
                ? reserveRef.balance
                : insuranceAmountUFix64
            let collectedVault <- reserveRef.withdraw(amount: amountToCollect)

            // Swap to MOET
            let quote = swapper!.quoteOut(forProvided: amountToCollect, reverse: false)
            let moetVault <- swapper!.swap(quote: quote, inVault: <-collectedVault) as! @MOET.Vault
            let moetAmount = moetVault.balance

            // Deposit to insurance fund
            self.insuranceFund.deposit(from: <-moetVault)

            emit InsuranceFeeCollected(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                tokenAmount: amountToCollect,
                moetAmount: moetAmount
            )
        }

        // ==================== VIEW FUNCTIONS ====================

        access(all) view fun insuranceFundBalance(): UFix64 {
            return self.insuranceFund.balance
        }

        access(all) fun hasSwapper(tokenType: Type): Bool {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let insAttachment = tokenState[InsuranceFeeAttachment] {
                    return insAttachment.hasSwapper()
                }
            }
            return false
        }

        access(all) fun getLastCollectionTime(tokenType: Type): UFix64? {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let insAttachment = tokenState[InsuranceFeeAttachment] {
                    return insAttachment.getLastCollectionTime()
                }
            }
            return nil
        }

        /// Get insurance rate for a token type, returning nil if token is not supported
        access(all) fun getRateOptional(tokenType: Type): UFix64? {
            let pool = self.borrowPool()
            if !pool.isTokenSupported(tokenType: tokenType) {
                return nil
            }
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let insAttachment = tokenState[InsuranceFeeAttachment] {
                    return insAttachment.getRate()
                }
            }
            return nil
        }

        // ==================== GOVERNANCE FUNCTIONS ====================

        /// Set the insurance fee rate for a token type
        /// Note: Swapper must be configured before setting a non-zero rate
        /// Note: Combined protocol fee rate (insurance + stability) must be < 1.0
        access(FCMEntitlements.EGovernance) fun setRate(tokenType: Type, rate: UFix64) {
            pre {
                rate < 1.0: "Rate must be less than 100%"
            }

            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let insAttachment = tokenState[InsuranceFeeAttachment]
                ?? panic("InsuranceFeeAttachment not found for token type")

            // Require swapper is configured before setting a non-zero rate
            if rate > 0.0 && !insAttachment.hasSwapper() {
                panic("Cannot set non-zero rate without configuring swapper first")
            }

            // Check that combined protocol fee rate won't exceed 1.0
            let currentRate = insAttachment.getRate()
            let currentTotalRate = pool.getTotalProtocolFeeRate(tokenType: tokenType)
            let newTotalRate = currentTotalRate - currentRate + rate
            assert(newTotalRate < 1.0, message: "Combined protocol fee rate must be less than 100%")

            insAttachment.setRate(rate)

            emit InsuranceRateUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                rate: rate
            )
        }

        /// Set swapper for a token type
        /// Note: Cannot remove swapper (set to nil) if rate is non-zero
        access(FCMEntitlements.EGovernance) fun setSwapper(tokenType: Type, swapper: {DeFiActions.Swapper}?) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let insAttachment = tokenState[InsuranceFeeAttachment]
                ?? panic("InsuranceFeeAttachment not found for token type")

            // Cannot remove swapper if rate is non-zero
            if swapper == nil && insAttachment.getRate() > 0.0 {
                panic("Cannot remove swapper while insurance rate is non-zero")
            }

            insAttachment.setSwapper(swapper)

            emit InsuranceSwapperUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                hasSwapper: swapper != nil
            )
        }

        /// Attach InsuranceFeeAttachment to a TokenState
        access(FCMEntitlements.EImplementation) fun attachToTokenState(tokenType: Type) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Token type not supported")

            let tokenState = pool.borrowTokenState(type: tokenType)!
            // Only attach if not already attached
            if tokenState[InsuranceFeeAttachment] == nil {
                var state = pool._takeTokenState(tokenType: tokenType)!
                let withAttachment = attach InsuranceFeeAttachment() to state
                pool._setTokenState(tokenType: tokenType, state: withAttachment)
            }
        }
    }

    /// Create a new InsuranceExtension
    access(account) fun createExtension(): @InsuranceExtension {
        return <- create InsuranceExtension()
    }

    init() {}
}

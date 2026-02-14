import "FungibleToken"
import "DeFiActions"
import "DeFiActionsUtils"

import "FCMEntitlements"
import "FCMTypes"
import "FCMInterestRates"
import "FCMTokenState"
import "FCMPosition"
import "FCMLiquidation"
import "FCMPoolHealth"
import "FlowCreditMarket"

/// FCMLiquidationExt
///
/// Extension providing liquidation operations for FlowCreditMarket.Pool.
/// Manages liquidation parameters and executes liquidations on unhealthy positions.
///
access(all) contract FCMLiquidationExt {

    // ==================== EVENTS ====================

    access(all) event LiquidationExecuted(
        pid: UInt64,
        poolUUID: UInt64,
        debtType: String,
        repayAmount: UFix64,
        seizeType: String,
        seizeAmount: UFix64,
        newHF: UFix128
    )

    access(all) event LiquidationParamsUpdated(
        poolUUID: UInt64,
        targetHF: UFix128,
        warmupSec: UInt64,
        protocolFeeBps: UInt16
    )

    access(all) event LiquidationsPaused(poolUUID: UInt64)

    access(all) event LiquidationsUnpaused(poolUUID: UInt64, warmupEndsAt: UInt64)

    access(all) event LiquidationBonusUpdated(poolUUID: UInt64, tokenType: String, bonus: UFix64)

    // ==================== TOKEN STATE ATTACHMENT ====================

    /// LiquidationAttachment
    ///
    /// Attachment on TokenState storing liquidation parameters for a token.
    access(all) attachment LiquidationAttachment for FCMTokenState.TokenState {

        /// The liquidation bonus for this token (e.g., 0.05 = 5%)
        access(all) var bonus: UFix64

        /// Target health factor after liquidation
        access(all) var targetHF: UFix128

        /// Whether liquidations are paused for this token
        access(all) var paused: Bool

        /// Warmup period in seconds after unpausing
        access(all) var warmupSec: UInt64

        /// Timestamp when liquidations were last unpaused
        access(all) var lastUnpausedAt: UInt64?

        /// Protocol fee in basis points
        access(all) var protocolFeeBps: UInt16

        init(_ bonus: UFix64) {
            self.bonus = bonus
            self.targetHF = 1.05
            self.paused = false
            self.warmupSec = 300
            self.lastUnpausedAt = nil
            self.protocolFeeBps = 0
        }

        /// Get the bonus
        access(all) view fun getBonus(): UFix64 {
            return self.bonus
        }

        /// Set the bonus
        access(Mutate) fun setBonus(_ bonus: UFix64) {
            self.bonus = bonus
        }

        /// Get target health factor
        access(all) view fun getTargetHF(): UFix128 {
            return self.targetHF
        }

        /// Set target health factor
        access(Mutate) fun setTargetHF(_ targetHF: UFix128) {
            self.targetHF = targetHF
        }

        /// Is paused
        access(all) view fun isPaused(): Bool {
            return self.paused
        }

        /// Set paused
        access(Mutate) fun setPaused(_ paused: Bool) {
            self.paused = paused
        }

        /// Get warmup seconds
        access(all) view fun getWarmupSec(): UInt64 {
            return self.warmupSec
        }

        /// Set warmup seconds
        access(Mutate) fun setWarmupSec(_ warmupSec: UInt64) {
            self.warmupSec = warmupSec
        }

        /// Get last unpaused timestamp
        access(all) view fun getLastUnpausedAt(): UInt64? {
            return self.lastUnpausedAt
        }

        /// Set last unpaused timestamp
        access(Mutate) fun setLastUnpausedAt(_ time: UInt64?) {
            self.lastUnpausedAt = time
        }

        /// Get protocol fee basis points
        access(all) view fun getProtocolFeeBps(): UInt16 {
            return self.protocolFeeBps
        }

        /// Set protocol fee basis points
        access(Mutate) fun setProtocolFeeBps(_ bps: UInt16) {
            self.protocolFeeBps = bps
        }

        /// Get liquidation params view
        access(all) fun getParams(): FCMTypes.LiquidationParamsView {
            return FCMTypes.LiquidationParamsView(
                targetHF: self.targetHF,
                paused: self.paused,
                warmupSec: self.warmupSec,
                lastUnpausedAt: self.lastUnpausedAt,
                triggerHF: 1.0,
                protocolFeeBps: self.protocolFeeBps
            )
        }
    }

    // ==================== EXTENSION RESOURCE ====================

    /// LiquidationExtension
    ///
    /// Resource providing liquidation operations for a Pool.
    access(all) resource LiquidationExtension: FlowCreditMarket.IPoolExtension, FlowCreditMarket.IProtocolLiquidationProvider {

        /// Capability to access the pool
        access(self) var poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>?

        init() {
            self.poolCap = nil
        }

        /// Borrow the pool reference
        access(self) fun borrowPool(): auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool {
            return self.poolCap!.borrow() ?? panic("Pool capability invalid")
        }

        // ==================== IPoolExtension ====================

        /// Called when this extension is registered with a Pool.
        access(FCMEntitlements.EImplementation) fun onRegistered(poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>) {
            self.poolCap = poolCap
            let pool = self.borrowPool()
            // Attach LiquidationAttachment to all existing token states
            for tokenType in pool.getSupportedTokenTypes() {
                self.attachToTokenState(tokenType: tokenType)
            }
        }

        /// Called when a new token is added to the pool.
        access(FCMEntitlements.EImplementation) fun onTokenAdded(tokenType: Type) {
            self.attachToTokenState(tokenType: tokenType)
        }

        /// Liquidation extension has no balances, can always be removed
        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool {
            return true
        }

        // ==================== IProtocolLiquidationProvider ====================

        /// Returns the liquidation bonus for a given token type
        access(all) fun getLiquidationBonus(tokenType: Type): UFix64 {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let liqAttachment = tokenState[LiquidationAttachment] {
                    return liqAttachment.getBonus()
                }
            }
            return 0.0
        }

        // ==================== VIEW FUNCTIONS ====================

        /// Returns the liquidation parameters for a token type
        access(all) fun getLiquidationParams(tokenType: Type): FCMTypes.LiquidationParamsView? {
            let pool = self.borrowPool()
            if let tokenState = pool.borrowTokenState(type: tokenType) {
                if let liqAttachment = tokenState[LiquidationAttachment] {
                    return liqAttachment.getParams()
                }
            }
            return nil
        }

        // ==================== ATTACHMENT MANAGEMENT ====================

        /// Attach LiquidationAttachment to a token state
        access(FCMEntitlements.EImplementation) fun attachToTokenState(tokenType: Type) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowTokenState(type: tokenType)
            if tokenState == nil {
                return
            }
            if tokenState![LiquidationAttachment] != nil {
                return // Already attached
            }

            // Get current state, attach, and set back
            var state = pool._takeTokenState(tokenType: tokenType)!
            let attachedState = attach LiquidationAttachment(0.05) to state
            pool._setTokenState(tokenType: tokenType, state: attachedState)
        }

        /// Attach with custom bonus
        access(FCMEntitlements.EImplementation) fun attachToTokenStateWithBonus(tokenType: Type, bonus: UFix64) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowTokenState(type: tokenType)
            if tokenState == nil {
                return
            }
            if tokenState![LiquidationAttachment] != nil {
                return // Already attached
            }

            var state = pool._takeTokenState(tokenType: tokenType)!
            let attachedState = attach LiquidationAttachment(bonus) to state
            pool._setTokenState(tokenType: tokenType, state: attachedState)
        }

        // ==================== GOVERNANCE FUNCTIONS ====================

        /// Set liquidation parameters for a token
        access(FCMEntitlements.EGovernance) fun setLiquidationParams(
            tokenType: Type,
            targetHF: UFix128?,
            warmupSec: UInt64?,
            protocolFeeBps: UInt16?
        ) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let liqAttachment = tokenState[LiquidationAttachment]
                ?? panic("LiquidationAttachment not found for token type")

            if let targetHF = targetHF {
                assert(targetHF > 1.0, message: "targetHF must be > 1.0")
                liqAttachment.setTargetHF(targetHF)
            }
            if let warmupSec = warmupSec {
                liqAttachment.setWarmupSec(warmupSec)
            }
            if let protocolFeeBps = protocolFeeBps {
                liqAttachment.setProtocolFeeBps(protocolFeeBps)
            }

            emit LiquidationParamsUpdated(
                poolUUID: pool.uuid,
                targetHF: liqAttachment.getTargetHF(),
                warmupSec: liqAttachment.getWarmupSec(),
                protocolFeeBps: liqAttachment.getProtocolFeeBps()
            )
        }

        /// Pause or unpause liquidations for a token
        access(FCMEntitlements.EGovernance) fun pauseLiquidations(tokenType: Type, flag: Bool) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let liqAttachment = tokenState[LiquidationAttachment]
                ?? panic("LiquidationAttachment not found for token type")

            if flag {
                liqAttachment.setPaused(true)
                emit LiquidationsPaused(poolUUID: pool.uuid)
            } else {
                liqAttachment.setPaused(false)
                let now = UInt64(getCurrentBlock().timestamp)
                liqAttachment.setLastUnpausedAt(now)
                emit LiquidationsUnpaused(poolUUID: pool.uuid, warmupEndsAt: now + liqAttachment.getWarmupSec())
            }
        }

        /// Set liquidation bonus for a token
        access(FCMEntitlements.EGovernance) fun setTokenLiquidationBonus(tokenType: Type, bonus: UFix64) {
            pre {
                bonus >= 0.0 && bonus <= 1.0: "Liquidation bonus must be between 0 and 1"
            }

            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let liqAttachment = tokenState[LiquidationAttachment]
                ?? panic("LiquidationAttachment not found for token type")

            liqAttachment.setBonus(bonus)

            emit LiquidationBonusUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                bonus: bonus
            )
        }

        // ==================== LIQUIDATION FUNCTIONS ====================

        /// Check if liquidations are currently active for a token (not paused and past warmup)
        access(all) fun assertLiquidationsActive(tokenType: Type) {
            let pool = self.borrowPool()
            let tokenState = pool.borrowTokenState(type: tokenType)
                ?? panic("Token type not supported")
            let liqAttachment = tokenState[LiquidationAttachment]
                ?? panic("LiquidationAttachment not found")

            assert(!liqAttachment.paused, message: "Liquidations paused")

            if let lastUnpausedAt = liqAttachment.lastUnpausedAt {
                let now = UInt64(getCurrentBlock().timestamp)
                assert(
                    now >= lastUnpausedAt + liqAttachment.warmupSec,
                    message: "Liquidations in warm-up period"
                )
            }
        }

        /// Get a quote for liquidating a position
        access(all) fun quoteLiquidation(pid: UInt64, debtType: Type, seizeType: Type): FCMTypes.LiquidationQuote {
            let pool = self.borrowPool()

            assert(pool.globalLedger[debtType] != nil, message: "Invalid debt type")
            assert(pool.globalLedger[seizeType] != nil, message: "Invalid seize type")

            let view = FCMPoolHealth.buildPositionView(pool: pool as &{FCMPoolHealth.PoolHealthView}, pid: pid)

            let debtState = pool.borrowUpdatedTokenState(type: debtType)
            let seizeState = pool.borrowUpdatedTokenState(type: seizeType)
            let debtAttachment = debtState[FCMInterestRates.InterestCurveAttachment]!
            let seizeAttachment = seizeState[FCMInterestRates.InterestCurveAttachment]!

            let debtSnap = FCMTypes.TokenSnapshot(
                price: UFix128(pool.getPrice(type: debtType)),
                credit: debtAttachment.getCreditInterestIndex(),
                debit: debtAttachment.getDebitInterestIndex(),
                risk: FCMTypes.RiskParams(
                    collateralFactor: UFix128(pool.getCollateralFactor(type: debtType)),
                    borrowFactor: UFix128(pool.getBorrowFactor(type: debtType)),
                    liquidationBonus: UFix128(pool.getLiquidationBonus(type: debtType))
                )
            )

            let seizeSnap = FCMTypes.TokenSnapshot(
                price: UFix128(pool.getPrice(type: seizeType)),
                credit: seizeAttachment.getCreditInterestIndex(),
                debit: seizeAttachment.getDebitInterestIndex(),
                risk: FCMTypes.RiskParams(
                    collateralFactor: UFix128(pool.getCollateralFactor(type: seizeType)),
                    borrowFactor: UFix128(pool.getBorrowFactor(type: seizeType)),
                    liquidationBonus: UFix128(pool.getLiquidationBonus(type: seizeType))
                )
            )

            // Get target HF from seize token's liquidation attachment
            let seizeLiqAttachment = seizeState[LiquidationAttachment]
                ?? panic("LiquidationAttachment not found for seize type")

            return FCMLiquidation.calculateLiquidationQuote(
                view: view,
                debtSnap: debtSnap,
                seizeSnap: seizeSnap,
                debtType: debtType,
                seizeType: seizeType,
                targetHF: seizeLiqAttachment.targetHF
            )
        }

        /// Execute a liquidation by repaying debt and seizing collateral
        access(all) fun liquidateRepayForSeize(
            pid: UInt64,
            debtType: Type,
            maxRepayAmount: UFix64,
            seizeType: Type,
            minSeizeAmount: UFix64,
            from: @{FungibleToken.Vault}
        ): @FCMLiquidation.LiquidationResult {
            let pool = self.borrowPool()

            assert(pool.globalLedger[debtType] != nil, message: "Invalid debt type")
            assert(pool.globalLedger[seizeType] != nil, message: "Invalid seize type")

            self.assertLiquidationsActive(tokenType: seizeType)

            let quote = self.quoteLiquidation(pid: pid, debtType: debtType, seizeType: seizeType)
            assert(quote.requiredRepay > 0.0, message: "Position not liquidatable or already healthy")
            assert(maxRepayAmount >= quote.requiredRepay, message: "Insufficient max repay")
            assert(quote.seizeAmount >= minSeizeAmount, message: "Seize amount below minimum")

            assert(from.getType() == debtType, message: "Vault type mismatch for repay")
            assert(from.balance >= quote.requiredRepay, message: "Repay vault balance insufficient")

            // Deposit repayment to reserves
            let toUse <- from.withdraw(amount: quote.requiredRepay)

            // Create reserve if it doesn't exist (handles MOET which is minted, not deposited)
            pool.initReserveIfNeeded(type: debtType, emptyVault: <-toUse.createEmptyVault())

            let debtReserveRef = pool._borrowReserve(type: debtType)!
            debtReserveRef.deposit(from: <-toUse)

            // Record repayment to position (reduces debt)
            let position = pool.borrowPositionAuthorized(pid: pid)
            let debtState = pool.borrowUpdatedTokenStateAuthorized(type: debtType)
            let debtAttachment = debtState[FCMInterestRates.InterestCurveAttachment]!

            if position.balances[debtType] == nil {
                position.balances[debtType] = FCMPosition.InternalBalance(
                    direction: FCMTypes.BalanceDirection.Debit,
                    scaledBalance: 0.0
                )
            }

            let repayDelta = position.balances[debtType]!.increase(
                amount: UFix128(quote.requiredRepay),
                creditIndex: debtAttachment.getCreditInterestIndex(),
                debitIndex: debtAttachment.getDebitInterestIndex()
            )
            debtState.applyDelta(repayDelta)
            debtAttachment.updateRates(protocolFeeRate: pool.getTotalProtocolFeeRate(tokenType: debtType))

            // Record seize from position (reduces collateral)
            let seizeState = pool.borrowUpdatedTokenStateAuthorized(type: seizeType)
            let seizeAttachment = seizeState[FCMInterestRates.InterestCurveAttachment]!

            if position.balances[seizeType] == nil {
                position.balances[seizeType] = FCMPosition.InternalBalance(
                    direction: FCMTypes.BalanceDirection.Credit,
                    scaledBalance: 0.0
                )
            }

            let seizeDelta = position.balances[seizeType]!.decrease(
                amount: UFix128(quote.seizeAmount),
                creditIndex: seizeAttachment.getCreditInterestIndex(),
                debitIndex: seizeAttachment.getDebitInterestIndex()
            )
            seizeState.applyDelta(seizeDelta)
            seizeAttachment.updateRates(protocolFeeRate: pool.getTotalProtocolFeeRate(tokenType: seizeType))

            // Withdraw seized collateral from reserves
            let seizeReserveRef = pool._borrowReserve(type: seizeType)!
            let payout <- seizeReserveRef.withdraw(amount: quote.seizeAmount)

            let actualNewHF = FCMPoolHealth.positionHealth(pool: pool as &{FCMPoolHealth.PoolHealthView}, pid: pid)

            emit LiquidationExecuted(
                pid: pid,
                poolUUID: pool.uuid,
                debtType: debtType.identifier,
                repayAmount: quote.requiredRepay,
                seizeType: seizeType.identifier,
                seizeAmount: quote.seizeAmount,
                newHF: actualNewHF
            )

            return <- FCMLiquidation.createLiquidationResult(seized: <-payout, remainder: <-from)
        }
    }

    /// Create a new LiquidationExtension
    access(account) fun createExtension(): @LiquidationExtension {
        return <- create LiquidationExtension()
    }

    init() {}
}

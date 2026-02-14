import "FungibleToken"
import "DeFiActions"
import "MOET"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMTypes"

/// FCMPosition
///
/// Position resource and balance tracking for the FlowCreditMarket protocol.
/// Contains the InternalPosition resource and pure health calculation functions.
///
access(all) contract FCMPosition {

    // ==================== BALANCE DELTA ====================

    /// BalanceDelta
    ///
    /// Represents changes to credit and debit balances after an increase or decrease operation.
    /// Used by Pool to update TokenState totals.
    access(all) struct BalanceDelta {
        access(all) let creditIncrease: UFix128
        access(all) let creditDecrease: UFix128
        access(all) let debitIncrease: UFix128
        access(all) let debitDecrease: UFix128

        init(
            creditIncrease: UFix128,
            creditDecrease: UFix128,
            debitIncrease: UFix128,
            debitDecrease: UFix128
        ) {
            self.creditIncrease = creditIncrease
            self.creditDecrease = creditDecrease
            self.debitIncrease = debitIncrease
            self.debitDecrease = debitDecrease
        }
    }

    // ==================== INTERNAL BALANCE ====================

    /// InternalBalance
    ///
    /// A structure used internally to track a position's balance for a particular token.
    /// The "scaled balance" is the actual balance divided by the current interest index,
    /// so we don't need to update balances as time passes.
    access(all) struct InternalBalance {

        /// The current direction of the balance - Credit (owed to borrower) or Debit (owed to protocol)
        access(all) var direction: FCMTypes.BalanceDirection

        /// Scaled balance (true balance / interest index)
        access(all) var scaledBalance: UFix128

        init(
            direction: FCMTypes.BalanceDirection,
            scaledBalance: UFix128
        ) {
            self.direction = direction
            self.scaledBalance = scaledBalance
        }

        /// Increases the balance (deposit). Returns deltas for TokenState updates.
        /// - If Credit: increases credit balance
        /// - If Debit: decreases debit, may flip to Credit
        access(all) fun increase(
            amount: UFix128,
            creditIndex: UFix128,
            debitIndex: UFix128
        ): BalanceDelta {
            switch self.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let scaledDeposit = FlowCreditMarketMath.trueBalanceToScaledBalance(
                        amount,
                        interestIndex: creditIndex
                    )
                    self.scaledBalance = self.scaledBalance + scaledDeposit
                    return BalanceDelta(
                        creditIncrease: amount,
                        creditDecrease: 0.0,
                        debitIncrease: 0.0,
                        debitDecrease: 0.0
                    )

                case FCMTypes.BalanceDirection.Debit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        self.scaledBalance,
                        interestIndex: debitIndex
                    )

                    if trueBalance >= amount {
                        // Deposit doesn't clear debt
                        let updatedBalance = trueBalance - amount
                        self.scaledBalance = FlowCreditMarketMath.trueBalanceToScaledBalance(
                            updatedBalance,
                            interestIndex: debitIndex
                        )
                        return BalanceDelta(
                            creditIncrease: 0.0,
                            creditDecrease: 0.0,
                            debitIncrease: 0.0,
                            debitDecrease: amount
                        )
                    } else {
                        // Deposit clears debt and flips to credit
                        let creditAmount = amount - trueBalance
                        self.direction = FCMTypes.BalanceDirection.Credit
                        self.scaledBalance = FlowCreditMarketMath.trueBalanceToScaledBalance(
                            creditAmount,
                            interestIndex: creditIndex
                        )
                        return BalanceDelta(
                            creditIncrease: creditAmount,
                            creditDecrease: 0.0,
                            debitIncrease: 0.0,
                            debitDecrease: trueBalance
                        )
                    }
            }
            // Unreachable but Cadence requires return
            return BalanceDelta(creditIncrease: 0.0, creditDecrease: 0.0, debitIncrease: 0.0, debitDecrease: 0.0)
        }

        /// Decreases the balance (withdrawal). Returns deltas for TokenState updates.
        /// - If Debit: increases debit balance
        /// - If Credit: decreases credit, may flip to Debit
        access(all) fun decrease(
            amount: UFix128,
            creditIndex: UFix128,
            debitIndex: UFix128
        ): BalanceDelta {
            switch self.direction {
                case FCMTypes.BalanceDirection.Debit:
                    let scaledWithdrawal = FlowCreditMarketMath.trueBalanceToScaledBalance(
                        amount,
                        interestIndex: debitIndex
                    )
                    self.scaledBalance = self.scaledBalance + scaledWithdrawal
                    return BalanceDelta(
                        creditIncrease: 0.0,
                        creditDecrease: 0.0,
                        debitIncrease: amount,
                        debitDecrease: 0.0
                    )

                case FCMTypes.BalanceDirection.Credit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        self.scaledBalance,
                        interestIndex: creditIndex
                    )

                    if trueBalance >= amount {
                        // Withdrawal doesn't exhaust credit
                        let updatedBalance = trueBalance - amount
                        self.scaledBalance = FlowCreditMarketMath.trueBalanceToScaledBalance(
                            updatedBalance,
                            interestIndex: creditIndex
                        )
                        return BalanceDelta(
                            creditIncrease: 0.0,
                            creditDecrease: amount,
                            debitIncrease: 0.0,
                            debitDecrease: 0.0
                        )
                    } else {
                        // Withdrawal exhausts credit and flips to debit
                        let debitAmount = amount - trueBalance
                        self.direction = FCMTypes.BalanceDirection.Debit
                        self.scaledBalance = FlowCreditMarketMath.trueBalanceToScaledBalance(
                            debitAmount,
                            interestIndex: debitIndex
                        )
                        return BalanceDelta(
                            creditIncrease: 0.0,
                            creditDecrease: trueBalance,
                            debitIncrease: debitAmount,
                            debitDecrease: 0.0
                        )
                    }
            }
            // Unreachable but Cadence requires return
            return BalanceDelta(creditIncrease: 0.0, creditDecrease: 0.0, debitIncrease: 0.0, debitDecrease: 0.0)
        }

        /// Returns a view-only copy of this balance
        access(all) fun toView(): FCMTypes.InternalBalanceView {
            return FCMTypes.InternalBalanceView(
                direction: self.direction,
                scaledBalance: self.scaledBalance
            )
        }
    }

    // ==================== INTERNAL POSITION RESOURCE ====================

    /// InternalPosition
    ///
    /// An internal resource used to track deposits, withdrawals, balances, and queued deposits to an open position.
    access(all) resource InternalPosition {

        /// The position-specific target health, for auto-balancing purposes.
        access(all) var targetHealth: UFix128

        /// The position-specific minimum health threshold, below which a position is considered undercollateralized.
        access(all) var minHealth: UFix128

        /// The position-specific maximum health threshold, above which a position is considered overcollateralized.
        access(all) var maxHealth: UFix128

        /// The balances of deposited and withdrawn token types
        access(mapping FCMEntitlements.ImplementationUpdates) var balances: {Type: InternalBalance}

        /// Funds that have been deposited but must be asynchronously added to the Pool's reserves and recorded
        access(mapping FCMEntitlements.ImplementationUpdates) var queuedDeposits: @{Type: {FungibleToken.Vault}}

        /// A DeFiActions Sink that if non-nil will enable the Pool to push overflown value automatically
        access(mapping FCMEntitlements.ImplementationUpdates) var drawDownSink: {DeFiActions.Sink}?

        /// A DeFiActions Source that if non-nil will enable the Pool to pull underflown value automatically
        access(mapping FCMEntitlements.ImplementationUpdates) var topUpSource: {DeFiActions.Source}?

        init() {
            self.balances = {}
            self.queuedDeposits <- {}
            self.targetHealth = 1.3
            self.minHealth = 1.1
            self.maxHealth = 1.5
            self.drawDownSink = nil
            self.topUpSource = nil
        }

        /// Sets the Position's target health
        access(all) fun setTargetHealth(_ value: UFix128) {
            self.targetHealth = value
        }

        /// Sets the Position's minimum health
        access(all) fun setMinHealth(_ value: UFix128) {
            self.minHealth = value
        }

        /// Sets the Position's maximum health
        access(all) fun setMaxHealth(_ value: UFix128) {
            self.maxHealth = value
        }

        /// Returns a value-copy of `balances` suitable for constructing a `PositionView`.
        access(all) view fun copyBalances(): {Type: InternalBalance} {
            return self.balances
        }

        /// Returns a view-only copy of balances
        access(all) fun copyBalancesAsViews(): {Type: FCMTypes.InternalBalanceView} {
            var views: {Type: FCMTypes.InternalBalanceView} = {}
            for tokenType in self.balances.keys {
                views[tokenType] = self.balances[tokenType]!.toView()
            }
            return views
        }

        /// Sets the InternalPosition's drawDownSink.
        access(FCMEntitlements.EPosition) fun setDrawDownSink(_ sink: {DeFiActions.Sink}?) {
            pre {
                sink == nil || sink!.getSinkType() == Type<@MOET.Vault>():
                    "Invalid Sink provided - Sink must accept MOET"
            }
            self.drawDownSink = sink
        }

        /// Sets the InternalPosition's topUpSource.
        access(FCMEntitlements.EPosition) fun setTopUpSource(_ source: {DeFiActions.Source}?) {
            self.topUpSource = source
        }
    }

    // ==================== PURE HEALTH CALCULATION FUNCTIONS ====================

    /// Computes health = totalEffectiveCollateral / totalEffectiveDebt (infinite when debt == 0)
    access(all) view fun healthComputation(effectiveCollateral: UFix128, effectiveDebt: UFix128): UFix128 {
        if effectiveDebt == 0.0 {
            return UFix128.max
        }

        if effectiveCollateral == 0.0 {
            return 0.0
        }

        if (effectiveDebt / effectiveCollateral) == 0.0 {
            return UFix128.max
        }

        return effectiveCollateral / effectiveDebt
    }

    /// Computes effective collateral value for a credit balance
    access(all) view fun effectiveCollateral(credit: UFix128, snap: FCMTypes.TokenSnapshot): UFix128 {
        return (credit * snap.price) * snap.risk.collateralFactor
    }

    /// Computes effective debt value for a debit balance
    access(all) view fun effectiveDebt(debit: UFix128, snap: FCMTypes.TokenSnapshot): UFix128 {
        return (debit * snap.price) / snap.risk.borrowFactor
    }

    /// Computes health factor from a PositionView
    access(all) view fun healthFactor(view: FCMTypes.PositionView): UFix128 {
        var effectiveCollateralTotal: UFix128 = 0.0
        var effectiveDebtTotal: UFix128 = 0.0

        for tokenType in view.balances.keys {
            let balance = view.balances[tokenType]!
            let snap = view.snapshots[tokenType]!

            switch balance.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: snap.creditIndex
                    )
                    effectiveCollateralTotal = effectiveCollateralTotal
                        + FCMPosition.effectiveCollateral(credit: trueBalance, snap: snap)

                case FCMTypes.BalanceDirection.Debit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: snap.debitIndex
                    )
                    effectiveDebtTotal = effectiveDebtTotal
                        + FCMPosition.effectiveDebt(debit: trueBalance, snap: snap)
            }
        }

        return FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateralTotal,
            effectiveDebt: effectiveDebtTotal
        )
    }

    /// Amount of `withdrawSnap` token that can be withdrawn while staying >= targetHealth
    access(all) view fun maxWithdraw(
        view: FCMTypes.PositionView,
        withdrawSnap: FCMTypes.TokenSnapshot,
        withdrawBal: FCMTypes.InternalBalanceView?,
        targetHealth: UFix128
    ): UFix128 {
        let preHealth = FCMPosition.healthFactor(view: view)
        if preHealth <= targetHealth {
            return 0.0
        }

        var effectiveCollateralTotal: UFix128 = 0.0
        var effectiveDebtTotal: UFix128 = 0.0

        for tokenType in view.balances.keys {
            let balance = view.balances[tokenType]!
            let snap = view.snapshots[tokenType]!

            switch balance.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: snap.creditIndex
                    )
                    effectiveCollateralTotal = effectiveCollateralTotal
                        + FCMPosition.effectiveCollateral(credit: trueBalance, snap: snap)

                case FCMTypes.BalanceDirection.Debit:
                    let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: snap.debitIndex
                    )
                    effectiveDebtTotal = effectiveDebtTotal
                        + FCMPosition.effectiveDebt(debit: trueBalance, snap: snap)
            }
        }

        let collateralFactor = withdrawSnap.risk.collateralFactor
        let borrowFactor = withdrawSnap.risk.borrowFactor

        if withdrawBal == nil || withdrawBal!.direction == FCMTypes.BalanceDirection.Debit {
            // withdrawing increases debt
            let numerator = effectiveCollateralTotal
            let denominatorTarget = numerator / targetHealth
            let deltaDebt = denominatorTarget > effectiveDebtTotal
                ? denominatorTarget - effectiveDebtTotal
                : 0.0 as UFix128
            return (deltaDebt * borrowFactor) / withdrawSnap.price
        } else {
            // withdrawing reduces collateral
            let trueBalance = FlowCreditMarketMath.scaledBalanceToTrueBalance(
                withdrawBal!.scaledBalance,
                interestIndex: withdrawSnap.creditIndex
            )
            let maxPossible = trueBalance
            let requiredCollateral = effectiveDebtTotal * targetHealth
            if effectiveCollateralTotal <= requiredCollateral {
                return 0.0
            }
            let deltaCollateralEffective = effectiveCollateralTotal - requiredCollateral
            let deltaTokens = (deltaCollateralEffective / collateralFactor) / withdrawSnap.price
            return deltaTokens > maxPossible ? maxPossible : deltaTokens
        }
    }

    /// Factory function to create a new InternalPosition
    access(account) fun createInternalPosition(): @InternalPosition {
        return <- create InternalPosition()
    }
}

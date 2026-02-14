import "FungibleToken"
import "DeFiActions"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMTypes"
import "FCMInterestRates"
import "FCMTokenState"
import "FCMPosition"

/// FCMPoolHealth
///
/// Health calculation utilities for FlowCreditMarket pools.
/// Contains pure functions for position health, funds calculations, and balance sheets.
///
access(all) contract FCMPoolHealth {

    // ==================== POOL HEALTH VIEW INTERFACE ====================

    /// Interface that Pool must implement to work with health calculations
    access(all) resource interface PoolHealthView {
        access(all) fun getPosition(pid: UInt64): &FCMPosition.InternalPosition
        access(all) fun borrowUpdatedTokenState(type: Type): &FCMTokenState.TokenState
        access(all) fun getPrice(type: Type): UFix64
        access(all) fun getCollateralFactor(type: Type): UFix64
        access(all) fun getBorrowFactor(type: Type): UFix64
        access(all) fun getLiquidationBonus(type: Type): UFix64
        access(all) view fun getDefaultToken(): Type
    }

    // ==================== HEALTH VIEW FUNCTIONS ====================

    /// Calculate the health factor of a position
    access(all) fun positionHealth(
        pool: &{PoolHealthView},
        pid: UInt64
    ): UFix128 {
        let position = pool.getPosition(pid: pid)

        var effectiveCollateral: UFix128 = 0.0
        var effectiveDebt: UFix128 = 0.0

        for type in position.balances.keys {
            let balance = position.balances[type]!
            let tokenState = pool.borrowUpdatedTokenState(type: type)

            let collateralFactor = UFix128(pool.getCollateralFactor(type: type))
            let borrowFactor = UFix128(pool.getBorrowFactor(type: type))
            let price = UFix128(pool.getPrice(type: type))

            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
            switch balance.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let trueBalance = FCMInterestRates.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: interestAttachment.getCreditInterestIndex()
                    )
                    let value = price * trueBalance
                    effectiveCollateral = effectiveCollateral + (value * collateralFactor)

                case FCMTypes.BalanceDirection.Debit:
                    let trueBalance = FCMInterestRates.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: interestAttachment.getDebitInterestIndex()
                    )
                    let value = price * trueBalance
                    effectiveDebt = effectiveDebt + (value / borrowFactor)
            }
        }

        return FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateral,
            effectiveDebt: effectiveDebt
        )
    }

    /// Get the available balance that can be withdrawn while maintaining min health
    access(all) fun availableBalance(
        pool: &{PoolHealthView},
        pid: UInt64,
        type: Type,
        pullFromTopUpSource: Bool
    ): UFix64 {
        let position = pool.getPosition(pid: pid)

        if pullFromTopUpSource {
            if let topUpSource = position.topUpSource {
                let sourceType = topUpSource.getSourceType()
                let sourceAmount = topUpSource.minimumAvailable()

                return FCMPoolHealth.fundsAvailableAboveTargetHealthAfterDepositing(
                    pool: pool,
                    pid: pid,
                    withdrawType: type,
                    targetHealth: position.minHealth,
                    depositType: sourceType,
                    depositAmount: sourceAmount
                )
            }
        }

        let view = FCMPoolHealth.buildPositionView(pool: pool, pid: pid)

        let tokenState = pool.borrowUpdatedTokenState(type: type)
        let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
        let snap = FCMTypes.TokenSnapshot(
            price: UFix128(pool.getPrice(type: type)),
            credit: interestAttachment.getCreditInterestIndex(),
            debit: interestAttachment.getDebitInterestIndex(),
            risk: FCMTypes.RiskParams(
                collateralFactor: UFix128(pool.getCollateralFactor(type: type)),
                borrowFactor: UFix128(pool.getBorrowFactor(type: type)),
                liquidationBonus: UFix128(pool.getLiquidationBonus(type: type))
            )
        )

        let withdrawBal = view.balances[type]
        let uintMax = FCMPosition.maxWithdraw(
            view: view,
            withdrawSnap: snap,
            withdrawBal: withdrawBal,
            targetHealth: view.minHealth
        )
        return FlowCreditMarketMath.toUFix64Round(uintMax)
    }

    /// Get detailed position information
    access(all) fun getPositionDetails(
        pool: &{PoolHealthView},
        pid: UInt64
    ): FCMTypes.PositionDetails {
        let position = pool.getPosition(pid: pid)
        let balances: [FCMTypes.PositionBalance] = []

        for type in position.balances.keys {
            let balance = position.balances[type]!
            let tokenState = pool.borrowUpdatedTokenState(type: type)
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
            let trueBalance = FCMInterestRates.scaledBalanceToTrueBalance(
                balance.scaledBalance,
                interestIndex: balance.direction == FCMTypes.BalanceDirection.Credit
                    ? interestAttachment.getCreditInterestIndex()
                    : interestAttachment.getDebitInterestIndex()
            )

            balances.append(FCMTypes.PositionBalance(
                vaultType: type,
                direction: balance.direction,
                balance: FlowCreditMarketMath.toUFix64Round(trueBalance)
            ))
        }

        let health = FCMPoolHealth.positionHealth(pool: pool, pid: pid)
        let defaultTokenAvailable = FCMPoolHealth.availableBalance(
            pool: pool,
            pid: pid,
            type: pool.getDefaultToken(),
            pullFromTopUpSource: false
        )

        return FCMTypes.PositionDetails(
            balances: balances,
            poolDefaultToken: pool.getDefaultToken(),
            defaultTokenAvailableBalance: defaultTokenAvailable,
            health: health
        )
    }

    /// Build a view of the position for calculations
    access(all) fun buildPositionView(
        pool: &{PoolHealthView},
        pid: UInt64
    ): FCMTypes.PositionView {
        let position = pool.getPosition(pid: pid)
        let snaps: {Type: FCMTypes.TokenSnapshot} = {}
        let balancesCopy = position.copyBalancesAsViews()

        for t in position.balances.keys {
            let tokenState = pool.borrowUpdatedTokenState(type: t)
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
            snaps[t] = FCMTypes.TokenSnapshot(
                price: UFix128(pool.getPrice(type: t)),
                credit: interestAttachment.getCreditInterestIndex(),
                debit: interestAttachment.getDebitInterestIndex(),
                risk: FCMTypes.RiskParams(
                    collateralFactor: UFix128(pool.getCollateralFactor(type: t)),
                    borrowFactor: UFix128(pool.getBorrowFactor(type: t)),
                    liquidationBonus: UFix128(pool.getLiquidationBonus(type: t))
                )
            )
        }

        return FCMTypes.PositionView(
            balances: balancesCopy,
            snapshots: snaps,
            defaultToken: pool.getDefaultToken(),
            min: position.minHealth,
            max: position.maxHealth
        )
    }

    // ==================== FUNDS REQUIRED/AVAILABLE CALCULATIONS ====================

    /// Calculate funds required to reach target health
    access(all) fun fundsRequiredForTargetHealth(
        pool: &{PoolHealthView},
        pid: UInt64,
        type: Type,
        targetHealth: UFix128
    ): UFix64 {
        return FCMPoolHealth.fundsRequiredForTargetHealthAfterWithdrawing(
            pool: pool,
            pid: pid,
            depositType: type,
            targetHealth: targetHealth,
            withdrawType: pool.getDefaultToken(),
            withdrawAmount: 0.0
        )
    }

    /// Calculate funds required to reach target health after a withdrawal
    access(all) fun fundsRequiredForTargetHealthAfterWithdrawing(
        pool: &{PoolHealthView},
        pid: UInt64,
        depositType: Type,
        targetHealth: UFix128,
        withdrawType: Type,
        withdrawAmount: UFix64
    ): UFix64 {
        let balanceSheet = FCMPoolHealth.getUpdatedBalanceSheet(pool: pool, pid: pid)
        let position = pool.getPosition(pid: pid)

        let adjusted = FCMPoolHealth.computeAdjustedBalancesAfterWithdrawal(
            pool: pool,
            balanceSheet: balanceSheet,
            position: position,
            withdrawType: withdrawType,
            withdrawAmount: withdrawAmount
        )

        return FCMPoolHealth.computeRequiredDepositForHealth(
            pool: pool,
            position: position,
            depositType: depositType,
            withdrawType: withdrawType,
            effectiveCollateral: adjusted.effectiveCollateral,
            effectiveDebt: adjusted.effectiveDebt,
            targetHealth: targetHealth
        )
    }

    /// Calculate funds available above target health
    access(all) fun fundsAvailableAboveTargetHealth(
        pool: &{PoolHealthView},
        pid: UInt64,
        type: Type,
        targetHealth: UFix128
    ): UFix64 {
        return FCMPoolHealth.fundsAvailableAboveTargetHealthAfterDepositing(
            pool: pool,
            pid: pid,
            withdrawType: type,
            targetHealth: targetHealth,
            depositType: pool.getDefaultToken(),
            depositAmount: 0.0
        )
    }

    /// Calculate funds available above target health after a deposit
    access(all) fun fundsAvailableAboveTargetHealthAfterDepositing(
        pool: &{PoolHealthView},
        pid: UInt64,
        withdrawType: Type,
        targetHealth: UFix128,
        depositType: Type,
        depositAmount: UFix64
    ): UFix64 {
        if depositType == withdrawType && depositAmount > 0.0 {
            let fundsAvailable = FCMPoolHealth.fundsAvailableAboveTargetHealth(
                pool: pool,
                pid: pid,
                type: withdrawType,
                targetHealth: targetHealth
            )
            return fundsAvailable + depositAmount
        }

        let balanceSheet = FCMPoolHealth.getUpdatedBalanceSheet(pool: pool, pid: pid)
        let position = pool.getPosition(pid: pid)

        let adjusted = FCMPoolHealth.computeAdjustedBalancesAfterDeposit(
            pool: pool,
            balanceSheet: balanceSheet,
            position: position,
            depositType: depositType,
            depositAmount: depositAmount
        )

        return FCMPoolHealth.computeAvailableWithdrawal(
            pool: pool,
            position: position,
            withdrawType: withdrawType,
            effectiveCollateral: adjusted.effectiveCollateral,
            effectiveDebt: adjusted.effectiveDebt,
            targetHealth: targetHealth
        )
    }

    /// Calculate health after a deposit
    access(all) fun healthAfterDeposit(
        pool: &{PoolHealthView},
        pid: UInt64,
        type: Type,
        amount: UFix64
    ): UFix128 {
        let balanceSheet = FCMPoolHealth.getUpdatedBalanceSheet(pool: pool, pid: pid)
        let position = pool.getPosition(pid: pid)
        let tokenState = pool.borrowUpdatedTokenState(type: type)

        var effectiveCollateralIncrease: UFix128 = 0.0
        var effectiveDebtDecrease: UFix128 = 0.0

        let amountU = UFix128(amount)
        let price = UFix128(pool.getPrice(type: type))
        let collateralFactor = UFix128(pool.getCollateralFactor(type: type))
        let borrowFactor = UFix128(pool.getBorrowFactor(type: type))
        let balance = position.balances[type]
        let direction = balance?.direction ?? FCMTypes.BalanceDirection.Credit
        let scaledBalance = balance?.scaledBalance ?? 0.0

        let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
        switch direction {
            case FCMTypes.BalanceDirection.Credit:
                effectiveCollateralIncrease = (amountU * price) * collateralFactor

            case FCMTypes.BalanceDirection.Debit:
                let trueDebt = FCMInterestRates.scaledBalanceToTrueBalance(
                    scaledBalance,
                    interestIndex: interestAttachment.getDebitInterestIndex()
                )

                if trueDebt >= amountU {
                    effectiveDebtDecrease = (amountU * price) / borrowFactor
                } else {
                    effectiveDebtDecrease = (trueDebt * price) / borrowFactor
                    effectiveCollateralIncrease = (amountU - trueDebt) * price * collateralFactor
                }
        }

        return FCMPosition.healthComputation(
            effectiveCollateral: balanceSheet.effectiveCollateral + effectiveCollateralIncrease,
            effectiveDebt: balanceSheet.effectiveDebt - effectiveDebtDecrease
        )
    }

    /// Calculate health after a withdrawal
    access(all) fun healthAfterWithdrawal(
        pool: &{PoolHealthView},
        pid: UInt64,
        type: Type,
        amount: UFix64
    ): UFix128 {
        let balanceSheet = FCMPoolHealth.getUpdatedBalanceSheet(pool: pool, pid: pid)
        let position = pool.getPosition(pid: pid)
        let tokenState = pool.borrowUpdatedTokenState(type: type)
        let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!

        var effectiveCollateralDecrease: UFix128 = 0.0
        var effectiveDebtIncrease: UFix128 = 0.0

        let amountU = UFix128(amount)
        let price = UFix128(pool.getPrice(type: type))
        let collateralFactor = UFix128(pool.getCollateralFactor(type: type))
        let borrowFactor = UFix128(pool.getBorrowFactor(type: type))
        let balance = position.balances[type]
        let direction = balance?.direction ?? FCMTypes.BalanceDirection.Debit
        let scaledBalance = balance?.scaledBalance ?? 0.0

        switch direction {
            case FCMTypes.BalanceDirection.Debit:
                effectiveDebtIncrease = (amountU * price) / borrowFactor

            case FCMTypes.BalanceDirection.Credit:
                let trueCredit = FCMInterestRates.scaledBalanceToTrueBalance(
                    scaledBalance,
                    interestIndex: interestAttachment.getCreditInterestIndex()
                )

                if trueCredit >= amountU {
                    effectiveCollateralDecrease = (amountU * price) * collateralFactor
                } else {
                    effectiveDebtIncrease = ((amountU - trueCredit) * price) / borrowFactor
                    effectiveCollateralDecrease = (trueCredit * price) * collateralFactor
                }
        }

        return FCMPosition.healthComputation(
            effectiveCollateral: balanceSheet.effectiveCollateral - effectiveCollateralDecrease,
            effectiveDebt: balanceSheet.effectiveDebt + effectiveDebtIncrease
        )
    }

    // ==================== INTERNAL HELPER METHODS ====================

    /// Get updated balance sheet for a position
    access(all) fun getUpdatedBalanceSheet(
        pool: &{PoolHealthView},
        pid: UInt64
    ): FCMTypes.BalanceSheet {
        let position = pool.getPosition(pid: pid)

        var effectiveCollateral: UFix128 = 0.0
        var effectiveDebt: UFix128 = 0.0

        for type in position.balances.keys {
            let balance = position.balances[type]!
            let tokenState = pool.borrowUpdatedTokenState(type: type)
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!

            switch balance.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let trueBalance = FCMInterestRates.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: interestAttachment.getCreditInterestIndex()
                    )

                    let convertedPrice = UFix128(pool.getPrice(type: type))
                    let value = convertedPrice * trueBalance

                    let convertedCollateralFactor = UFix128(pool.getCollateralFactor(type: type))
                    effectiveCollateral = effectiveCollateral + (value * convertedCollateralFactor)

                case FCMTypes.BalanceDirection.Debit:
                    let trueBalance = FCMInterestRates.scaledBalanceToTrueBalance(
                        balance.scaledBalance,
                        interestIndex: interestAttachment.getDebitInterestIndex()
                    )

                    let convertedPrice = UFix128(pool.getPrice(type: type))
                    let value = convertedPrice * trueBalance

                    let convertedBorrowFactor = UFix128(pool.getBorrowFactor(type: type))
                    effectiveDebt = effectiveDebt + (value / convertedBorrowFactor)
            }
        }

        let health = FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateral,
            effectiveDebt: effectiveDebt
        )

        return FCMTypes.BalanceSheet(
            effectiveCollateral: effectiveCollateral,
            effectiveDebt: effectiveDebt,
            health: health
        )
    }

    /// Compute adjusted balances after a withdrawal
    access(all) fun computeAdjustedBalancesAfterWithdrawal(
        pool: &{PoolHealthView},
        balanceSheet: FCMTypes.BalanceSheet,
        position: &FCMPosition.InternalPosition,
        withdrawType: Type,
        withdrawAmount: UFix64
    ): FCMTypes.BalanceSheet {
        var effectiveCollateralAfterWithdrawal = balanceSheet.effectiveCollateral
        var effectiveDebtAfterWithdrawal = balanceSheet.effectiveDebt

        if withdrawAmount == 0.0 {
            return FCMTypes.BalanceSheet(
                effectiveCollateral: effectiveCollateralAfterWithdrawal,
                effectiveDebt: effectiveDebtAfterWithdrawal,
                health: balanceSheet.health
            )
        }

        let withdrawAmountU = UFix128(withdrawAmount)
        let withdrawPrice2 = UFix128(pool.getPrice(type: withdrawType))
        let withdrawBorrowFactor2 = UFix128(pool.getBorrowFactor(type: withdrawType))
        let balance = position.balances[withdrawType]
        let direction = balance?.direction ?? FCMTypes.BalanceDirection.Debit
        let scaledBalance = balance?.scaledBalance ?? 0.0

        switch direction {
            case FCMTypes.BalanceDirection.Debit:
                effectiveDebtAfterWithdrawal = balanceSheet.effectiveDebt +
                    (withdrawAmountU * withdrawPrice2) / withdrawBorrowFactor2

            case FCMTypes.BalanceDirection.Credit:
                let withdrawTokenState = pool.borrowUpdatedTokenState(type: withdrawType)
                let withdrawInterestAttachment = withdrawTokenState[FCMInterestRates.InterestCurveAttachment]!
                let trueCollateral = FCMInterestRates.scaledBalanceToTrueBalance(
                    scaledBalance,
                    interestIndex: withdrawInterestAttachment.getCreditInterestIndex()
                )
                let collateralFactor = UFix128(pool.getCollateralFactor(type: withdrawType))

                if trueCollateral >= withdrawAmountU {
                    effectiveCollateralAfterWithdrawal = balanceSheet.effectiveCollateral -
                        (withdrawAmountU * withdrawPrice2) * collateralFactor
                } else {
                    effectiveDebtAfterWithdrawal = balanceSheet.effectiveDebt +
                        ((withdrawAmountU - trueCollateral) * withdrawPrice2) / withdrawBorrowFactor2
                    effectiveCollateralAfterWithdrawal = balanceSheet.effectiveCollateral -
                        (trueCollateral * withdrawPrice2) * collateralFactor
                }
        }

        let health = FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateralAfterWithdrawal,
            effectiveDebt: effectiveDebtAfterWithdrawal
        )

        return FCMTypes.BalanceSheet(
            effectiveCollateral: effectiveCollateralAfterWithdrawal,
            effectiveDebt: effectiveDebtAfterWithdrawal,
            health: health
        )
    }

    /// Compute adjusted balances after a deposit
    access(all) fun computeAdjustedBalancesAfterDeposit(
        pool: &{PoolHealthView},
        balanceSheet: FCMTypes.BalanceSheet,
        position: &FCMPosition.InternalPosition,
        depositType: Type,
        depositAmount: UFix64
    ): FCMTypes.BalanceSheet {
        var effectiveCollateralAfterDeposit = balanceSheet.effectiveCollateral
        var effectiveDebtAfterDeposit = balanceSheet.effectiveDebt

        if depositAmount == 0.0 {
            return FCMTypes.BalanceSheet(
                effectiveCollateral: effectiveCollateralAfterDeposit,
                effectiveDebt: effectiveDebtAfterDeposit,
                health: balanceSheet.health
            )
        }

        let depositAmountCasted = UFix128(depositAmount)
        let depositPriceCasted = UFix128(pool.getPrice(type: depositType))
        let depositBorrowFactorCasted = UFix128(pool.getBorrowFactor(type: depositType))
        let depositCollateralFactorCasted = UFix128(pool.getCollateralFactor(type: depositType))
        let balance = position.balances[depositType]
        let direction = balance?.direction ?? FCMTypes.BalanceDirection.Credit
        let scaledBalance = balance?.scaledBalance ?? 0.0

        switch direction {
            case FCMTypes.BalanceDirection.Credit:
                effectiveCollateralAfterDeposit = balanceSheet.effectiveCollateral +
                    (depositAmountCasted * depositPriceCasted) * depositCollateralFactorCasted

            case FCMTypes.BalanceDirection.Debit:
                let depositTokenState = pool.borrowUpdatedTokenState(type: depositType)
                let depositInterestAttachment = depositTokenState[FCMInterestRates.InterestCurveAttachment]!
                let trueDebt = FCMInterestRates.scaledBalanceToTrueBalance(
                    scaledBalance,
                    interestIndex: depositInterestAttachment.getDebitInterestIndex()
                )

                if trueDebt >= depositAmountCasted {
                    effectiveDebtAfterDeposit = balanceSheet.effectiveDebt -
                        (depositAmountCasted * depositPriceCasted) / depositBorrowFactorCasted
                } else {
                    effectiveDebtAfterDeposit = balanceSheet.effectiveDebt -
                        (trueDebt * depositPriceCasted) / depositBorrowFactorCasted
                    effectiveCollateralAfterDeposit = balanceSheet.effectiveCollateral +
                        (depositAmountCasted - trueDebt) * depositPriceCasted * depositCollateralFactorCasted
                }
        }

        let health = FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateralAfterDeposit,
            effectiveDebt: effectiveDebtAfterDeposit
        )

        return FCMTypes.BalanceSheet(
            effectiveCollateral: effectiveCollateralAfterDeposit,
            effectiveDebt: effectiveDebtAfterDeposit,
            health: health
        )
    }

    /// Compute required deposit for target health
    access(all) fun computeRequiredDepositForHealth(
        pool: &{PoolHealthView},
        position: &FCMPosition.InternalPosition,
        depositType: Type,
        withdrawType: Type,
        effectiveCollateral: UFix128,
        effectiveDebt: UFix128,
        targetHealth: UFix128
    ): UFix64 {
        var healthAfterWithdrawal = FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateral,
            effectiveDebt: effectiveDebt
        )

        if healthAfterWithdrawal >= targetHealth {
            return 0.0
        }

        var debtTokenCount: UFix128 = 0.0
        var effectiveDebtAfterWithdrawal = effectiveDebt
        let depositPrice = UFix128(pool.getPrice(type: depositType))
        let depositBorrowFactor = UFix128(pool.getBorrowFactor(type: depositType))
        let maybeBalance = position.balances[depositType]

        if maybeBalance?.direction == FCMTypes.BalanceDirection.Debit {
            let depositTokenState = pool.borrowUpdatedTokenState(type: depositType)
            let depositInterestAttachment = depositTokenState[FCMInterestRates.InterestCurveAttachment]!
            let debtBalance = maybeBalance!.scaledBalance
            let trueDebtTokenCount = FCMInterestRates.scaledBalanceToTrueBalance(
                debtBalance,
                interestIndex: depositInterestAttachment.getDebitInterestIndex()
            )
            let debtEffectiveValue = (depositPrice * trueDebtTokenCount) / depositBorrowFactor

            var effectiveDebtAfterPayment: UFix128 = 0.0
            if debtEffectiveValue <= effectiveDebtAfterWithdrawal {
                effectiveDebtAfterPayment = effectiveDebtAfterWithdrawal - debtEffectiveValue
            }

            let potentialHealth = FCMPosition.healthComputation(
                effectiveCollateral: effectiveCollateral,
                effectiveDebt: effectiveDebtAfterPayment
            )

            if potentialHealth >= targetHealth {
                let healthChange = targetHealth - healthAfterWithdrawal
                let requiredEffectiveDebt = effectiveDebtAfterWithdrawal -
                    (effectiveCollateral / targetHealth)
                let paybackAmount = (requiredEffectiveDebt * depositBorrowFactor) / depositPrice
                return FlowCreditMarketMath.toUFix64RoundUp(paybackAmount)
            } else {
                debtTokenCount = trueDebtTokenCount
                if debtEffectiveValue <= effectiveDebtAfterWithdrawal {
                    effectiveDebtAfterWithdrawal = effectiveDebtAfterWithdrawal - debtEffectiveValue
                } else {
                    effectiveDebtAfterWithdrawal = 0.0
                }
                healthAfterWithdrawal = potentialHealth
            }
        }

        let healthChangeU = targetHealth - healthAfterWithdrawal
        let depositCollateralFactor = UFix128(pool.getCollateralFactor(type: depositType))
        let requiredEffectiveCollateral = (healthChangeU * effectiveDebtAfterWithdrawal) / depositCollateralFactor
        let collateralTokenCount = requiredEffectiveCollateral / depositPrice

        return FlowCreditMarketMath.toUFix64Round(collateralTokenCount + debtTokenCount)
    }

    /// Compute available withdrawal amount
    access(all) fun computeAvailableWithdrawal(
        pool: &{PoolHealthView},
        position: &FCMPosition.InternalPosition,
        withdrawType: Type,
        effectiveCollateral: UFix128,
        effectiveDebt: UFix128,
        targetHealth: UFix128
    ): UFix64 {
        var effectiveCollateralAfterDeposit = effectiveCollateral

        let healthAfterDeposit = FCMPosition.healthComputation(
            effectiveCollateral: effectiveCollateralAfterDeposit,
            effectiveDebt: effectiveDebt
        )

        if healthAfterDeposit <= targetHealth {
            return 0.0
        }

        var collateralTokenCount: UFix128 = 0.0

        let withdrawPrice = UFix128(pool.getPrice(type: withdrawType))
        let withdrawCollateralFactor = UFix128(pool.getCollateralFactor(type: withdrawType))
        let withdrawBorrowFactor = UFix128(pool.getBorrowFactor(type: withdrawType))

        let maybeBalance = position.balances[withdrawType]
        if maybeBalance?.direction == FCMTypes.BalanceDirection.Credit {
            let withdrawTokenState = pool.borrowUpdatedTokenState(type: withdrawType)
            let withdrawInterestAttachment = withdrawTokenState[FCMInterestRates.InterestCurveAttachment]!
            let creditBalance = maybeBalance!.scaledBalance
            let trueCredit = FCMInterestRates.scaledBalanceToTrueBalance(
                creditBalance,
                interestIndex: withdrawInterestAttachment.getCreditInterestIndex()
            )
            let collateralEffectiveValue = (withdrawPrice * trueCredit) * withdrawCollateralFactor

            let potentialHealth = FCMPosition.healthComputation(
                effectiveCollateral: effectiveCollateralAfterDeposit - collateralEffectiveValue,
                effectiveDebt: effectiveDebt
            )

            if potentialHealth <= targetHealth {
                let availableEffectiveValue = effectiveCollateralAfterDeposit - (targetHealth * effectiveDebt)
                let availableTokenCount = (availableEffectiveValue / withdrawCollateralFactor) / withdrawPrice
                return FlowCreditMarketMath.toUFix64RoundDown(availableTokenCount)
            } else {
                collateralTokenCount = trueCredit
                effectiveCollateralAfterDeposit = effectiveCollateralAfterDeposit - collateralEffectiveValue

                let availableDebtIncrease = (effectiveCollateralAfterDeposit / targetHealth) - effectiveDebt
                let availableTokens = (availableDebtIncrease * withdrawBorrowFactor) / withdrawPrice
                return FlowCreditMarketMath.toUFix64RoundDown(availableTokens + collateralTokenCount)
            }
        }

        let availableDebtIncrease = (effectiveCollateralAfterDeposit / targetHealth) - effectiveDebt
        let availableTokens = (availableDebtIncrease * withdrawBorrowFactor) / withdrawPrice
        return FlowCreditMarketMath.toUFix64RoundDown(availableTokens + collateralTokenCount)
    }
}

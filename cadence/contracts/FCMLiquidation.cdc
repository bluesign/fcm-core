import "FungibleToken"
import "Burner"
import "FlowCreditMarketMath"

import "FCMTypes"
import "FCMInterestRates"
import "FCMPosition"

/// FCMLiquidation
///
/// Liquidation quoting and execution logic for the FlowCreditMarket protocol.
/// Contains the LiquidationResult resource and liquidation calculation functions.
///
access(all) contract FCMLiquidation {

    // ==================== LIQUIDATION RESULT RESOURCE ====================

    /// LiquidationResult
    ///
    /// Resource returned from liquidation operations containing seized collateral and any remainder.
    access(all) resource LiquidationResult: Burner.Burnable {
        access(all) var seized: @{FungibleToken.Vault}?
        access(all) var remainder: @{FungibleToken.Vault}?

        init(
            seized: @{FungibleToken.Vault},
            remainder: @{FungibleToken.Vault}
        ) {
            self.seized <- seized
            self.remainder <- remainder
        }

        access(all) fun takeSeized(): @{FungibleToken.Vault} {
            let s <- self.seized <- nil
            return <- s!
        }

        access(all) fun takeRemainder(): @{FungibleToken.Vault} {
            let r <- self.remainder <- nil
            return <- r!
        }

        access(contract) fun burnCallback() {
            let s <- self.seized <- nil
            let r <- self.remainder <- nil
            if s != nil {
                Burner.burn(<-s)
            } else {
                destroy s
            }
            if r != nil {
                Burner.burn(<-r)
            } else {
                destroy r
            }
        }
    }

    // ==================== LIQUIDATION QUOTE CALCULATION ====================

    /// Calculates liquidation quote to bring position HF to target
    /// Returns the required repay amount, seize amount, and projected new HF
    access(all) fun calculateLiquidationQuote(
        view: FCMTypes.PositionView,
        debtSnap: FCMTypes.TokenSnapshot,
        seizeSnap: FCMTypes.TokenSnapshot,
        debtType: Type,
        seizeType: Type,
        targetHF: UFix128
    ): FCMTypes.LiquidationQuote {
        let health = FCMPosition.healthFactor(view: view)

        if health >= 1.0 {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: health
            )
        }

        // Recompute effective totals and capture available true collateral for seizeType
        var effColl: UFix128 = 0.0
        var effDebt: UFix128 = 0.0
        var trueCollateralSeize: UFix128 = 0.0
        var trueDebt: UFix128 = 0.0

        for t in view.balances.keys {
            let b = view.balances[t]!
            let snap = view.snapshots[t]!

            switch b.direction {
                case FCMTypes.BalanceDirection.Credit:
                    let trueBal = FCMInterestRates.scaledBalanceToTrueBalance(
                        b.scaledBalance,
                        interestIndex: snap.creditIndex
                    )
                    if t == seizeType {
                        trueCollateralSeize = trueBal
                    }
                    effColl = effColl + FCMPosition.effectiveCollateral(credit: trueBal, snap: snap)

                case FCMTypes.BalanceDirection.Debit:
                    let trueBal = FCMInterestRates.scaledBalanceToTrueBalance(
                        b.scaledBalance,
                        interestIndex: snap.debitIndex
                    )
                    if t == debtType {
                        trueDebt = trueBal
                    }
                    effDebt = effDebt + FCMPosition.effectiveDebt(debit: trueBal, snap: snap)
            }
        }

        if effDebt == 0.0 {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: UFix128.max
            )
        }

        let requiredEffColl = effDebt * targetHF
        if effColl >= requiredEffColl {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: health
            )
        }

        // Simultaneous solve for repayTrue
        let Pd = debtSnap.price
        let Pc = seizeSnap.price
        let BF = debtSnap.risk.borrowFactor
        let CF = seizeSnap.risk.collateralFactor
        let LB = seizeSnap.risk.liquidationBonus

        if effColl / effDebt >= targetHF {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: effColl / effDebt
            )
        }

        // Derived formula: u = (t * effDebt - effColl) / (t - (1 + LB) * CF)
        let num = effDebt * targetHF - effColl
        let denomFactor = targetHF - ((1.0 + LB) * CF)

        if denomFactor <= 0.0 {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: health
            )
        }

        var repayTrueU128 = (num * BF) / (Pd * denomFactor)
        if repayTrueU128 > trueDebt {
            repayTrueU128 = trueDebt
        }

        let u = (repayTrueU128 * Pd) / BF
        var seizeTrueU128 = (u * (1.0 + LB)) / Pc

        if seizeTrueU128 > trueCollateralSeize {
            seizeTrueU128 = trueCollateralSeize
            let uAllowed = (seizeTrueU128 * Pc) / (1.0 + LB)
            repayTrueU128 = (uAllowed * BF) / Pd
            if repayTrueU128 > trueDebt {
                repayTrueU128 = trueDebt
            }
        }

        let repayExact = FlowCreditMarketMath.toUFix64RoundUp(repayTrueU128)
        let seizeExact = FlowCreditMarketMath.toUFix64RoundUp(seizeTrueU128)
        let repayEff = (repayTrueU128 * Pd) / BF
        let seizeEff = seizeTrueU128 * (Pc * CF)
        let newEffColl = effColl > seizeEff ? effColl - seizeEff : 0.0 as UFix128
        let newEffDebt = effDebt > repayEff ? effDebt - repayEff : 0.0 as UFix128
        let newHF = newEffDebt == 0.0 ? UFix128.max : (newEffColl * 1.0) / newEffDebt

        // Prevent liquidation if it would worsen HF
        if newHF < health {
            // Fallback search for best repay/seize pair
            let fallbackResult = self.searchBestLiquidationPair(
                effColl: effColl,
                effDebt: effDebt,
                trueCollateralSeize: trueCollateralSeize,
                trueDebt: trueDebt,
                Pd: Pd,
                Pc: Pc,
                BF: BF,
                CF: CF,
                LB: LB,
                health: health,
                seizeType: seizeType
            )
            return fallbackResult
        }

        return FCMTypes.LiquidationQuote(
            requiredRepay: repayExact,
            seizeType: seizeType,
            seizeAmount: seizeExact,
            newHF: newHF
        )
    }

    /// Search for best repay/seize pair when standard calculation would worsen HF
    access(self) fun searchBestLiquidationPair(
        effColl: UFix128,
        effDebt: UFix128,
        trueCollateralSeize: UFix128,
        trueDebt: UFix128,
        Pd: UFix128,
        Pc: UFix128,
        BF: UFix128,
        CF: UFix128,
        LB: UFix128,
        health: UFix128,
        seizeType: Type
    ): FCMTypes.LiquidationQuote {
        let uAllowedMax = (trueCollateralSeize * Pc) / (1.0 + LB)
        var repayCapBySeize = (uAllowedMax * BF) / Pd
        if repayCapBySeize > trueDebt {
            repayCapBySeize = trueDebt
        }

        var bestHF = health
        var bestRepayTrue: UFix128 = 0.0
        var bestSeizeTrue: UFix128 = 0.0

        if repayCapBySeize == 0.0 || trueCollateralSeize == 0.0 {
            return FCMTypes.LiquidationQuote(
                requiredRepay: 0.0,
                seizeType: seizeType,
                seizeAmount: 0.0,
                newHF: health
            )
        }

        // Discrete bounded search over repay
        let stepsU: UFix128 = 16.0
        var step = repayCapBySeize / stepsU
        if step == 0.0 {
            step = 1.0
        }

        var r = step
        while r <= repayCapBySeize {
            let uForR = (r * Pd) / BF
            var sForR = (uForR * (1.0 + LB)) / Pc
            if sForR > trueCollateralSeize {
                sForR = trueCollateralSeize
            }

            let repayEffC = (r * Pd) / BF
            let seizeEffC = sForR * (Pc * CF)
            let newEffCollC = effColl > seizeEffC ? effColl - seizeEffC : 0.0 as UFix128
            let newEffDebtC = effDebt > repayEffC ? effDebt - repayEffC : 0.0 as UFix128
            let newHFC = newEffDebtC == 0.0 ? UFix128.max : (newEffCollC * 1.0) / newEffDebtC

            if newHFC > bestHF {
                bestHF = newHFC
                bestRepayTrue = r
                bestSeizeTrue = sForR
            }

            let next = r + step
            if next > repayCapBySeize {
                break
            }
            r = next
        }

        // Also evaluate at the cap
        let rCap = repayCapBySeize
        let uForR2 = (rCap * Pd) / BF
        var sForR2 = (uForR2 * (1.0 + LB)) / Pc
        if sForR2 > trueCollateralSeize {
            sForR2 = trueCollateralSeize
        }
        let repayEffC2 = (rCap * Pd) / BF
        let seizeEffC2 = sForR2 * (Pc * CF)
        let newEffCollC2 = effColl > seizeEffC2 ? effColl - seizeEffC2 : 0.0 as UFix128
        let newEffDebtC2 = effDebt > repayEffC2 ? effDebt - repayEffC2 : 0.0 as UFix128
        let newHFC2 = newEffDebtC2 == 0.0 ? UFix128.max : (newEffCollC2 * 1.0) / newEffDebtC2

        if newHFC2 > bestHF {
            bestHF = newHFC2
            bestRepayTrue = rCap
            bestSeizeTrue = sForR2
        }

        if bestHF > health && bestRepayTrue > 0.0 && bestSeizeTrue > 0.0 {
            let repayExactBest = FlowCreditMarketMath.toUFix64RoundUp(bestRepayTrue)
            let seizeExactBest = FlowCreditMarketMath.toUFix64RoundUp(bestSeizeTrue)
            return FCMTypes.LiquidationQuote(
                requiredRepay: repayExactBest,
                seizeType: seizeType,
                seizeAmount: seizeExactBest,
                newHF: bestHF
            )
        }

        return FCMTypes.LiquidationQuote(
            requiredRepay: 0.0,
            seizeType: seizeType,
            seizeAmount: 0.0,
            newHF: health
        )
    }

    // ==================== DEX VALIDATION ====================

    /// Validates DEX swap price against oracle price
    access(all) view fun validateDexPrice(
        seizeOraclePrice: UFix64,
        debtOraclePrice: UFix64,
        dexOutAmount: UFix64,
        seizeAmount: UFix64,
        maxDeviationBps: UInt16
    ): Bool {
        let impliedPrice = dexOutAmount / seizeAmount
        let oraclePrice = debtOraclePrice / seizeOraclePrice
        let deviation = impliedPrice > oraclePrice
            ? impliedPrice - oraclePrice
            : oraclePrice - impliedPrice
        let deviationBps = UInt16((deviation / oraclePrice) * 10000.0)
        return deviationBps <= maxDeviationBps
    }

    /// Validates slippage against expected output from oracle prices
    access(all) view fun validateSlippage(
        seizeAmount: UFix64,
        seizeOraclePrice: UFix64,
        debtOraclePrice: UFix64,
        actualOut: UFix64,
        maxSlippageBps: UInt64
    ): Bool {
        let expectedOutFromOracle = seizeAmount * (debtOraclePrice / seizeOraclePrice)
        if expectedOutFromOracle == 0.0 {
            return true
        }
        let diff = actualOut > expectedOutFromOracle
            ? actualOut - expectedOutFromOracle
            : expectedOutFromOracle - actualOut
        let frac = diff / expectedOutFromOracle
        let slipBps = UInt64(frac * 10000.0)
        return slipBps <= maxSlippageBps
    }

    /// Factory function to create a LiquidationResult
    access(all) fun createLiquidationResult(
        seized: @{FungibleToken.Vault},
        remainder: @{FungibleToken.Vault}
    ): @LiquidationResult {
        return <- create LiquidationResult(seized: <-seized, remainder: <-remainder)
    }
}

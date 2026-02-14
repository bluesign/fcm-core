import "FlowCreditMarketMath"
import "FCMEntitlements"
import "FCMTokenState"

/// FCMInterestRates
///
/// Interest rate curve implementations and helper functions.
/// Contains the logic for calculating interest rates based on utilization.
///
access(all) contract FCMInterestRates {

    // ==================== INTERFACES ====================

    /// InterestCurveConfig
    ///
    /// Interface for interest curve configuration structs.
    access(all) struct interface InterestCurveConfig {
        /// Returns the curve type this config is valid for
        access(all) view fun curveType(): Type
    }

    /// InterestCurve
    ///
    /// A simple interface to calculate interest rate for a token type.
    /// Implementations define how interest rates respond to utilization.
    access(all) struct interface InterestCurve {
        /// Returns the annual interest rate for the given credit and debit balance, for some token T.
        /// @param creditBalance The credit (deposit) balance of token T
        /// @param debitBalance The debit (withdrawal) balance of token T
        access(all) view fun interestRate(creditBalance: UFix128, debitBalance: UFix128): UFix128 {
            post {
                // Max rate is 400% (4.0) to accommodate high-utilization scenarios
                // with kink-based curves like Aave v3's interest rate strategy
                result <= 4.0:
                    "Interest rate can't exceed 400%"
            }
        }

        /// Update configuration
        access(all) fun updateConfig(_ config: {InterestCurveConfig})
    }

    // ==================== CONFIG STRUCTS ====================

    /// FixedRateInterestCurveConfig
    access(all) struct FixedRateInterestCurveConfig: InterestCurveConfig {
        access(all) let yearlyRate: UFix128

        init(yearlyRate: UFix128) {
            pre {
                yearlyRate <= 1.0: "Yearly rate cannot exceed 100%, got \(yearlyRate)"
            }
            self.yearlyRate = yearlyRate
        }

        access(all) view fun curveType(): Type {
            return Type<FixedRateInterestCurve>()
        }
    }

    /// KinkInterestCurveConfig
    access(all) struct KinkInterestCurveConfig: InterestCurveConfig {
        access(all) let optimalUtilization: UFix128
        access(all) let baseRate: UFix128
        access(all) let slope1: UFix128
        access(all) let slope2: UFix128

        init(
            optimalUtilization: UFix128,
            baseRate: UFix128,
            slope1: UFix128,
            slope2: UFix128
        ) {
            pre {
                optimalUtilization >= 0.01:
                    "Optimal utilization must be at least 1%, got \(optimalUtilization)"
                optimalUtilization <= 0.99:
                    "Optimal utilization must be at most 99%, got \(optimalUtilization)"
                slope2 >= slope1:
                    "Slope2 (\(slope2)) must be >= slope1 (\(slope1))"
                baseRate + slope1 + slope2 <= 4.0:
                    "Maximum rate cannot exceed 400%, got \(baseRate + slope1 + slope2)"
            }
            self.optimalUtilization = optimalUtilization
            self.baseRate = baseRate
            self.slope1 = slope1
            self.slope2 = slope2
        }

        access(all) view fun curveType(): Type {
            return Type<KinkInterestCurve>()
        }
    }

    // ==================== INTEREST CURVE IMPLEMENTATIONS ====================

    /// FixedRateInterestCurve
    ///
    /// A fixed-rate interest curve implementation that returns a constant yearly interest rate
    /// regardless of utilization. This is suitable for stable assets like MOET where predictable
    /// rates are desired.
    /// @param yearlyRate The fixed yearly interest rate as a UFix128 (e.g., 0.05 for 5% APY)
    access(all) struct FixedRateInterestCurve: InterestCurve {

        access(all) var yearlyRate: UFix128

        init(_ config: FixedRateInterestCurveConfig) {
            self.yearlyRate = config.yearlyRate
        }

        access(all) view fun interestRate(creditBalance: UFix128, debitBalance: UFix128): UFix128 {
            return self.yearlyRate
        }

        access(all) fun updateConfig(_ config: {InterestCurveConfig}) {
            if let fixedConfig = config as? FixedRateInterestCurveConfig {
                self.yearlyRate = fixedConfig.yearlyRate
            }
        }
    }

    /// KinkInterestCurve
    ///
    /// A kink-based interest rate curve implementation. The curve has two linear segments:
    /// - Before the optimal utilization ratio (the "kink"): a gentle slope
    /// - After the optimal utilization ratio: a steep slope to discourage over-utilization
    ///
    /// This creates a "kinked" curve that incentivizes maintaining utilization near the
    /// optimal point while heavily penalizing over-utilization to protect protocol liquidity.
    ///
    /// Formula:
    /// - utilization = debitBalance / (creditBalance + debitBalance)
    /// - Before kink (utilization <= optimalUtilization):
    ///   rate = baseRate + (slope1 * utilization / optimalUtilization)
    /// - After kink (utilization > optimalUtilization):
    ///   rate = baseRate + slope1 + (slope2 * excessUtilization)
    ///   where excessUtilization = (utilization - optimalUtilization) / (1 - optimalUtilization)
    access(all) struct KinkInterestCurve: InterestCurve {

        /// The optimal utilization ratio (the "kink" point), e.g., 0.80 = 80%
        access(all) var optimalUtilization: UFix128

        /// The base yearly interest rate applied at 0% utilization
        access(all) var baseRate: UFix128

        /// The slope of the interest curve before the optimal point (gentle slope)
        access(all) var slope1: UFix128

        /// The slope of the interest curve after the optimal point (steep slope)
        access(all) var slope2: UFix128

        init(_ config: KinkInterestCurveConfig) {
            self.optimalUtilization = config.optimalUtilization
            self.baseRate = config.baseRate
            self.slope1 = config.slope1
            self.slope2 = config.slope2
        }

        access(all) view fun interestRate(creditBalance: UFix128, debitBalance: UFix128): UFix128 {
            // If no debt, return base rate
            if debitBalance == 0.0 {
                return self.baseRate
            }

            // Calculate utilization ratio: debitBalance / (creditBalance + debitBalance)
            // Note: totalBalance > 0 is guaranteed since debitBalance > 0 and creditBalance >= 0
            let totalBalance = creditBalance + debitBalance
            let utilization = debitBalance / totalBalance

            // If utilization is below or at the optimal point, use slope1
            if utilization <= self.optimalUtilization {
                // rate = baseRate + (slope1 * utilization / optimalUtilization)
                let utilizationFactor = utilization / self.optimalUtilization
                let slope1Component = self.slope1 * utilizationFactor
                return self.baseRate + slope1Component
            } else {
                // If utilization is above the optimal point, use slope2 for excess
                // excessUtilization = (utilization - optimalUtilization) / (1 - optimalUtilization)
                let excessUtilization = utilization - self.optimalUtilization
                let one: UFix128 = 1.0
                let maxExcess = one - self.optimalUtilization
                let excessFactor = excessUtilization / maxExcess

                // rate = baseRate + slope1 + (slope2 * excessFactor)
                let slope2Component = self.slope2 * excessFactor
                return self.baseRate + self.slope1 + slope2Component
            }
        }

        access(all) fun updateConfig(_ config: {InterestCurveConfig}) {
            if let kinkConfig = config as? KinkInterestCurveConfig {
                self.optimalUtilization = kinkConfig.optimalUtilization
                self.baseRate = kinkConfig.baseRate
                self.slope1 = kinkConfig.slope1
                self.slope2 = kinkConfig.slope2
            }
        }
    }

    // ==================== HELPER FUNCTIONS ====================

    /// Converts a yearly interest rate to a per-second multiplication factor.
    /// The input is the relative annual interest rate (e.g. 0.05 for 5% interest),
    /// and the result is the per-second multiplier (e.g. 1.000000000001).
    ///
    /// @param yearlyRate The annual interest rate as a decimal (e.g., 0.05 for 5%)
    /// @return The per-second multiplication factor (e.g., 1.0000000158...)
    access(all) view fun perSecondInterestRate(yearlyRate: UFix128): UFix128 {
        // TODO(FCM, #110): replace 31536000.0 to 31_557_600.0 for more accurate year
        let secondsPerYear: UFix128 = 31536000.0 // 365.0 * 24.0 * 60.0 * 60.0
        let perSecondScaledValue = yearlyRate / secondsPerYear
        assert(
            perSecondScaledValue < UFix128.max,
            message: "Per-second interest rate \(perSecondScaledValue) is too high"
        )
        let one: UFix128 = 1.0
        return perSecondScaledValue + one
    }

    /// Returns the compounded interest index reflecting the passage of time.
    /// The result is: newIndex = oldIndex * perSecondRate ^ seconds
    ///
    /// @param oldIndex The previous interest index
    /// @param perSecondRate The per-second multiplication factor (from perSecondInterestRate)
    /// @param elapsedSeconds The number of seconds elapsed
    /// @return The new compounded interest index
    access(all) view fun compoundInterestIndex(
        oldIndex: UFix128,
        perSecondRate: UFix128,
        elapsedSeconds: UFix64
    ): UFix128 {
        // Exponentiation by squaring on UFix128 for performance and precision
        let pow = FlowCreditMarketMath.powUFix128(perSecondRate, elapsedSeconds)
        return oldIndex * pow
    }

    /// Transforms a scaled balance to a true balance (actual balance).
    /// True balance = scaled balance + accrued interest
    /// Scaled balance = amount user has actually interacted with (via deposits or withdrawals)
    ///
    /// @param scaled The scaled balance
    /// @param interestIndex The current interest index for the token
    /// @return The true balance including accrued interest
    access(all) view fun scaledBalanceToTrueBalance(
        _ scaled: UFix128,
        interestIndex: UFix128
    ): UFix128 {
        return scaled * interestIndex
    }

    /// Transforms a true balance to a scaled balance.
    /// Scaled balance = amount user has actually interacted with (via deposits or withdrawals)
    /// True balance = amount with respect to accrued interest
    ///
    /// @param trueBalance The true balance including accrued interest
    /// @param interestIndex The current interest index for the token
    /// @return The scaled balance
    access(all) view fun trueBalanceToScaledBalance(
        _ trueBalance: UFix128,
        interestIndex: UFix128
    ): UFix128 {
        return trueBalance / interestIndex
    }

    // ==================== TOKEN STATE ATTACHMENT ====================

    /// InterestCurveAttachment
    ///
    /// Attachment that adds interest curve functionality to TokenState.
    /// Encapsulates interest rate computation and index compounding logic.
    access(all) attachment InterestCurveAttachment for FCMTokenState.TokenState {
        access(self) var curve: {InterestCurve}

        /// The credit interest index
        access(self) var creditInterestIndex: UFix128

        /// The debit interest index
        access(self) var debitInterestIndex: UFix128

        /// The per-second credit interest rate
        access(self) var currentCreditRate: UFix128

        /// The per-second debit interest rate
        access(self) var currentDebitRate: UFix128

        /// Last update timestamp
        access(self) var lastUpdate: UFix64

        init(_ curve: {InterestCurve}) {
            self.curve = curve
            self.creditInterestIndex = 1.0
            self.debitInterestIndex = 1.0
            self.currentCreditRate = 1.0
            self.currentDebitRate = 1.0
            self.lastUpdate = getCurrentBlock().timestamp
        }

        /// Get the current interest curve
        access(all) view fun getCurve(): {InterestCurve} {
            return self.curve
        }

        /// Get the current credit interest index
        access(all) view fun getCreditInterestIndex(): UFix128 {
            return self.creditInterestIndex
        }

        /// Get the current debit interest index
        access(all) view fun getDebitInterestIndex(): UFix128 {
            return self.debitInterestIndex
        }

        /// Get the current credit rate (per-second)
        access(all) view fun getCurrentCreditRate(): UFix128 {
            return self.currentCreditRate
        }

        /// Get the current debit rate (per-second)
        access(all) view fun getCurrentDebitRate(): UFix128 {
            return self.currentDebitRate
        }

        /// Check if this is a fixed rate curve
        access(all) view fun isFixedRate(): Bool {
            return self.curve.getType() == Type<FixedRateInterestCurve>()
        }

        /// Get the yearly debit rate based on current utilization
        access(all) view fun getYearlyDebitRate(): UFix128 {
            return self.curve.interestRate(
                creditBalance: base.totalCreditBalance,
                debitBalance: base.totalDebitBalance
            )
        }

        /// Update the interest curve configuration
        access(Mutate) fun updateConfig(_ config: {InterestCurveConfig}, protocolFeeRate: UFix64) {
            self.curve.updateConfig(config)
            self.updateRates(protocolFeeRate: protocolFeeRate)
        }

        /// Set a new interest curve
        access(Mutate) fun setCurve(_ curve: {InterestCurve}, protocolFeeRate: UFix64) {
            self.curve = curve
            self.updateRates(protocolFeeRate: protocolFeeRate)
        }

        /// Update interest indices based on time elapsed
        access(all) fun updateIndices() {
            let currentTime = getCurrentBlock().timestamp
            let dt = currentTime - self.lastUpdate

            if dt <= 0.0 {
                return
            }

            self.creditInterestIndex = FlowCreditMarketMath.compoundInterestIndex(
                oldIndex: self.creditInterestIndex,
                perSecondRate: self.currentCreditRate,
                elapsedSeconds: dt
            )
            self.debitInterestIndex = FlowCreditMarketMath.compoundInterestIndex(
                oldIndex: self.debitInterestIndex,
                perSecondRate: self.currentDebitRate,
                elapsedSeconds: dt
            )

            self.lastUpdate = currentTime
        }

        /// Compute and update interest rates
        /// For FixedRate curves: creditRate = debitRate * (1 - protocolFeeRate)
        /// For other curves: creditRate = (debitIncome - protocolFeeAmount) / creditBalance
        /// @param protocolFeeRate Total protocol fee rate from all IProtocolFeeProvider extensions
        access(all) fun updateRates(protocolFeeRate: UFix64) {
            let debitRate = self.curve.interestRate(
                creditBalance: base.totalCreditBalance,
                debitBalance: base.totalDebitBalance
            )
            let protocolFeeRateU = UFix128(protocolFeeRate)

            var creditRate: UFix128 = 0.0

            if self.isFixedRate() {
                // For fixed rate: credit rate = debit rate * (1 - protocol fee rate)
                creditRate = debitRate * (1.0 - protocolFeeRateU)
            } else {
                // For other curves: protocol fee is a percentage of debit income
                let debitIncome = base.totalDebitBalance * debitRate
                let protocolFeeAmount = debitIncome * protocolFeeRateU
                if base.totalCreditBalance > 0.0 {
                    creditRate = (debitIncome - protocolFeeAmount) / base.totalCreditBalance
                }
            }

            self.currentCreditRate = FlowCreditMarketMath.perSecondInterestRate(yearlyRate: creditRate)
            self.currentDebitRate = FlowCreditMarketMath.perSecondInterestRate(yearlyRate: debitRate)
        }
    }
}

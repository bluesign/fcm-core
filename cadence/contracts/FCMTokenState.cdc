import "FCMEntitlements"
import "FCMPosition"

/// FCMTokenState
///
/// Token-level state management for the FlowCreditMarket protocol.
/// Contains the TokenState struct used to track token balances and interest indices.
///
access(all) contract FCMTokenState {
   

 
    // ==================== TOKEN STATE ====================

    /// TokenState
    ///
    /// The TokenState struct tracks values related to a single token Type within the Pool.
    access(all) struct TokenState {

        access(all) var tokenType: Type

        /// The timestamp at which the TokenState was last updated
        access(all) var lastUpdate: UFix64

        /// The total credit balance for this token, in a specific Pool.
        access(all) var totalCreditBalance: UFix128

        /// The total debit balance for this token, in a specific Pool.
        access(all) var totalDebitBalance: UFix128

        init(tokenType: Type) {
            self.tokenType = tokenType
            self.lastUpdate = getCurrentBlock().timestamp
            self.totalCreditBalance = 0.0
            self.totalDebitBalance = 0.0
        }

        // ==================== BALANCE UPDATES ====================

        access(Mutate) fun increaseCreditBalance(by amount: UFix128) {
            self.totalCreditBalance = self.totalCreditBalance + amount
        }

        access(Mutate) fun decreaseCreditBalance(by amount: UFix128) {
            if amount >= self.totalCreditBalance {
                self.totalCreditBalance = 0.0
            } else {
                self.totalCreditBalance = self.totalCreditBalance - amount
            }
        }

        access(Mutate) fun increaseDebitBalance(by amount: UFix128) {
            self.totalDebitBalance = self.totalDebitBalance + amount
        }

        access(Mutate) fun decreaseDebitBalance(by amount: UFix128) {
            if amount >= self.totalDebitBalance {
                self.totalDebitBalance = 0.0
            } else {
                self.totalDebitBalance = self.totalDebitBalance - amount
            }
        }

        /// Applies a BalanceDelta to update credit and debit balances
        access(Mutate) fun applyDelta(_ delta: FCMPosition.BalanceDelta) {
            self.increaseCreditBalance(by: delta.creditIncrease)
            self.decreaseCreditBalance(by: delta.creditDecrease)
            self.increaseDebitBalance(by: delta.debitIncrease)
            self.decreaseDebitBalance(by: delta.debitDecrease)
        }
    }

    // ==================== RISK PARAMS ATTACHMENT ====================

    /// RiskParamsAttachment
    ///
    /// Attachment on TokenState storing risk parameters (collateral/borrow factors).
    access(all) attachment RiskParamsAttachment for TokenState {

        /// Collateral factor for this token (0.0 - 1.0)
        access(all) var collateralFactor: UFix64

        /// Borrow factor for this token (0.0 - 1.0)
        access(all) var borrowFactor: UFix64

        init(collateralFactor: UFix64, borrowFactor: UFix64) {
            self.collateralFactor = collateralFactor
            self.borrowFactor = borrowFactor
        }

        access(all) view fun getCollateralFactor(): UFix64 {
            return self.collateralFactor
        }

        access(all) view fun getBorrowFactor(): UFix64 {
            return self.borrowFactor
        }

        access(Mutate) fun setCollateralFactor(_ factor: UFix64) {
            pre {
                factor >= 0.0 && factor <= 1.0: "Collateral factor must be between 0 and 1"
            }
            self.collateralFactor = factor
        }

        access(Mutate) fun setBorrowFactor(_ factor: UFix64) {
            pre {
                factor >= 0.0 && factor <= 1.0: "Borrow factor must be between 0 and 1"
            }
            self.borrowFactor = factor
        }
    }
}

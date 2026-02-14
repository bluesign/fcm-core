import "FCMInterfaces"

/// FCMTypes
///
/// Shared structs, enums, and view types used across FlowCreditMarket modules.
/// These types are used for external APIs and internal data structures.
///
access(all) contract FCMTypes {

    // ==================== ENUMS ====================

    /// BalanceDirection
    ///
    /// The direction of a given balance
    access(all) enum BalanceDirection: UInt8 {
        /// Denotes a balance that is withdrawable from the protocol (user deposited)
        access(all) case Credit

        /// Denotes a balance that is due to the protocol (user borrowed)
        access(all) case Debit
    }

    // ==================== RISK PARAMETERS ====================

    /// Risk parameters for a token used in effective collateral/debt computations.
    /// - collateralFactor: fraction applied to credit value to derive effective collateral
    /// - borrowFactor: fraction dividing debt value to derive effective debt
    /// - liquidationBonus: bonus given to liquidators when seizing collateral
    access(all) struct RiskParams {
        access(all) let collateralFactor: UFix128
        access(all) let borrowFactor: UFix128
        access(all) let liquidationBonus: UFix128

        init(
            collateralFactor: UFix128,
            borrowFactor: UFix128,
            liquidationBonus: UFix128
        ) {
            self.collateralFactor = collateralFactor
            self.borrowFactor = borrowFactor
            self.liquidationBonus = liquidationBonus
        }
    }

    // ==================== SNAPSHOTS ====================

    /// Immutable snapshot of token-level data required for pure math operations
    access(all) struct TokenSnapshot {
        access(all) let price: UFix128
        access(all) let creditIndex: UFix128
        access(all) let debitIndex: UFix128
        access(all) let risk: RiskParams

        init(
            price: UFix128,
            credit: UFix128,
            debit: UFix128,
            risk: RiskParams
        ) {
            self.price = price
            self.creditIndex = credit
            self.debitIndex = debit
            self.risk = risk
        }
    }

    // ==================== BALANCE TYPES ====================

    /// BalanceSheet
    ///
    /// A struct containing a position's overview in terms of its effective collateral and debt
    /// as well as its current health
    access(all) struct BalanceSheet {
        /// A position's withdrawable value based on collateral deposits
        /// against the Pool's collateral and borrow factors
        access(all) let effectiveCollateral: UFix128

        /// A position's withdrawn value based on withdrawals
        /// against the Pool's collateral and borrow factors
        access(all) let effectiveDebt: UFix128

        /// The health of the related position
        access(all) let health: UFix128

        init(
            effectiveCollateral: UFix128,
            effectiveDebt: UFix128,
            health: UFix128
        ) {
            self.effectiveCollateral = effectiveCollateral
            self.effectiveDebt = effectiveDebt
            self.health = health
        }
    }

    /// PositionBalance
    ///
    /// A structure returned externally to report a position's balance for a particular token.
    /// This structure is NOT used internally.
    access(all) struct PositionBalance {
        /// The token type for which the balance details relate to
        access(all) let vaultType: Type

        /// Whether the balance is a Credit or Debit
        access(all) let direction: BalanceDirection

        /// The balance of the token for the related Position
        access(all) let balance: UFix64

        init(
            vaultType: Type,
            direction: BalanceDirection,
            balance: UFix64
        ) {
            self.vaultType = vaultType
            self.direction = direction
            self.balance = balance
        }
    }

    // ==================== POSITION VIEWS ====================

    /// PositionDetails
    ///
    /// A structure returned externally to report all of the details associated with a position.
    /// This structure is NOT used internally.
    access(all) struct PositionDetails {
        /// Balance details about each Vault Type deposited to the related Position
        access(all) let balances: [PositionBalance]

        /// The default token Type of the Pool in which the related position is held
        access(all) let poolDefaultToken: Type

        /// The available balance of the Pool's default token Type
        access(all) let defaultTokenAvailableBalance: UFix64

        /// The current health of the related position
        access(all) let health: UFix128

        init(
            balances: [PositionBalance],
            poolDefaultToken: Type,
            defaultTokenAvailableBalance: UFix64,
            health: UFix128
        ) {
            self.balances = balances
            self.poolDefaultToken = poolDefaultToken
            self.defaultTokenAvailableBalance = defaultTokenAvailableBalance
            self.health = health
        }
    }

    /// Copy-only representation of a position used by pure math (no storage refs)
    access(all) struct PositionView {
        /// Set of all non-zero balances in the position (direction and scaled balance).
        access(all) let balances: {Type: InternalBalanceView}

        /// Set of all token snapshots for which this position has a non-zero balance.
        access(all) let snapshots: {Type: TokenSnapshot}

        /// The default token type for the pool
        access(all) let defaultToken: Type

        /// Position-specific minimum health threshold
        access(all) let minHealth: UFix128

        /// Position-specific maximum health threshold
        access(all) let maxHealth: UFix128

        init(
            balances: {Type: InternalBalanceView},
            snapshots: {Type: TokenSnapshot},
            defaultToken: Type,
            min: UFix128,
            max: UFix128
        ) {
            self.balances = balances
            self.snapshots = snapshots
            self.defaultToken = defaultToken
            self.minHealth = min
            self.maxHealth = max
        }
    }

    /// InternalBalanceView
    ///
    /// A view-only representation of an internal balance for use in pure calculations.
    access(all) struct InternalBalanceView {
        access(all) let direction: BalanceDirection
        access(all) let scaledBalance: UFix128

        init(direction: BalanceDirection, scaledBalance: UFix128) {
            self.direction = direction
            self.scaledBalance = scaledBalance
        }
    }

    // ==================== LIQUIDATION TYPES ====================

    /// LiquidationQuote
    ///
    /// Quote for a liquidation operation showing required repay and seize amounts.
    access(all) struct LiquidationQuote {
        access(all) let requiredRepay: UFix64
        access(all) let seizeType: Type
        access(all) let seizeAmount: UFix64
        access(all) let newHF: UFix128

        init(
            requiredRepay: UFix64,
            seizeType: Type,
            seizeAmount: UFix64,
            newHF: UFix128
        ) {
            self.requiredRepay = requiredRepay
            self.seizeType = seizeType
            self.seizeAmount = seizeAmount
            self.newHF = newHF
        }
    }

    /// LiquidationParamsView
    ///
    /// View of liquidation parameters for display purposes.
    access(all) struct LiquidationParamsView {
        access(all) let targetHF: UFix128
        access(all) let paused: Bool
        access(all) let warmupSec: UInt64
        access(all) let lastUnpausedAt: UInt64?
        access(all) let triggerHF: UFix128
        access(all) let protocolFeeBps: UInt16

        init(
            targetHF: UFix128,
            paused: Bool,
            warmupSec: UInt64,
            lastUnpausedAt: UInt64?,
            triggerHF: UFix128,
            protocolFeeBps: UInt16
        ) {
            self.targetHF = targetHF
            self.paused = paused
            self.warmupSec = warmupSec
            self.lastUnpausedAt = lastUnpausedAt
            self.triggerHF = triggerHF
            self.protocolFeeBps = protocolFeeBps
        }
    }
}

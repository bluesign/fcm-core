import "FungibleToken"
import "DeFiActions"
import "DeFiActionsUtils"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMTypes"
import "FCMPosition"
import "FCMPoolHealth"
import "FlowCreditMarket"

/// FCMConnectors
///
/// DeFiActions integration connectors for the FlowCreditMarket protocol.
/// Contains the Position, PositionSink, and PositionSource structs.
///
access(all) contract FCMConnectors {

    // ==================== POSITION STRUCT ====================

    /// Position
    ///
    /// A Position is an external object representing ownership of value deposited to the protocol.
    /// From a Position, an actor can deposit and withdraw funds as well as construct DeFiActions
    /// components enabling value flows in and out of the Position from within the context of DeFiActions stacks.
    ///
    access(all) struct Position {

        /// The unique ID of the Position used to track deposits and withdrawals to the Pool
        access(self) let id: UInt64

        /// An authorized Capability to which the Position was opened
        access(self) let pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EParticipant, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>

        init(
            id: UInt64,
            pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EParticipant, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>
        ) {
            pre {
                pool.check(): "Invalid Pool Capability provided - cannot construct Position"
            }
            self.id = id
            self.pool = pool
        }

        /// Returns the balances (both positive and negative) for all tokens in this position.
        access(all) fun getBalances(): [FCMTypes.PositionBalance] {
            let pool = self.pool.borrow()!
            return FCMPoolHealth.getPositionDetails(pool: pool, pid: self.id).balances
        }

        /// Returns the balance available for withdrawal of a given Vault type.
        access(all) fun availableBalance(type: Type, pullFromTopUpSource: Bool): UFix64 {
            let pool = self.pool.borrow()!
            return FCMPoolHealth.availableBalance(pool: pool, pid: self.id, type: type, pullFromTopUpSource: pullFromTopUpSource)
        }

        /// Returns the current health of the position
        access(all) fun getHealth(): UFix128 {
            let pool = self.pool.borrow()!
            return FCMPoolHealth.positionHealth(pool: pool, pid: self.id)
        }

        /// Returns the Position's target health (unitless ratio >= 1.0)
        access(all) fun getTargetHealth(): UFix64 {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            return FlowCreditMarketMath.toUFix64Round(pos.targetHealth)
        }

        /// Sets the target health of the Position
        access(all) fun setTargetHealth(targetHealth: UFix64) {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            let value = UFix128(targetHealth)
            assert(value >= pos.minHealth, message: "targetHealth must be >= minHealth")
            assert(value <= pos.maxHealth, message: "targetHealth must be <= maxHealth")
            pos.setTargetHealth(value)
        }

        /// Returns the minimum health of the Position
        access(all) fun getMinHealth(): UFix64 {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            return FlowCreditMarketMath.toUFix64Round(pos.minHealth)
        }

        /// Sets the minimum health of the Position
        access(all) fun setMinHealth(minHealth: UFix64) {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            let value = UFix128(minHealth)
            assert(value <= pos.targetHealth, message: "minHealth must be <= targetHealth")
            pos.setMinHealth(value)
        }

        /// Returns the maximum health of the Position
        access(all) fun getMaxHealth(): UFix64 {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            return FlowCreditMarketMath.toUFix64Round(pos.maxHealth)
        }

        /// Sets the maximum health of the position
        access(all) fun setMaxHealth(maxHealth: UFix64) {
            let pool = self.pool.borrow()!
            let pos = pool.getPosition(pid: self.id)
            let value = UFix128(maxHealth)
            assert(value >= pos.targetHealth, message: "maxHealth must be >= targetHealth")
            pos.setMaxHealth(value)
        }

        /// Returns the maximum amount of the given token type that could be deposited into this position
        access(all) fun getDepositCapacity(type: Type): UFix64 {
            // There's no limit on deposits from the position's perspective
            return UFix64.max
        }

        /// Deposits funds to the Position without pushing to the drawDownSink
        access(FCMEntitlements.EParticipant) fun deposit(from: @{FungibleToken.Vault}) {
            self.depositAndPush(from: <-from, pushToDrawDownSink: false)
        }

        /// Deposits funds to the Position with configurable push to drawDownSink
        access(FCMEntitlements.EParticipant) fun depositAndPush(
            from: @{FungibleToken.Vault},
            pushToDrawDownSink: Bool
        ) {
            let pool = self.pool.borrow()!
            pool.depositAndPush(pid: self.id, from: <-from, pushToDrawDownSink: pushToDrawDownSink)
        }

        /// Withdraws funds from the Position without pulling from the topUpSource
        access(FungibleToken.Withdraw) fun withdraw(type: Type, amount: UFix64): @{FungibleToken.Vault} {
            return <- self.withdrawAndPull(type: type, amount: amount, pullFromTopUpSource: false)
        }

        /// Withdraws funds from the Position with configurable pull from topUpSource
        access(FungibleToken.Withdraw) fun withdrawAndPull(
            type: Type,
            amount: UFix64,
            pullFromTopUpSource: Bool
        ): @{FungibleToken.Vault} {
            let pool = self.pool.borrow()!
            return <- pool.withdrawAndPull(
                pid: self.id,
                type: type,
                amount: amount,
                pullFromTopUpSource: pullFromTopUpSource
            )
        }

        /// Returns a new Sink for the given token type
        access(all) fun createSink(type: Type): {DeFiActions.Sink} {
            return self.createSinkWithOptions(type: type, pushToDrawDownSink: false)
        }

        /// Returns a new Sink for the given token type with configurable options
        access(all) fun createSinkWithOptions(
            type: Type,
            pushToDrawDownSink: Bool
        ): {DeFiActions.Sink} {
            let pool = self.pool.borrow()!
            return PositionSink(
                id: self.id,
                pool: self.pool,
                type: type,
                pushToDrawDownSink: pushToDrawDownSink
            )
        }

        /// Returns a new Source for the given token type
        access(FungibleToken.Withdraw) fun createSource(type: Type): {DeFiActions.Source} {
            return self.createSourceWithOptions(type: type, pullFromTopUpSource: false)
        }

        /// Returns a new Source for the given token type with configurable options
        access(FungibleToken.Withdraw) fun createSourceWithOptions(
            type: Type,
            pullFromTopUpSource: Bool
        ): {DeFiActions.Source} {
            let pool = self.pool.borrow()!
            return PositionSource(
                id: self.id,
                pool: self.pool,
                type: type,
                pullFromTopUpSource: pullFromTopUpSource
            )
        }

        /// Provides a sink to the Position for excess collateral
        access(FungibleToken.Withdraw) fun provideSink(sink: {DeFiActions.Sink}?) {
            let pool = self.pool.borrow()!
            pool.provideDrawDownSink(pid: self.id, sink: sink)
        }

        /// Provides a source to the Position for covering debt
        access(FCMEntitlements.EParticipant) fun provideSource(source: {DeFiActions.Source}?) {
            let pool = self.pool.borrow()!
            pool.provideTopUpSource(pid: self.id, source: source)
        }
    }

    // ==================== POSITION SINK STRUCT ====================

    /// PositionSink
    ///
    /// A DeFiActions connector enabling deposits to a Position from within a DeFiActions stack.
    ///
    access(all) struct PositionSink: DeFiActions.Sink {

        /// An optional DeFiActions.UniqueIdentifier that identifies this Sink
        access(contract) var uniqueID: DeFiActions.UniqueIdentifier?

        /// An authorized Capability on the Pool for which the related Position is in
        access(self) let pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>

        /// The ID of the position in the Pool
        access(self) let positionID: UInt64

        /// The Type of Vault this Sink accepts
        access(self) let type: Type

        /// Whether deposits through this Sink should push available value to the drawDownSink
        access(self) let pushToDrawDownSink: Bool

        init(
            id: UInt64,
            pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>,
            type: Type,
            pushToDrawDownSink: Bool
        ) {
            self.uniqueID = nil
            self.positionID = id
            self.pool = pool
            self.type = type
            self.pushToDrawDownSink = pushToDrawDownSink
        }

        /// Returns the Type of Vault this Sink accepts on deposits
        access(all) view fun getSinkType(): Type {
            return self.type
        }

        /// Returns the minimum capacity this Sink can accept as deposits
        access(all) fun minimumCapacity(): UFix64 {
            return self.pool.check() ? UFix64.max : 0.0
        }

        /// Deposits the funds from the provided Vault reference to the related Position
        access(all) fun depositCapacity(from: auth(FungibleToken.Withdraw) &{FungibleToken.Vault}) {
            if let pool = self.pool.borrow() {
                pool.depositAndPush(
                    pid: self.positionID,
                    from: <-from.withdraw(amount: from.balance),
                    pushToDrawDownSink: self.pushToDrawDownSink
                )
            }
        }

        access(all) fun getComponentInfo(): DeFiActions.ComponentInfo {
            return DeFiActions.ComponentInfo(
                type: self.getType(),
                id: self.id(),
                innerComponents: []
            )
        }

        access(contract) view fun copyID(): DeFiActions.UniqueIdentifier? {
            return self.uniqueID
        }

        access(contract) fun setID(_ id: DeFiActions.UniqueIdentifier?) {
            self.uniqueID = id
        }
    }

    // ==================== POSITION SOURCE STRUCT ====================

    /// PositionSource
    ///
    /// A DeFiActions connector enabling withdrawals from a Position from within a DeFiActions stack.
    ///
    access(all) struct PositionSource: DeFiActions.Source {

        /// An optional DeFiActions.UniqueIdentifier that identifies this Source
        access(contract) var uniqueID: DeFiActions.UniqueIdentifier?

        /// An authorized Capability on the Pool for which the related Position is in
        access(self) let pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>

        /// The ID of the position in the Pool
        access(self) let positionID: UInt64

        /// The Type of Vault this Source provides
        access(self) let type: Type

        /// Whether withdrawals through this Source should pull value from the topUpSource
        access(self) let pullFromTopUpSource: Bool

        init(
            id: UInt64,
            pool: Capability<auth(FCMEntitlements.EPosition, FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>,
            type: Type,
            pullFromTopUpSource: Bool
        ) {
            self.uniqueID = nil
            self.positionID = id
            self.pool = pool
            self.type = type
            self.pullFromTopUpSource = pullFromTopUpSource
        }

        /// Returns the Type of Vault this Source provides on withdrawals
        access(all) view fun getSourceType(): Type {
            return self.type
        }

        /// Returns the minimum available this Source can provide on withdrawal
        access(all) fun minimumAvailable(): UFix64 {
            if !self.pool.check() {
                return 0.0
            }

            let pool = self.pool.borrow()!
            return FCMPoolHealth.availableBalance(
                pool: pool,
                pid: self.positionID,
                type: self.type,
                pullFromTopUpSource: self.pullFromTopUpSource
            )
        }

        /// Withdraws up to the max amount as the sourceType Vault
        access(FungibleToken.Withdraw) fun withdrawAvailable(maxAmount: UFix64): @{FungibleToken.Vault} {
            if !self.pool.check() {
                return <- DeFiActionsUtils.getEmptyVault(self.type)
            }

            let pool = self.pool.borrow()!
            let available = FCMPoolHealth.availableBalance(
                pool: pool,
                pid: self.positionID,
                type: self.type,
                pullFromTopUpSource: self.pullFromTopUpSource
            )
            let withdrawAmount = (available > maxAmount) ? maxAmount : available

            if withdrawAmount > 0.0 {
                return <- pool.withdrawAndPull(
                    pid: self.positionID,
                    type: self.type,
                    amount: withdrawAmount,
                    pullFromTopUpSource: self.pullFromTopUpSource
                )
            } else {
                return <- DeFiActionsUtils.getEmptyVault(self.type)
            }
        }

        access(all) fun getComponentInfo(): DeFiActions.ComponentInfo {
            return DeFiActions.ComponentInfo(
                type: self.getType(),
                id: self.id(),
                innerComponents: []
            )
        }

        access(contract) view fun copyID(): DeFiActions.UniqueIdentifier? {
            return self.uniqueID
        }

        access(contract) fun setID(_ id: DeFiActions.UniqueIdentifier?) {
            self.uniqueID = id
        }
    }
}

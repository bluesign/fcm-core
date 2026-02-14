import "FungibleToken"
import "Burner"
import "DeFiActions"
import "DeFiActionsUtils"
import "MOET"
import "FlowCreditMarketMath"

import "FCMEntitlements"
import "FCMInterfaces"
import "FCMTypes"
import "FCMInterestRates"
import "FCMTokenState"
import "FCMPosition"
import "FCMPoolHealth"

/// FlowCreditMarket
///
/// The core contract of the FlowCreditMarket protocol.
/// Contains the Pool resource, extension interface, and helper methods.
///
access(all) contract FlowCreditMarket {

    // ==================== EXTENSION INTERFACES ====================

    /// IPoolExtension
    ///
    /// Interface that all pool extensions must implement.
    /// Provides a callback when the extension is registered with a Pool.
    access(all) resource interface IPoolExtension {
        /// Called when the extension is registered with a Pool.
        /// Extensions should store the capability for later use.
        access(FCMEntitlements.EImplementation) fun onRegistered(poolCap: Capability<auth(FCMEntitlements.EImplementation) &Pool>)

        /// Called when a new token is added to the pool.
        /// Extensions can use this to attach their attachments to the TokenState.
        access(FCMEntitlements.EImplementation) fun onTokenAdded(tokenType: Type)

        /// Check if this extension can be safely removed.
        /// Returns false if the extension has outstanding balances or state that would be lost.
        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool
    }

    /// IProtocolFeeCollector
    ///
    /// Interface for extensions that collect protocol fees.
    /// Extensions implementing this will be queried for rates and can collect fees.
    access(all) resource interface IProtocolFeeCollector {
        /// Returns the protocol fee rate for this extension for a given token type
        access(all) fun getRate(tokenType: Type): UFix64

        /// Collect fees for a token type
        access(FCMEntitlements.EGovernance) fun collect(tokenType: Type)
    }

    /// IProtocolLiquidationProvider
    ///
    /// Interface for extensions that provide liquidation parameters.
    /// Extensions implementing this will be queried for liquidation bonus rates.
    access(all) resource interface IProtocolLiquidationProvider {
        /// Returns the liquidation bonus for a given token type (e.g., 0.05 = 5%)
        access(all) fun getLiquidationBonus(tokenType: Type): UFix64
    }

    // ==================== PARTICIPANT INTERFACE ====================

    /// IPoolParticipant
    ///
    /// Interface for participant operations on the Pool.
    /// Allows creating and depositing to positions.
    access(all) resource interface IPoolParticipant {
        /// Create a new position
        access(FCMEntitlements.EParticipant) fun createPosition(
            funds: @{FungibleToken.Vault},
            issuanceSink: {DeFiActions.Sink},
            repaymentSource: {DeFiActions.Source}?,
            pushToDrawDownSink: Bool
        ): UInt64

        /// Deposit to an existing position
        access(FCMEntitlements.EParticipant) fun depositToPosition(pid: UInt64, from: @{FungibleToken.Vault})
    }

    // ==================== STORAGE PATHS ====================

    access(all) let PoolStoragePath: StoragePath
    access(all) let PoolFactoryPath: StoragePath
    access(all) let PoolPublicPath: PublicPath
    access(all) let PoolCapStoragePath: StoragePath

    // ==================== EVENTS ====================

    access(all) event PositionOpened(pid: UInt64, poolUUID: UInt64)

    access(all) event Deposited(
        pid: UInt64,
        poolUUID: UInt64,
        vaultType: Type,
        amount: UFix64,
        depositedUUID: UInt64
    )

    access(all) event Withdrawn(
        pid: UInt64,
        poolUUID: UInt64,
        vaultType: Type,
        amount: UFix64,
        withdrawnUUID: UInt64
    )

    access(all) event Rebalanced(
        pid: UInt64,
        poolUUID: UInt64,
        atHealth: UFix128,
        amount: UFix64,
        fromUnder: Bool
    )

    access(all) event ExtensionAdded(poolUUID: UInt64, extensionType: String)

    access(all) event ExtensionRemoved(poolUUID: UInt64, extensionType: String)

    // ==================== POOL RESOURCE ====================

    /// Pool
    ///
    /// The primary resource for protocol operations.
    /// Contains all state, position operations, and extension slots.
    /// Implements PoolHealthView for health calculations via FCMPoolHealth.
    access(all) resource Pool: FCMPoolHealth.PoolHealthView, IPoolParticipant {

        // ==================== STATE ====================

        /// The default token type for this pool
        access(all) let defaultToken: Type

        /// Pool version for upgrade tracking
        access(all) var version: UInt64

        /// Price oracle for asset valuation
        access(all) var priceOracle: {DeFiActions.PriceOracle}

        /// Global state for tracking each token
        access(FCMEntitlements.EImplementation) var globalLedger: {Type: FCMTokenState.TokenState}

        /// The actual reserves of each token
        access(FCMEntitlements.EImplementation) var reserves: @{Type: {FungibleToken.Vault}}

        /// Individual user positions
        access(FCMEntitlements.EImplementation) var positions: @{UInt64: FCMPosition.InternalPosition}

        /// Extension resources keyed by their type
        access(FCMEntitlements.EImplementation) var extensions: @{Type: {IPoolExtension}}

        /// Self-capability for extensions to access pool internals
        access(self) var poolCap: Capability<auth(FCMEntitlements.EImplementation) &Pool>?

        /// Next position ID counter
        access(self) var nextPositionID: UInt64


        // ==================== INIT ====================

        init(defaultToken: Type, priceOracle: {DeFiActions.PriceOracle}) {
            self.version = 0

            // Create token state with interest curve and risk params attachments
            let tokenStateBase = FCMTokenState.TokenState(tokenType: defaultToken)
            let withInterest = attach FCMInterestRates.InterestCurveAttachment(
                FCMInterestRates.FixedRateInterestCurve(
                    FCMInterestRates.FixedRateInterestCurveConfig(yearlyRate: 0.0)
                )
            ) to tokenStateBase
            let defaultTokenState = attach FCMTokenState.RiskParamsAttachment(
                collateralFactor: 1.0,
                borrowFactor: 1.0
            ) to withInterest

            self.globalLedger = {defaultToken: defaultTokenState}
            self.reserves <- {}
            self.defaultToken = defaultToken
            self.positions <- {}
            self.nextPositionID = 0
            self.priceOracle = priceOracle
            self.extensions <- {}
            self.poolCap = nil
        }

        /// Set the pool capability (called after pool is stored in account storage)
        access(FCMEntitlements.EImplementation) fun setPoolCap(_ cap: Capability<auth(FCMEntitlements.EImplementation) &Pool>) {
            self.poolCap = cap
        }

        /// Get the pool capability
        access(FCMEntitlements.EImplementation) view fun getPoolCap(): Capability<auth(FCMEntitlements.EImplementation) &Pool> {
            return self.poolCap ?? panic("Pool capability not set")
        }

        // ==================== VIEW FUNCTIONS ====================

        access(all) view fun isTokenSupported(tokenType: Type): Bool {
            return self.globalLedger[tokenType] != nil
        }

        access(all) view fun reserveBalance(type: Type): UFix64 {
            let vaultRef = &self.reserves[type] as &{FungibleToken.Vault}?
            return vaultRef?.balance ?? 0.0
        }

        access(all) view fun hasReserve(type: Type): Bool {
            return self.reserves[type] != nil
        }

        access(all) view fun getSupportedTokenTypes(): [Type] {
            return self.globalLedger.keys
        }

        access(all) view fun hasExtension(_ extensionType: Type): Bool {
            return self.extensions[extensionType] != nil
        }

        access(all) view fun getDefaultToken(): Type {
            return self.defaultToken
        }

        access(all) fun getCollateralFactor(type: Type): UFix64 {
            let tokenState = self.borrowTokenState(type: type)
                ?? panic("Token type not supported")
            let riskParams = tokenState[FCMTokenState.RiskParamsAttachment]
                ?? panic("RiskParamsAttachment not found")
            return riskParams.getCollateralFactor()
        }

        access(all) fun getBorrowFactor(type: Type): UFix64 {
            let tokenState = self.borrowTokenState(type: type)
                ?? panic("Token type not supported")
            let riskParams = tokenState[FCMTokenState.RiskParamsAttachment]
                ?? panic("RiskParamsAttachment not found")
            return riskParams.getBorrowFactor()
        }

        // ==================== POOL HEALTH VIEW INTERFACE ====================

        access(all) fun getPosition(pid: UInt64): &FCMPosition.InternalPosition {
            return &self.positions[pid] as &FCMPosition.InternalPosition?
                ?? panic("Invalid position ID")
        }

        access(all) fun getPrice(type: Type): UFix64 {
            return self.priceOracle.price(ofToken: type)!
        }

        access(all) fun getLiquidationBonus(type: Type): UFix64 {
            for key in self.extensions.keys {
                if key.isSubtype(of: Type<@{IProtocolLiquidationProvider}>()) {
                    let extRef = &self.extensions[key] as &{IPoolExtension}?
                    if let provider = extRef as? &{IProtocolLiquidationProvider} {
                        let bonus = provider.getLiquidationBonus(tokenType: type)
                        if bonus > 0.0 {
                            return bonus
                        }
                    }
                }
            }
            return 0.0
        }

        // ==================== EXTENSION QUERIES ====================

        access(all) fun getTotalProtocolFeeRate(tokenType: Type): UFix64 {
            var total: UFix64 = 0.0
            for key in self.extensions.keys {
                if key.isSubtype(of: Type<@{IProtocolFeeCollector}>()) {
                    let extRef = &self.extensions[key] as &{IPoolExtension}?
                    if let collector = extRef as? &{IProtocolFeeCollector} {
                        total = total + collector.getRate(tokenType: tokenType)
                    }
                }
            }
            return total
        }

        access(all) fun collectAllProtocolFees(tokenType: Type) {
            for key in self.extensions.keys {
                if key.isSubtype(of: Type<@{IProtocolFeeCollector}>()) {
                    let extRef = &self.extensions[key] as auth(FCMEntitlements.EGovernance) &{IPoolExtension}?
                    if let collector = extRef as? auth(FCMEntitlements.EGovernance) &{IProtocolFeeCollector} {
                        collector.collect(tokenType: tokenType)
                    }
                }
            }
        }

        /// Update all token states: accrue interest and collect protocol fees
        access(all) fun update() {
            for tokenType in self.globalLedger.keys {
                // Update interest indices
                let tokenState = self.borrowUpdatedTokenState(type: tokenType)
                if let interestCurve = tokenState[FCMInterestRates.InterestCurveAttachment] {
                    interestCurve.updateRates(protocolFeeRate: self.getTotalProtocolFeeRate(tokenType: tokenType))
                }

                // Collect protocol fees
                self.collectAllProtocolFees(tokenType: tokenType)
            }
        }

        // ==================== POSITION OPERATIONS (IPoolParticipant) ====================

        access(FCMEntitlements.EParticipant) fun createPosition(
            funds: @{FungibleToken.Vault},
            issuanceSink: {DeFiActions.Sink},
            repaymentSource: {DeFiActions.Source}?,
            pushToDrawDownSink: Bool
        ): UInt64 {
            pre {
                self.globalLedger[funds.getType()] != nil: "Token type not supported"
            }

            let id = self._nextPositionIDAndIncrement()
            self._insertPosition(id: id, position: <-FCMPosition.createInternalPosition())

            emit PositionOpened(pid: id, poolUUID: self.uuid)

            let iPos = self.borrowPositionAuthorized(pid: id)
            iPos.setDrawDownSink(issuanceSink)
            if repaymentSource != nil {
                iPos.setTopUpSource(repaymentSource)
            }

            self.depositAndPush(pid: id, from: <-funds, pushToDrawDownSink: pushToDrawDownSink)
            return id
        }

        access(FCMEntitlements.EParticipant) fun depositToPosition(pid: UInt64, from: @{FungibleToken.Vault}) {
            self.depositAndPush(pid: pid, from: <-from, pushToDrawDownSink: false)
        }

        // ==================== POSITION MANAGEMENT ====================

        access(FCMEntitlements.EImplementation) fun depositAndPush(
            pid: UInt64,
            from: @{FungibleToken.Vault},
            pushToDrawDownSink: Bool
        ) {
            pre {
                self.positions[pid] != nil: "Invalid position ID"
                self.globalLedger[from.getType()] != nil: "Token type not supported"
            }

            if from.balance == 0.0 {
                Burner.burn(<-from)
                return
            }

            let type = from.getType()
            let position = self.borrowPositionAuthorized(pid: pid)
            let amount = from.balance
            let depositedUUID = from.uuid

            if self.reserves[type] == nil {
                self._setReserve(type: type, vault: <-from.createEmptyVault())
            }
            let reserveVault = self._borrowReserve(type: type)!

            self._recordDeposit(position: position, type: type, amount: UFix128(amount))
            reserveVault.deposit(from: <-from)

            if pushToDrawDownSink {
                self.rebalancePosition(pid: pid, force: true)
            }

            emit Deposited(
                pid: pid,
                poolUUID: self.uuid,
                vaultType: type,
                amount: amount,
                depositedUUID: depositedUUID
            )
        }

        access(FCMEntitlements.EImplementation) fun withdraw(pid: UInt64, amount: UFix64, type: Type): @{FungibleToken.Vault} {
            return <- self.withdrawAndPull(pid: pid, type: type, amount: amount, pullFromTopUpSource: false)
        }

        access(FCMEntitlements.EImplementation) fun withdrawAndPull(
            pid: UInt64,
            type: Type,
            amount: UFix64,
            pullFromTopUpSource: Bool
        ): @{FungibleToken.Vault} {
            pre {
                self.positions[pid] != nil: "Invalid position ID"
                self.globalLedger[type] != nil: "Token type not supported"
            }

            if amount == 0.0 {
                return <- DeFiActionsUtils.getEmptyVault(type)
            }

            let position = self.borrowPositionAuthorized(pid: pid)

            let topUpSource = position.topUpSource as auth(FungibleToken.Withdraw) &{DeFiActions.Source}?
            let topUpType = topUpSource?.getSourceType() ?? self.defaultToken

            let requiredDeposit = FCMPoolHealth.fundsRequiredForTargetHealthAfterWithdrawing(
                pool: &self as &{FCMPoolHealth.PoolHealthView},
                pid: pid,
                depositType: topUpType,
                targetHealth: position.minHealth,
                withdrawType: type,
                withdrawAmount: amount
            )

            var canWithdraw = false
            var usedTopUp = false

            if requiredDeposit == 0.0 {
                canWithdraw = true
            } else if pullFromTopUpSource {
                if let topUpSource = topUpSource {
                    let idealDeposit = FCMPoolHealth.fundsRequiredForTargetHealthAfterWithdrawing(
                        pool: &self as &{FCMPoolHealth.PoolHealthView},
                        pid: pid,
                        depositType: topUpType,
                        targetHealth: position.targetHealth,
                        withdrawType: type,
                        withdrawAmount: amount
                    )

                    let pulledVault <- topUpSource.withdrawAvailable(maxAmount: idealDeposit)
                    let pulledAmount = pulledVault.balance

                    if pulledAmount >= requiredDeposit {
                        self.depositAndPush(pid: pid, from: <-pulledVault, pushToDrawDownSink: false)
                        usedTopUp = pulledAmount > 0.0
                        canWithdraw = true
                    } else {
                        self.depositAndPush(pid: pid, from: <-pulledVault, pushToDrawDownSink: false)
                        usedTopUp = pulledAmount > 0.0
                    }
                }
            }

            if !canWithdraw {
                panic("Insufficient funds for withdrawal")
            }

            let reserveVault = self._borrowReserve(type: type)!

            self._recordWithdrawal(position: position, type: type, amount: UFix128(amount))

            let postHealth = FCMPoolHealth.positionHealth(pool: &self as &{FCMPoolHealth.PoolHealthView}, pid: pid)
            if !(usedTopUp && postHealth == 0.0) {
                assert(position.minHealth <= postHealth, message: "Position is overdrawn")
            }

            let withdrawn <- reserveVault.withdraw(amount: amount)

            emit Withdrawn(
                pid: pid,
                poolUUID: self.uuid,
                vaultType: type,
                amount: withdrawn.balance,
                withdrawnUUID: withdrawn.uuid
            )

            return <- withdrawn
        }

        access(FCMEntitlements.EImplementation) fun provideDrawDownSink(pid: UInt64, sink: {DeFiActions.Sink}?) {
            let position = self.borrowPositionAuthorized(pid: pid)
            position.setDrawDownSink(sink)
        }

        access(FCMEntitlements.EImplementation) fun provideTopUpSource(pid: UInt64, source: {DeFiActions.Source}?) {
            let position = self.borrowPositionAuthorized(pid: pid)
            position.setTopUpSource(source)
        }

        access(FCMEntitlements.EImplementation) fun rebalancePosition(pid: UInt64, force: Bool) {
            let position = self.borrowPositionAuthorized(pid: pid)
            let balanceSheet = FCMPoolHealth.getUpdatedBalanceSheet(pool: &self as &{FCMPoolHealth.PoolHealthView}, pid: pid)

            if !force && (position.minHealth <= balanceSheet.health && balanceSheet.health <= position.maxHealth) {
                return
            }

            if balanceSheet.health < position.targetHealth {
                if let topUpSource = position.topUpSource {
                    let topUpSource = topUpSource as auth(FungibleToken.Withdraw) &{DeFiActions.Source}
                    let idealDeposit = FCMPoolHealth.fundsRequiredForTargetHealth(
                        pool: &self as &{FCMPoolHealth.PoolHealthView},
                        pid: pid,
                        type: topUpSource.getSourceType(),
                        targetHealth: position.targetHealth
                    )

                    let pulledVault <- topUpSource.withdrawAvailable(maxAmount: idealDeposit)

                    emit Rebalanced(
                        pid: pid,
                        poolUUID: self.uuid,
                        atHealth: balanceSheet.health,
                        amount: pulledVault.balance,
                        fromUnder: true
                    )

                    self.depositAndPush(pid: pid, from: <-pulledVault, pushToDrawDownSink: false)
                }
            } else if balanceSheet.health > position.targetHealth {
                if let drawDownSink = position.drawDownSink {
                    let drawDownSink = drawDownSink as auth(FungibleToken.Withdraw) &{DeFiActions.Sink}
                    let sinkType = drawDownSink.getSinkType()
                    let idealWithdrawal = FCMPoolHealth.fundsAvailableAboveTargetHealth(
                        pool: &self as &{FCMPoolHealth.PoolHealthView},
                        pid: pid,
                        type: sinkType,
                        targetHealth: position.targetHealth
                    )

                    let sinkCapacity = drawDownSink.minimumCapacity()
                    let sinkAmount = (idealWithdrawal > sinkCapacity) ? sinkCapacity : idealWithdrawal

                    if sinkAmount > 0.0 && sinkType == Type<@MOET.Vault>() {
                        self._recordWithdrawal(position: position, type: Type<@MOET.Vault>(), amount: UFix128(sinkAmount))
                        let sinkVault <- self._borrowMOETMinter().mintTokens(amount: sinkAmount)

                        emit Rebalanced(
                            pid: pid,
                            poolUUID: self.uuid,
                            atHealth: balanceSheet.health,
                            amount: sinkVault.balance,
                            fromUnder: false
                        )

                        drawDownSink.depositCapacity(from: &sinkVault as auth(FungibleToken.Withdraw) &{FungibleToken.Vault})
                        if sinkVault.balance > 0.0 {
                            self.depositAndPush(pid: pid, from: <-sinkVault, pushToDrawDownSink: false)
                        } else {
                            Burner.burn(<-sinkVault)
                        }
                    }
                }
            }
        }

        // ==================== EXTENSION MANAGEMENT ====================

        access(FCMEntitlements.EImplementation) fun addExtension(_ extension: @{IPoolExtension}) {
            let extensionType = extension.getType()
            assert(self.extensions[extensionType] == nil, message: "Extension of this type already exists")
            self.extensions[extensionType] <-! extension
            emit ExtensionAdded(poolUUID: self.uuid, extensionType: extensionType.identifier)

            let extRef = &self.extensions[extensionType] as auth(FCMEntitlements.EImplementation) &{IPoolExtension}?
            extRef!.onRegistered(poolCap: self.getPoolCap())
        }

        access(FCMEntitlements.EImplementation) fun removeExtension(_ extensionType: Type): @{IPoolExtension} {
            let extRef = &self.extensions[extensionType] as auth(FCMEntitlements.EImplementation) &{IPoolExtension}?
                ?? panic("Extension not found")
            assert(extRef.canRemove(), message: "Extension cannot be removed: has outstanding balances or state")

            let ext <- self.extensions.remove(key: extensionType)!
            emit ExtensionRemoved(poolUUID: self.uuid, extensionType: extensionType.identifier)
            return <- ext
        }

        access(FCMEntitlements.EImplementation | FCMEntitlements.EGovernance) fun borrowExtension(_ extensionType: Type): auth(FCMEntitlements.EImplementation, FCMEntitlements.EGovernance) &{IPoolExtension}? {
            return &self.extensions[extensionType]
        }

        access(all) fun borrowExtensionPublic(_ extensionType: Type): &{IPoolExtension}? {
            return &self.extensions[extensionType]
        }

        // ==================== TOKEN STATE MANAGEMENT ====================

        access(all) fun borrowTokenState(type: Type): &FCMTokenState.TokenState? {
            return &self.globalLedger[type] as &FCMTokenState.TokenState?
        }

        access(all) fun borrowUpdatedTokenState(type: Type): &FCMTokenState.TokenState {
            let state = &self.globalLedger[type]! as &FCMTokenState.TokenState
            state[FCMInterestRates.InterestCurveAttachment]?.updateIndices()
            return state
        }

        access(FCMEntitlements.EImplementation) fun borrowUpdatedTokenStateAuthorized(type: Type): auth(Mutate) &FCMTokenState.TokenState {
            let state = &self.globalLedger[type]! as auth(Mutate) &FCMTokenState.TokenState
            state[FCMInterestRates.InterestCurveAttachment]?.updateIndices()
            return state
        }

        access(all) fun _setTokenState(tokenType: Type, state: FCMTokenState.TokenState) {
            self.globalLedger[tokenType] = state
        }

        access(all) fun _takeTokenState(tokenType: Type): FCMTokenState.TokenState? {
            return self.globalLedger.remove(key: tokenType)
        }

        /// Notify all extensions that a new token has been added
        access(all) fun notifyTokenAdded(tokenType: Type) {
            for extensionType in self.extensions.keys {
                let extRef = &self.extensions[extensionType] as auth(FCMEntitlements.EImplementation) &{IPoolExtension}?
                extRef?.onTokenAdded(tokenType: tokenType)
            }
        }

        access(all) fun _setPriceOracle(oracle: {DeFiActions.PriceOracle}) {
            self.priceOracle = oracle
        }

        // ==================== POSITION INTERNALS ====================

        access(FCMEntitlements.EImplementation) view fun borrowPositionAuthorized(pid: UInt64): auth(FCMEntitlements.EImplementation, FCMEntitlements.EPosition) &FCMPosition.InternalPosition {
            return &self.positions[pid] as auth(FCMEntitlements.EImplementation, FCMEntitlements.EPosition) &FCMPosition.InternalPosition?
                ?? panic("Invalid position ID")
        }

        access(self) fun _insertPosition(id: UInt64, position: @FCMPosition.InternalPosition) {
            self.positions[id] <-! position
        }

        access(self) fun _nextPositionIDAndIncrement(): UInt64 {
            let id = self.nextPositionID
            self.nextPositionID = self.nextPositionID + 1
            return id
        }

        // ==================== RESERVE MANAGEMENT ====================

        access(self) fun _setReserve(type: Type, vault: @{FungibleToken.Vault}) {
            self.reserves[type] <-! vault
        }

        /// Initialize a reserve for the given type if one doesn't exist
        /// Accessible to extensions with EImplementation entitlement
        access(FCMEntitlements.EImplementation) fun initReserveIfNeeded(type: Type, emptyVault: @{FungibleToken.Vault}) {
            if self.reserves[type] == nil {
                self._setReserve(type: type, vault: <-emptyVault)
            } else {
                destroy emptyVault
            }
        }

        access(all) fun _borrowReserve(type: Type): auth(FungibleToken.Withdraw) &{FungibleToken.Vault}? {
            return &self.reserves[type] as auth(FungibleToken.Withdraw) &{FungibleToken.Vault}?
        }

        // ==================== BALANCE RECORDING ====================

        access(self) fun _recordDeposit(
            position: auth(FCMEntitlements.EImplementation) &FCMPosition.InternalPosition,
            type: Type,
            amount: UFix128
        ) {
            let tokenState = self.borrowUpdatedTokenStateAuthorized(type: type)
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
            let creditIndex = interestAttachment.getCreditInterestIndex()
            let debitIndex = interestAttachment.getDebitInterestIndex()

            if position.balances[type] == nil {
                position.balances[type] = FCMPosition.InternalBalance(
                    direction: FCMTypes.BalanceDirection.Credit,
                    scaledBalance: 0.0
                )
            }

            let delta = position.balances[type]!.increase(amount: amount, creditIndex: creditIndex, debitIndex: debitIndex)
            tokenState.applyDelta(delta)
            interestAttachment.updateRates(protocolFeeRate: self.getTotalProtocolFeeRate(tokenType: type))
        }

        access(self) fun _recordWithdrawal(
            position: auth(FCMEntitlements.EImplementation) &FCMPosition.InternalPosition,
            type: Type,
            amount: UFix128
        ) {
            let tokenState = self.borrowUpdatedTokenStateAuthorized(type: type)
            let interestAttachment = tokenState[FCMInterestRates.InterestCurveAttachment]!
            let creditIndex = interestAttachment.getCreditInterestIndex()
            let debitIndex = interestAttachment.getDebitInterestIndex()

            if position.balances[type] == nil {
                position.balances[type] = FCMPosition.InternalBalance(
                    direction: FCMTypes.BalanceDirection.Credit,
                    scaledBalance: 0.0
                )
            }

            let delta = position.balances[type]!.decrease(amount: amount, creditIndex: creditIndex, debitIndex: debitIndex)
            tokenState.applyDelta(delta)
            interestAttachment.updateRates(protocolFeeRate: self.getTotalProtocolFeeRate(tokenType: type))
        }

        // ==================== INTERNAL UTILITIES ====================

        access(self) fun _borrowMOETMinter(): &MOET.Minter {
            return FlowCreditMarket.account.storage.borrow<&MOET.Minter>(from: MOET.AdminStoragePath)
                ?? panic("Could not borrow reference to internal MOET Minter resource")
        }
    }

    // ==================== PUBLIC METHODS ====================

    /// Creates a new Pool resource
    access(account) fun createPool(defaultToken: Type, priceOracle: {DeFiActions.PriceOracle}): @Pool {
        return <- create Pool(defaultToken: defaultToken, priceOracle: priceOracle)
    }

    // ==================== INIT ====================

    init() {
        self.PoolStoragePath = StoragePath(identifier: "flowCreditMarketPool_\(self.account.address)")!
        self.PoolFactoryPath = StoragePath(identifier: "flowCreditMarketPoolFactory_\(self.account.address)")!
        self.PoolPublicPath = PublicPath(identifier: "flowCreditMarketPool_\(self.account.address)")!
        self.PoolCapStoragePath = StoragePath(identifier: "flowCreditMarketPoolCap_\(self.account.address)")!
    }
}

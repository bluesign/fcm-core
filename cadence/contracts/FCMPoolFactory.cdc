import "DeFiActions"

import "FCMEntitlements"
import "FlowCreditMarket"
import "FCMGovernanceExt"
import "FCMLiquidationExt"
import "FCMStabilityFee"
import "FCMInsuranceFee"
import "FCMDepositLimiter"

/// FCMPoolFactory
///
/// Factory contract for creating FlowCreditMarket.Pool resources.
/// Handles pool creation, capability setup, and extension management.
///
access(all) contract FCMPoolFactory {

    // ==================== EVENTS ====================

    access(all) event PoolCreated(poolUUID: UInt64)

    // ==================== STORAGE PATHS ====================

    access(all) let PoolCapStoragePath: StoragePath

    // ==================== POOL FACTORY ====================

    /// Create a new pool, save it to storage, and set up the poolCap
    access(all) fun createPool(defaultToken: Type, priceOracle: {DeFiActions.PriceOracle}) {
        pre {
            self.account.storage.type(at: FlowCreditMarket.PoolStoragePath) == nil:
                "Storage collision - Pool has already been created"
            priceOracle.unitOfAccount() == defaultToken:
                "Price oracle must return prices in terms of the default token"
        }

        // Create pool
        let pool <- FlowCreditMarket.createPool(defaultToken: defaultToken, priceOracle: priceOracle)
        let poolUUID = pool.uuid

        // Save pool to storage
        self.account.storage.save(<-pool, to: FlowCreditMarket.PoolStoragePath)

        // Issue entitled capability for extensions
        let entitledCap = self.account.capabilities.storage.issue<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            FlowCreditMarket.PoolStoragePath
        )

        // Save the entitled cap for later use
        self.account.storage.save(entitledCap, to: self.PoolCapStoragePath)

        // Set poolCap on the pool itself
        let poolRef = self.account.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        )!
        poolRef.setPoolCap(entitledCap)

        // Publish public capability
        let publicCap = self.account.capabilities.storage.issue<&FlowCreditMarket.Pool>(FlowCreditMarket.PoolStoragePath)
        self.account.capabilities.unpublish(FlowCreditMarket.PoolPublicPath)
        self.account.capabilities.publish(publicCap, at: FlowCreditMarket.PoolPublicPath)

        // Auto-register all available extensions
        self.registerAllExtensions()

        emit PoolCreated(poolUUID: poolUUID)
    }

    /// Register all available extensions to the pool
    access(self) fun registerAllExtensions() {
        let pool = self.borrowPool()

        // Add Governance Extension
        let govExt <- FCMGovernanceExt.createExtension()
        pool.addExtension(<-govExt)

        // Add Liquidation Extension
        let liqExt <- FCMLiquidationExt.createExtension()
        pool.addExtension(<-liqExt)

        // Add Stability Fee Extension
        let stabExt <- FCMStabilityFee.createExtension()
        pool.addExtension(<-stabExt)

        // Add Insurance Fee Extension
        let insExt <- FCMInsuranceFee.createExtension()
        pool.addExtension(<-insExt)

        // Add Deposit Limiter Extension
        let depExt <- FCMDepositLimiter.createExtension()
        pool.addExtension(<-depExt)
    }

    /// Borrow the pool reference with EImplementation entitlement
    access(self) fun borrowPool(): auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool {
        return self.account.storage.borrow<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>(
            from: FlowCreditMarket.PoolStoragePath
        ) ?? panic("Pool not found")
    }

    /// Get the stored pool capability
    access(self) fun getPoolCap(): Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool> {
        return self.account.storage.copy<Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>>(
            from: self.PoolCapStoragePath
        ) ?? panic("Pool capability not found")
    }

    // ==================== VIEW FUNCTIONS ====================

    /// Check if pool exists
    access(all) view fun poolExists(): Bool {
        return self.account.storage.type(at: FlowCreditMarket.PoolStoragePath) != nil
    }

    /// Check if pool has a specific extension
    access(all) fun poolHasExtension(_ extensionType: Type): Bool {
        if let poolRef = self.account.storage.borrow<&FlowCreditMarket.Pool>(from: FlowCreditMarket.PoolStoragePath) {
            return poolRef.hasExtension(extensionType)
        }
        return false
    }

    // ==================== INIT ====================

    init() {
        self.PoolCapStoragePath = /storage/FCMPoolCap
    }
}

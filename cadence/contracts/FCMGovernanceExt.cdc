import "FungibleToken"
import "DeFiActions"
import "DeFiActionsUtils"

import "FCMEntitlements"
import "FCMInterestRates"
import "FCMTokenState"
import "FlowCreditMarket"

/// FCMGovernanceExt
///
/// Extension providing governance functions for FlowCreditMarket.Pool.
/// Manages token configuration, interest curves, and oracle settings.
///
access(all) contract FCMGovernanceExt {

    // ==================== EVENTS ====================

    access(all) event InterestCurveUpdated(poolUUID: UInt64, tokenType: String, curveType: String)

    access(all) event PriceOracleUpdated(poolUUID: UInt64, newOracleType: String)

    access(all) event SupportedTokenAdded(poolUUID: UInt64, tokenType: String)

    access(all) event CollateralFactorUpdated(poolUUID: UInt64, tokenType: String, factor: UFix64)

    access(all) event BorrowFactorUpdated(poolUUID: UInt64, tokenType: String, factor: UFix64)

    // ==================== EXTENSION RESOURCE ====================

    /// GovernanceExtension
    ///
    /// Resource providing governance operations for a Pool.
    access(all) resource GovernanceExtension: FlowCreditMarket.IPoolExtension {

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
        /// Governance extension has no TokenState attachments to add.
        access(FCMEntitlements.EImplementation) fun onRegistered(poolCap: Capability<auth(FCMEntitlements.EImplementation) &FlowCreditMarket.Pool>) {
            self.poolCap = poolCap
        }

        /// Called when a new token is added to the pool.
        /// Governance extension doesn't have per-token attachments.
        access(FCMEntitlements.EImplementation) fun onTokenAdded(tokenType: Type) {
            // No-op: governance doesn't have per-token attachments
        }

        /// Governance extension has no balances, can always be removed
        access(FCMEntitlements.EImplementation) view fun canRemove(): Bool {
            return true
        }

        // ==================== GOVERNANCE FUNCTIONS ====================

        /// Add a new supported token to the pool
        access(FCMEntitlements.EGovernance) fun addSupportedToken(
            tokenType: Type,
            collateralFactor: UFix64,
            borrowFactor: UFix64,
            interestCurve: {FCMInterestRates.InterestCurve}
        ) {
            pre {
                tokenType.isSubtype(of: Type<@{FungibleToken.Vault}>()): "Invalid token type"
                collateralFactor > 0.0 && collateralFactor <= 1.0: "Collateral factor must be between 0 and 1"
                borrowFactor > 0.0 && borrowFactor <= 1.0: "Borrow factor must be between 0 and 1"
                DeFiActionsUtils.definingContractIsFungibleToken(tokenType): "Invalid token contract definition"
            }

            let pool = self.borrowPool()
            assert(pool.globalLedger[tokenType] == nil, message: "Token type already supported")

            // Create token state with interest curve and risk params attachments
            let tokenStateBase = FCMTokenState.TokenState(tokenType: tokenType)
            let withInterest = attach FCMInterestRates.InterestCurveAttachment(interestCurve) to tokenStateBase
            let configuredTokenState = attach FCMTokenState.RiskParamsAttachment(
                collateralFactor: collateralFactor,
                borrowFactor: borrowFactor
            ) to withInterest
            pool._setTokenState(tokenType: tokenType, state: configuredTokenState)

            // Notify all extensions about the new token
            pool.notifyTokenAdded(tokenType: tokenType)

            emit SupportedTokenAdded(poolUUID: pool.uuid, tokenType: tokenType.identifier)
        }

        /// Set interest curve for a token
        access(FCMEntitlements.EGovernance) fun setInterestCurve(tokenType: Type, interestCurve: {FCMInterestRates.InterestCurve}) {
            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tsRef = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let interestAttachment = tsRef[FCMInterestRates.InterestCurveAttachment]
                ?? panic("InterestCurveAttachment missing")
            interestAttachment.setCurve(interestCurve, protocolFeeRate: pool.getTotalProtocolFeeRate(tokenType: tokenType))

            emit InterestCurveUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                curveType: interestCurve.getType().identifier
            )
        }

        /// Set collateral factor for a token
        access(FCMEntitlements.EGovernance) fun setCollateralFactor(tokenType: Type, factor: UFix64) {
            pre {
                factor > 0.0 && factor <= 1.0: "Collateral factor must be between 0 and 1"
            }

            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let riskParams = tokenState[FCMTokenState.RiskParamsAttachment]
                ?? panic("RiskParamsAttachment not found")
            riskParams.setCollateralFactor(factor)

            emit CollateralFactorUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                factor: factor
            )
        }

        /// Set borrow factor for a token
        access(FCMEntitlements.EGovernance) fun setBorrowFactor(tokenType: Type, factor: UFix64) {
            pre {
                factor > 0.0 && factor <= 1.0: "Borrow factor must be between 0 and 1"
            }

            let pool = self.borrowPool()
            assert(pool.isTokenSupported(tokenType: tokenType), message: "Unsupported token type")

            let tokenState = pool.borrowUpdatedTokenStateAuthorized(type: tokenType)
            let riskParams = tokenState[FCMTokenState.RiskParamsAttachment]
                ?? panic("RiskParamsAttachment not found")
            riskParams.setBorrowFactor(factor)

            emit BorrowFactorUpdated(
                poolUUID: pool.uuid,
                tokenType: tokenType.identifier,
                factor: factor
            )
        }

        /// Set the price oracle
        access(FCMEntitlements.EGovernance) fun setPriceOracle(newOracle: {DeFiActions.PriceOracle}) {
            let pool = self.borrowPool()
            assert(newOracle.unitOfAccount() == pool.defaultToken, message: "Price oracle must return prices in terms of the pool's default token")

            pool._setPriceOracle(oracle: newOracle)

            emit PriceOracleUpdated(poolUUID: pool.uuid, newOracleType: newOracle.getType().identifier)
        }
    }

    /// Create a new GovernanceExtension
    access(account) fun createExtension(): @GovernanceExtension {
        return <- create GovernanceExtension()
    }

    init() {}
}

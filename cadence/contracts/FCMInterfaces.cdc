import "FungibleToken"
import "FCMEntitlements"

/// FCMInterfaces
///
/// Core interfaces shared across all FlowCreditMarket modules.
/// This contract defines the foundational building blocks for the modular architecture.
///
access(all) contract FCMInterfaces {

    // ==================== INTERFACES ====================

    /// PriceOracleReader
    ///
    /// Interface for reading price data.
    /// Abstracts the price oracle for pure calculations.
    access(all) struct interface PriceOracleReader {
        access(all) view fun price(ofToken: Type): UFix64?
        access(all) view fun unitOfAccount(): Type
    }
}

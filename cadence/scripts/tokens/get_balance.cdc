import "FungibleToken"
import "MOET"
import "FlowToken"

/// Returns the balance of a fungible token for a given address
///
/// @param address: The address of the account to check
/// @param vaultIdentifier: The Type identifier of the token vault (e.g., "A.0x07.MOET.Vault")
/// @return The balance of the token, or nil if the vault doesn't exist
access(all)
fun main(address: Address, vaultIdentifier: String): UFix64? {
    let account = getAccount(address)

    // Check for MOET
    if vaultIdentifier == Type<@MOET.Vault>().identifier {
        let vaultRef = account.capabilities.borrow<&MOET.Vault>(MOET.VaultPublicPath)
        return vaultRef?.balance
    }

    // Check for FlowToken
    if vaultIdentifier == Type<@FlowToken.Vault>().identifier {
        let vaultRef = account.capabilities.borrow<&FlowToken.Vault>(/public/flowTokenBalance)
        return vaultRef?.balance
    }

    return nil
}

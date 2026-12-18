import Foundation
import OrganaiserCore
import Security
import Testing

/// Keychain failures reach the user as readable messages, never as "KeychainError error 1".
struct KeychainErrorTests {
    @Test func aBuildWithoutKeychainAccessSaysWhyKeysCannotBeKept() {
        let error: any Error = KeychainError(status: errSecMissingEntitlement)

        #expect(error.localizedDescription == """
            This build of Organaiser cannot use the Keychain, so it cannot keep API keys. \
            Unsigned builds (for example from run.sh) have no Keychain access; use a signed build.
            """)
    }

    @Test func otherKeychainFailuresNameTheKeychainAndTheReason() {
        let error: any Error = KeychainError(status: errSecInteractionNotAllowed)

        #expect(error.localizedDescription.hasPrefix("The Keychain could not be used: "))
        #expect(!error.localizedDescription.contains("KeychainError"))
    }
}

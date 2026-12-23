import CloudKit
import Foundation

/// A sync error that does not go away by itself, in words for the user.
public struct SyncProblem: Hashable, Sendable {
    public let message: String

    init(message: String) {
        self.message = message
    }

    /// nil for errors the engine retries by itself.
    init?(uploadError error: any Error) {
        guard !Self.isTemporary(error) else { return nil }
        switch (error as? CKError)?.code {
        case .quotaExceeded:
            message = "Your iCloud storage is full. New changes stay on this device until you free up space."
        case .limitExceeded, .assetFileNotFound:
            message = "An item is too large for iCloud and stays on this device only."
        case .permissionFailure, .managedAccountRestricted:
            message = "Your iCloud account does not allow Organaiser to save. New changes stay on this device."
        case .incompatibleVersion:
            message = "Update Organaiser to keep syncing. New changes stay on this device until then."
        default:
            message = "iCloud did not accept some changes. They stay on this device and are sent again later. "
                + "(\(error.localizedDescription))"
        }
    }

    /// nil for errors the engine retries by itself.
    init?(fetchError error: any Error) {
        guard !Self.isTemporary(error) else { return nil }
        switch (error as? CKError)?.code {
        case .zoneNotFound, .userDeletedZone, .changeTokenExpired, .partialFailure:
            // Handled by the engine and its events.
            return nil
        case .incompatibleVersion:
            message = "Update Organaiser to keep syncing."
        default:
            message = "Changes from your other devices could not be fetched. (\(error.localizedDescription))"
        }
    }

    static func localFile(_ error: any Error) -> SyncProblem {
        SyncProblem(message: "Synced changes could not be saved on this device. (\(error.localizedDescription))")
    }

    /// The file of the builds that did not sync could not be read.
    static func localFileImport(_ file: URL, _ error: any Error) -> SyncProblem {
        SyncProblem(message: "The Tasks from before iCloud sync could not be read from \(file.lastPathComponent). "
            + "The file was left as it is. (\(error.localizedDescription))")
    }

    /// What the account the user left never got could not be kept.
    static func setAside(_ error: any Error) -> SyncProblem {
        SyncProblem(message: "Changes that had not reached iCloud could not be kept for your account. "
            + "(\(error.localizedDescription))")
    }

    /// The same after signing out only: the data is still here (`SyncFile.keptFor`).
    static func keptAfterSignOut(_ error: any Error) -> SyncProblem {
        SyncProblem(message: "Changes that had not reached iCloud could not be set aside, so the data of your account "
            + "stays on this device until you sign in to iCloud again. (\(error.localizedDescription))")
    }

    static func setAsideUnreadable(_ file: URL, _ error: any Error) -> SyncProblem {
        SyncProblem(message: "Changes from before you signed out of iCloud could not be read from "
            + "\(file.lastPathComponent). The file was left as it is. (\(error.localizedDescription))")
    }

    static let unsupportedRecord = SyncProblem(
        message: "Some changes could not be prepared for iCloud. They stay on this device and are sent again later.")

    static let unreadableRecord = SyncProblem(
        message: "Some changes from your other devices need a newer version of Organaiser. Update it on this device.")

    /// Network, service and account states that pass; signed out of iCloud is a choice, not a problem.
    private static func isTemporary(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        guard let error = error as? CKError else { return false }
        return switch error.code {
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy,
             .notAuthenticated, .accountTemporarilyUnavailable, .operationCancelled, .serverResponseLost: true
        default: false
        }
    }
}

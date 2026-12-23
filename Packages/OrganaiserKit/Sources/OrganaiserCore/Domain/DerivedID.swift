import CryptoKit
import Foundation

extension UUID {
    /// An id worked out from other ids, for records that several devices make on their own: each device gets
    /// the same id, so the records meet as one when they sync. The order of `ids` counts.
    ///
    /// It is a UUID of version 8, so it is never the same as one made by `UUID()` (version 4).
    /// Stored ids depend on this: the way it is worked out must never change.
    init(derivedFrom ids: [UUID]) {
        let bytes = ids.flatMap { id in withUnsafeBytes(of: id.uuid) { Array($0) } }
        var digest = Array(SHA256.hash(data: Data(bytes)).prefix(16))
        digest[6] = digest[6] & 0x0F | 0x80
        digest[8] = digest[8] & 0x3F | 0x80
        self = digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// An id worked out from text, to be a part of another one. It must never change either.
    init(derivedFrom text: String) {
        let digest = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        self = digest.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// Whether `init(derivedFrom:)` made the id.
    var isDerived: Bool { uuid.6 >> 4 == 8 }
}

import CloudKit
import Foundation

/// Puts the long texts of a CloudKit record into a file next to it (a `CKAsset`), because CloudKit takes at most 1 MB
/// per record without its files. Only a record type with `Schema.largeValues` has one, e.g. the Activity log entry of
/// a change of hundreds of Tasks.
enum LargeValues {
    /// A record with more text than this gets a file.
    static let limit = 100_000
    /// Shorter texts stay in their fields.
    private static let shortest = 5_000

    /// Moves long texts out of `values` (by field) when they are too much for a record; nil when they are not.
    static func moveToFile(
        from values: inout [String: any CKRecordValue], of recordID: CKRecord.ID
    ) throws -> CKAsset? {
        let texts = values.compactMapValues { $0 as? String }
        guard texts.values.reduce(0, { $0 + $1.utf8.count }) > limit else { return nil }
        let long = texts.filter { $0.value.utf8.count > shortest }
        let data = try (JSONEncoder().encode(long) as NSData).compressed(using: .zlib) as Data
        let file = file(of: recordID)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        for field in long.keys { values[field] = nil }
        return CKAsset(fileURL: file)
    }

    /// The texts in the file, by field.
    static func read(_ asset: CKAsset) throws -> [String: String] {
        guard let file = asset.fileURL else { throw CocoaError(.fileNoSuchFile) }
        let data = try (Data(contentsOf: file) as NSData).decompressed(using: .zlib) as Data
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    /// Call when CloudKit has the record, or did not take it: the next try writes the file again.
    static func removeFile(of recordID: CKRecord.ID) {
        try? FileManager.default.removeItem(at: file(of: recordID))
    }

    private static func file(of recordID: CKRecord.ID) -> URL {
        FileManager.default.temporaryDirectory.appending(path: "com.dk2la.organaiser.uploads")
            .appending(path: recordID.recordName)
    }
}

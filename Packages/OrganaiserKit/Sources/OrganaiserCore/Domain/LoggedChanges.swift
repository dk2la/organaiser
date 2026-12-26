import Foundation

/// The record changes of an Activity log entry. Those that come from the database stay packed until someone asks for
/// them: hardly any are ever looked at again, and unpacking all of them made up most of a launch.
struct LoggedChanges: Hashable, Sendable {
    private enum Content: Sendable {
        case open([RecordChange])
        case packed(PackedChanges)
    }

    private var content: Content

    init(_ changes: [RecordChange]) { content = .open(changes) }

    init(_ packed: PackedChanges) { content = .packed(packed) }

    /// None when what is stored cannot be read (see `read`).
    var all: [RecordChange] { (try? read()) ?? [] }

    /// Throws when what is stored cannot be read. Whoever writes them somewhere else has to know.
    func read() throws -> [RecordChange] {
        switch content {
        case .open(let changes): changes
        case .packed(let packed): try packed.open()
        }
    }

    /// What was changed, without unpacking anything.
    var marks: [ChangeMark] {
        switch content {
        case .open(let changes): changes.compactMap(ChangeMark.init)
        case .packed(let packed): packed.marks
        }
    }

    /// To store them. They are unpacked for it only if they were never packed.
    func packed() throws -> PackedChanges {
        switch content {
        case .open(let changes): try PackedChanges(changes)
        case .packed(let packed): packed
        }
    }

    static func == (lhs: LoggedChanges, rhs: LoggedChanges) -> Bool {
        if case .packed(let mine) = lhs.content, case .packed(let theirs) = rhs.content, mine.data == theirs.data {
            return true
        }
        return lhs.all == rhs.all
    }

    func hash(into hasher: inout Hasher) { hasher.combine(marks) }
}

/// Record changes as the database stores them: JSON, compressed when that makes it shorter.
final class PackedChanges: Sendable {
    let marks: [ChangeMark]
    let data: Data

    private enum Packing: UInt8 {
        case json = 0
        case lzfse = 1
    }

    init(marks: [ChangeMark], data: Data) {
        self.marks = marks
        self.data = data
    }

    convenience init(_ changes: [RecordChange]) throws {
        let json = try JSONEncoder().encode(changes)
        let compressed = try? (json as NSData).compressed(using: .lzfse) as Data
        let data: Data
        if let compressed, compressed.count < json.count {
            data = Data([Packing.lzfse.rawValue]) + compressed
        } else {
            data = Data([Packing.json.rawValue]) + json
        }
        self.init(marks: changes.compactMap(ChangeMark.init), data: data)
    }

    func open() throws -> [RecordChange] {
        guard let packing = data.first.flatMap(Packing.init) else { throw CocoaError(.fileReadCorruptFile) }
        let content = data.dropFirst()
        let json = switch packing {
        case .json: content
        case .lzfse: try (Data(content) as NSData).decompressed(using: .lzfse) as Data
        }
        return try JSONDecoder().decode([RecordChange].self, from: json)
    }
}

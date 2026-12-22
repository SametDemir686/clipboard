import Foundation
import SQLite3

struct Row: Codable, Identifiable {
    let id: UUID
    let date: Date
    let title: String
    let kind: Clip.Kind
    let source: String
    let search: String
    let shared: Bool
    // Prefer original cell values. nil means OCR pending, "" means no text.
    var recognizedText: String?

    func matches(_ query: String) -> Bool {
        query.isEmpty || search.localizedStandardContains(query) ||
            recognizedText?.localizedStandardContains(query) == true
    }
    func matchingLine(_ query: String) -> String? {
        guard !query.isEmpty, let text = recognizedText,
              let range = text.localizedStandardRange(of:query) else { return nil }
        let before = text[..<range.lowerBound].suffix(18)
        let prefix = before.lastIndex(of:"\n").map { before[before.index(after:$0)...] } ?? before
        let suffix = text[range.lowerBound...].prefix(90).prefix { !$0.isNewline }
        return (prefix.count == 18 ? "…" : "") + prefix + suffix
    }

    init(_ clip: Clip) {
        id = clip.id
        date = clip.date
        title = clip.title
        kind = clip.kind
        source = clip.source
        search = [title,clip.text ?? "",clip.url ?? "",source,kind.rawValue].joined(separator:" ")
        shared = clip.canSync
        recognizedText = clip.cellText
    }
}

// Each executor owns a separate SQLite connection. Keep images out of list queries.
final class History {
    private var db: OpaquePointer?
    private let failure = Problem("Geçmiş veritabanı okunamadı veya yazılamadı.")
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    init(at directory: URL) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard sqlite3_open(directory.appendingPathComponent("history.sqlite").path,&db) == SQLITE_OK else { throw failure }
        sqlite3_busy_timeout(db,3000)
        try run("PRAGMA secure_delete = ON")
        try run("CREATE TABLE IF NOT EXISTS clips (id TEXT PRIMARY KEY, stamp REAL, hash TEXT UNIQUE, summary BLOB, payload BLOB, shared INTEGER)")
        try run("CREATE TABLE IF NOT EXISTS seen (id TEXT PRIMARY KEY)")
        try run("CREATE TABLE IF NOT EXISTS deleted (id TEXT PRIMARY KEY)")
        try run("CREATE TABLE IF NOT EXISTS sharedIDs (id TEXT PRIMARY KEY)")
        try upgradeSpreadsheetSummaries()
    }
    deinit { sqlite3_close(db) }

    // Earlier builds ran OCR even when the clipboard included the original cells.
    // Rewrite only the local text index, leaving payloads and sync IDs intact.
    private func upgradeSpreadsheetSummaries() throws {
        var version: Int32 = 0
        try run("PRAGMA user_version") { version = sqlite3_column_int($0,0) }
        guard version == 0 else { return }
        try transaction {
            for row in try rows() where row.kind == .image &&
                (row.source.localizedCaseInsensitiveContains("Excel") || row.search.contains("\t")) {
                if let cells = try clip(row.id).cellText, row.recognizedText != cells {
                    try saveRecognizedText(cells,for:row)
                }
            }
            try run("PRAGMA user_version = 1")
        }
    }

    private func run(_ sql: String, _ args: [Any] = [], row: ((OpaquePointer) throws -> Void)? = nil) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK, let stmt else { throw failure }
        defer { sqlite3_finalize(stmt) }
        for (i,arg) in args.enumerated() {
            let n = Int32(i+1)
            let result: Int32
            switch arg {
            case let s as String: result = sqlite3_bind_text(stmt,n,s,-1,transient)
            case let d as Double: result = sqlite3_bind_double(stmt,n,d)
            case let bytes as Data:
                result = bytes.withUnsafeBytes { sqlite3_bind_blob(stmt,n,$0.baseAddress,Int32($0.count),transient) }
            default: throw failure
            }
            guard result == SQLITE_OK else { throw failure }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_DONE: return
            case SQLITE_ROW: try row?(stmt)
            default: throw failure
            }
        }
    }
    private func transaction(_ block: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do { try block(); try run("COMMIT") }
        catch { try? run("ROLLBACK"); throw error }
    }
    private func decode<T: Decodable>(_ stmt: OpaquePointer) throws -> T {
        guard let bytes = sqlite3_column_blob(stmt,0) else { throw failure }
        return try PropertyListDecoder().decode(T.self, from:Data(bytes:bytes,count:Int(sqlite3_column_bytes(stmt,0))))
    }
    func rows() throws -> [Row] {
        var rows = [Row]()
        try run("SELECT summary FROM clips ORDER BY stamp DESC, id DESC") { rows.append(try self.decode($0)) }
        return rows
    }
    func clip(_ id: UUID) throws -> Clip {
        var clip: Clip?
        try run("SELECT payload FROM clips WHERE id=?", [id.uuidString]) { clip = try self.decode($0) }
        guard let clip else { throw failure }
        return clip
    }
    func saveRecognizedText(_ text: String, for row: Row) throws {
        guard row.kind == .image else { return }
        var updated = row
        updated.recognizedText = text
        // If the user deleted or replaced the image during OCR, don't recreate it.
        try run("UPDATE clips SET summary=? WHERE id=?",
                [try PropertyListEncoder().encode(updated),row.id.uuidString])
    }
    func ids(deleted: Bool) throws -> Set<UUID> {
        var ids = Set<UUID>()
        try run(deleted ? "SELECT id FROM deleted" : "SELECT id FROM seen") {
            if let value = UUID(uuidString:String(cString:sqlite3_column_text($0,0))) { ids.insert(value) }
        }
        return ids
    }
    func insert(_ clip: Clip) throws {
        var row = Row(clip)
        let key = clip.id.uuidString, hash = clip.fingerprint
        let stamp = clip.date.timeIntervalSince1970
        try transaction {
            if row.shared { try run("INSERT OR IGNORE INTO seen VALUES (?)",[key]) }
            var newer = false
            try run("SELECT 1 FROM clips WHERE hash=? AND (stamp,id) >= (?,?)",[hash,stamp,key]) { _ in newer = true }
            if newer {
                if row.shared { try run("INSERT OR IGNORE INTO deleted SELECT id FROM sharedIDs WHERE id=?",[key]) }
                return
            }
            if row.kind == .image && row.recognizedText == nil {
                try run("SELECT summary FROM clips WHERE hash=?", [hash]) { stmt in
                    let previous: Row = try self.decode(stmt)
                    row.recognizedText = previous.recognizedText
                }
            }
            try run("INSERT OR IGNORE INTO deleted SELECT id FROM clips WHERE hash=? AND shared=1 AND id<>? AND id IN sharedIDs",[hash,key])
            let encoder = PropertyListEncoder()
            try run("INSERT OR REPLACE INTO clips VALUES (?,?,?,?,?,?)",
                    [key,stamp,hash,try encoder.encode(row),try encoder.encode(clip),row.shared ? 1.0 : 0.0])
            // Local capacity eviction must not delete a remote item on other Macs.
            try run("DELETE FROM clips WHERE id IN (SELECT id FROM clips ORDER BY stamp DESC,id DESC LIMIT -1 OFFSET 100)")
        }
    }
    func markShared(_ id: UUID) throws {
        try run("INSERT OR IGNORE INTO sharedIDs VALUES (?)",[id.uuidString])
    }
    func remove(_ id: UUID, fromRemote: Bool = false) throws {
        try transaction {
            let args = [id.uuidString]
            if fromRemote {
                try run("INSERT OR IGNORE INTO seen VALUES (?)",args)
                try run("DELETE FROM sharedIDs WHERE id=?",args)
            } else {
                try run("INSERT OR IGNORE INTO deleted SELECT id FROM sharedIDs WHERE id=?",args)
            }
            try run("DELETE FROM clips WHERE id=?",args)
        }
    }
    func clear() throws {
        try transaction {
            try run("INSERT OR IGNORE INTO deleted SELECT id FROM sharedIDs")
            try run("DELETE FROM clips")
        }
    }
}

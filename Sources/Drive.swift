import Foundation
import CryptoKit

// Immutable ciphertext per change. The authenticated deletion marker wins
// even when a stale copy of the original file arrives later.
struct Drive {
    let folder: URL
    let key: SymmetricKey
    private let fm = FileManager.default
    private var marker: URL { folder.appendingPathComponent("Pano-v1.keycheck") }
    private struct Header: Codable { let version: Int }
    private struct Removal: Codable { let id: UUID }
    private var cache: [UUID:Date] = [:]
    private var removals: Set<UUID> = []

    init(folder: URL, key: SymmetricKey, create: Bool) throws {
        self.folder = folder
        self.key = key
        if create {
            guard try fm.contentsOfDirectory(atPath:folder.path).allSatisfy({ $0 == ".DS_Store" }) else {
                throw Problem("Yeni eşitleme için boş bir klasör seç.")
            }
            try Sealed.encode(Header(version:1),key:key,domain:"Pano-v1").write(to:marker,options:.withoutOverwriting)
        }
        try check()
    }
    private func check() throws {
        let header: Header = try Sealed.decode(read(marker),key:key,domain:"Pano-v1")
        guard header.version == 1 else { throw Problem("Klasör sürümü uyumsuz.") }
    }
    private func read(_ url: URL) throws -> Data {
        if let values = try? url.resourceValues(forKeys:[.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try fm.startDownloadingUbiquitousItem(at:url)
            throw Problem("iCloud indirmesi bekleniyor.")
        }
        return try Data(contentsOf:url)
    }
    private func file(_ id: UUID, _ suffix: String) -> URL {
        folder.appendingPathComponent(id.uuidString).appendingPathExtension(suffix)
    }
    private func write<T: Encodable>(_ value: T, _ url: URL) throws {
        let data = try Sealed.encode(value,key:key,domain:url.lastPathComponent)
        let temp = folder.appendingPathComponent("."+UUID().uuidString+".tmp")
        try data.write(to:temp,options:.withoutOverwriting)
        defer { try? fm.removeItem(at:temp) }
        try fm.moveItem(at:temp,to:url)
    }
    private mutating func retire(_ id: UUID) throws {
        if !removals.contains(id) {
            try write(Removal(id:id),file(id,"gone"))
            removals.insert(id)
        }
        let path = file(id,"pano")
        if fm.fileExists(atPath:path.path) { try fm.removeItem(at:path) }
        cache[id] = nil
    }
    mutating func reconcile(_ history: History) throws {
        try check()
        let paths = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        func names(_ suffix: String) -> Set<UUID> {
            Set(paths.filter { $0.pathExtension == suffix }.compactMap { UUID(uuidString:$0.deletingPathExtension().lastPathComponent) })
        }
        let gone = names("gone"), live = names("pano")
        for id in gone.subtracting(removals) {
            let path = file(id,"gone")
            let record: Removal = try Sealed.decode(read(path),key:key,domain:path.lastPathComponent)
            guard record.id == id else { throw Problem("Geçersiz kayıt.") }
            try history.remove(id,fromRemote:true)
            removals.insert(id)
        }
        let deleted = try history.ids(deleted:true)
        for id in deleted.subtracting(removals).union(live.intersection(removals)) {
            try retire(id)
            try history.remove(id,fromRemote:true)
        }
        let seen = try history.ids(deleted:false)
        for id in live.subtracting(removals) where cache[id] == nil {
            let path = file(id,"pano")
            let clip: Clip = try Sealed.decode(read(path),key:key,domain:path.lastPathComponent)
            guard clip.id == id, clip.canSync else { throw Problem("Geçersiz içerik.") }
            try history.markShared(id)
            if !seen.contains(id) { try history.insert(clip) }
            cache[id] = clip.date
        }
        for row in try history.rows() where row.shared && !live.contains(row.id) && !removals.contains(row.id) {
            try history.markShared(row.id)
            let clip = try history.clip(row.id)
            guard clip.canSync else { continue }
            try write(clip,file(row.id,"pano"))
            cache[row.id] = row.date
        }
        let ordered = cache.sorted { $0.value == $1.value ? $0.key.uuidString > $1.key.uuidString : $0.value > $1.value }
        for (id,_) in ordered.dropFirst(100) {
            try retire(id)
            try history.remove(id,fromRemote:true)
        }
    }
}

actor SyncWorker {
    private var drive: Drive?
    func update(folder: URL, key: SymmetricKey, local: URL) throws {
        if drive?.folder != folder || drive?.key != key { drive = try Drive(folder:folder,key:key,create:false) }
        try drive?.reconcile(History(at:local))
    }
}

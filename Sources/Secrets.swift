import CryptoKit
import LocalAuthentication
import Security
import Foundation

enum Keychain {
    private static func query(_ account: String) -> [CFString:Any] {
        [kSecClass:kSecClassGenericPassword, kSecAttrService:"local.sametdemir.Pano.v1", kSecAttrAccount:account]
    }
    static func load(_ account: String) throws -> Data? {
        var q = query(account)
        q[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Problem("Anahtar Zinciri kaydı okunamadı (\(status)).") }
        return data
    }
    static func store(_ account: String, _ data: Data, update: Bool = false) throws {
        var q = query(account)
        let status: OSStatus
        if update {
            status = SecItemUpdate(q as CFDictionary,[kSecValueData:data] as CFDictionary)
        } else {
            q[kSecValueData] = data
            status = SecItemAdd(q as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw Problem("Anahtar Zinciri kaydı yazılamadı (\(status)).") }
    }
}

struct Credential: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var user = ""
    var password = ""
}

enum Sealed {
    static func encode<T: Encodable>(_ value: T, key: SymmetricKey, domain: String) throws -> Data {
        let data = try PropertyListEncoder().encode(value)
        guard let sealed = try AES.GCM.seal(data,using:key,authenticating:Data(domain.utf8)).combined else {
            throw Problem("Şifreleme başarısız.")
        }
        return sealed
    }
    static func decode<T: Decodable>(_ data: Data, key: SymmetricKey, domain: String) throws -> T {
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined:data), using:key, authenticating:Data(domain.utf8))
        return try PropertyListDecoder().decode(T.self,from:plain)
    }
}

// The login keychain holds only ciphertext and the device-bound key representation.
// The peer private key is discarded. Unlock requires a fresh, user-authorized SEP operation.
final class Vault {
    private struct Envelope: Codable {
        let device: Data
        let peer: Data
        var ciphertext: Data
    }
    private static let account = "vault.v1"
    private let key: SymmetricKey
    private var envelope: Envelope
    private(set) var entries: [Credential]

    init(context: LAContext) throws {
        guard SecureEnclave.isAvailable else { throw Problem("Bu Mac’te Secure Enclave kullanılamıyor.") }
        typealias PrivateKey = SecureEnclave.P256.KeyAgreement.PrivateKey
        let device: PrivateKey
        let peer: P256.KeyAgreement.PublicKey
        let existing = try Keychain.load(Self.account)
        if let existing {
            let value = try PropertyListDecoder().decode(Envelope.self,from:existing)
            device = try PrivateKey(dataRepresentation:value.device, authenticationContext:context)
            peer = try P256.KeyAgreement.PublicKey(x963Representation:value.peer)
            envelope = value
        } else {
            guard let access = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                                                              [.userPresence,.privateKeyUsage],nil) else {
                throw Problem("Kasa koruması kurulamadı.")
            }
            device = try PrivateKey(accessControl:access,authenticationContext:context)
            peer = P256.KeyAgreement.PrivateKey().publicKey
            envelope = Envelope(device:device.dataRepresentation,peer:peer.x963Representation,ciphertext:Data())
        }
        let shared = try device.sharedSecretFromKeyAgreement(with:peer)
        key = shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:peer.x963Representation,
                                            sharedInfo:Data(Self.account.utf8),outputByteCount:32)
        if existing != nil {
            entries = try Sealed.decode(envelope.ciphertext,key:key,domain:Self.account)
        } else {
            entries = []
            try commit([],update:false)
        }
    }
    private func commit(_ values: [Credential], update: Bool = true) throws {
        var next = envelope
        next.ciphertext = try Sealed.encode(values,key:key,domain:Self.account)
        try Keychain.store(Self.account,try PropertyListEncoder().encode(next),update:update)
        entries = values
        envelope = next
    }
    func save(_ value: Credential) throws {
        try commit([value] + entries.filter { $0.id != value.id })
    }
    func remove(_ id: UUID) throws { try commit(entries.filter { $0.id != id }) }
}

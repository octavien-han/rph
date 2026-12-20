import Foundation
import RPHCore
import Security

protocol TrackingStore {
    func load() throws -> TrackingRecord
    func save(_ record: TrackingRecord) throws
}

enum SharedConfiguration {
    static var group: String {
        Bundle.main.object(forInfoDictionaryKey: "RPHAppGroup") as? String ?? ""
    }

    static var changeNotification: String { "\(group).trackingChanged" }
    static let broadcastSuffix = ".broadcast"
    static let widgetKind = "RPHToday"

    static func makeStore(recordName: String = "tracking-v1") -> any TrackingStore {
        #if RPH_STORE_keychain
        return KeychainTrackingStore(recordName: recordName)
        #elseif RPH_STORE_appgroup
        return AppGroupTrackingStore(recordName: recordName)
        #else
        #error("Set SHARED_STORE to appgroup or keychain in Signing.xcconfig")
        #endif
    }

    static func postChange() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(changeNotification as CFString), nil, nil, true
        )
    }
}

private enum RecordCodec {
    static func decode(_ data: Data) throws -> TrackingRecord {
        try PropertyListDecoder().decode(TrackingRecord.self, from: data)
    }

    static func encode(_ record: TrackingRecord) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(record)
    }
}

private struct AppGroupTrackingStore: TrackingStore {
    let recordName: String

    enum StoreError: LocalizedError {
        case groupUnavailable

        var errorDescription: String? {
            "Shared storage is unavailable. Check that all RPH targets are signed with the same Team and App Group."
        }
    }

    func load() throws -> TrackingRecord {
        let file = try fileURL()
        do {
            return try RecordCodec.decode(Data(contentsOf: file))
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return TrackingRecord()
        }
    }

    func save(_ record: TrackingRecord) throws {
        try RecordCodec.encode(record).write(to: fileURL(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func fileURL() throws -> URL {
        guard !SharedConfiguration.group.isEmpty,
              let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: SharedConfiguration.group
              ) else { throw StoreError.groupUnavailable }
        return container.appendingPathComponent("\(recordName).plist", isDirectory: false)
    }
}

private struct KeychainTrackingStore: TrackingStore {
    let recordName: String

    private struct StoreError: LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            if status == errSecMissingEntitlement {
                return "Shared Keychain is unavailable. Check that all RPH targets are signed with the same Team and Keychain access group."
            }
            return "Shared Keychain is unavailable (OSStatus \(status))."
        }
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: SharedConfiguration.group,
            kSecAttrAccount as String: recordName,
            kSecAttrSynchronizable as String: false
        ]
    }

    func load() throws -> TrackingRecord {
        var read = query
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &result)
        if status == errSecItemNotFound { return TrackingRecord() }
        guard status == errSecSuccess else { throw StoreError(status: status) }
        guard let data = result as? Data else { throw StoreError(status: errSecDecode) }
        return try RecordCodec.decode(data)
    }

    func save(_ record: TrackingRecord) throws {
        let data = try RecordCodec.encode(record)
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw StoreError(status: status) }

        // Keychain Services writes to the first access group when the query omits an explicit group.
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let inserted = SecItemAdd(insert as CFDictionary, nil)
        guard inserted == errSecSuccess else { throw StoreError(status: inserted) }
    }
}

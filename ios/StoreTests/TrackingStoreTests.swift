import Foundation
import RPHCore
import Security
import XCTest
@testable import RPH

final class TrackingStoreTests: XCTestCase {
    func testSelectedStorePersistsAndUpdatesRecord() throws {
        let name = "test-\(UUID().uuidString)"
        let store = SharedConfiguration.makeStore(recordName: name)

        #if RPH_STORE_keychain
        let keychainQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: SharedConfiguration.group,
            kSecAttrAccount as String: name,
            kSecAttrSynchronizable as String: false
        ]
        defer { SecItemDelete(keychainQuery as CFDictionary) }
        #else
        let container = try XCTUnwrap(FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedConfiguration.group
        ))
        let file = container.appendingPathComponent("\(name).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        #endif

        XCTAssertTrue(try store.load().reels.isEmpty)
        var record = TrackingRecord()
        let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        record.start(at: start)
        for reel in 1...1_024 {
            record.heartbeat(at: start.addingTimeInterval(Double(reel)), detectedReel: true)
        }
        try store.save(record)
        let reader = SharedConfiguration.makeStore(recordName: name)
        XCTAssertEqual(try reader.load().reels, record.reels)

        let end = start.addingTimeInterval(1_025)
        record.stop(at: end)
        try store.save(record)
        XCTAssertEqual(try reader.load().sessions.last?.ended, end)

        #if RPH_STORE_keychain
        var attributes = keychainQuery
        attributes[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(attributes as CFDictionary, &result), errSecSuccess)
        let item = try XCTUnwrap(result as? [String: Any])
        let group = try XCTUnwrap(item[kSecAttrAccessGroup as String] as? String)
        let suffix = try XCTUnwrap(Bundle.main.bundleIdentifier) + ".shared"
        XCTAssertTrue(group == suffix || group.hasSuffix("." + suffix), "Unexpected access group: \(group)")
        #else
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        #endif
    }
}

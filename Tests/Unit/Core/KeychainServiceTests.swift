//
//  KeychainServiceTests.swift
//  ZhiYu
//
//  系统层级：[L0] 测试层
//  核心职责：验证 KeychainService 钥匙串存储/读取/删除 + testOverride 注入机制 + KeychainError 枚举。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class KeychainServiceTests: XCTestCase {

    /// 测试用 KeychainService 实例（不依赖真实 Keychain entitlements）
    nonisolated(unsafe) private var service: KeychainService!

    override func setUp() async throws {
        try await super.setUp()
        // 注册 KeyStoreProtocol mock，让 KeychainService 在模拟器无 entitlements 时
        // 可降级到 KeyStore 缓存路径（errSecMissingEntitlement -34018 回退）
        // P2-1 迁移：创建独立 UserDefaults 实例，避免 .shared 跨测试残留
        guard let testDefaults = UserDefaults(suiteName: "KeychainServiceTests-\(UUID().uuidString)") else {
            XCTFail("无法创建测试用 UserDefaults")
            return
        }
        ServiceContainer.shared.register(
            UserDefaultsKeyStore(defaults: testDefaults) as any KeyStoreProtocol,
            for: (any KeyStoreProtocol).self
        )
        service = KeychainService()
    }

    override func tearDown() {
        service = nil
        ServiceContainer.shared.resetForTesting()
        super.tearDown()
    }

    // MARK: - testOverride 注入机制

    func testTestOverrideSetSharedReturnsMock() {
        let mock = MockKeychainService()
        let originalOverride = KeychainService.testOverride
        KeychainService.testOverride = mock
        defer { KeychainService.testOverride = originalOverride }

        XCTAssertTrue(KeychainService.shared === mock, "testOverride 设置后 shared 应返回 Mock 实例")
    }

    func testTestOverrideSetNilSharedReturnsRealSingleton() {
        let originalOverride = KeychainService.testOverride
        KeychainService.testOverride = nil
        defer { KeychainService.testOverride = originalOverride }

        XCTAssertNil(KeychainService.testOverride, "testOverride 置 nil 后应为 nil")
        // shared 应返回真实单例（非 Mock）
        XCTAssertFalse(KeychainService.shared is MockKeychainService)
    }

    // MARK: - MockKeychainService 环回存储

    func testMockKeychainServiceStoreRetrieveDeleteRoundtrip() throws {
        let mock = MockKeychainService()
        try mock.store(key: "test_key", value: "test_value")
        XCTAssertEqual(try mock.retrieve(key: "test_key"), "test_value")

        try mock.delete(key: "test_key")
        XCTAssertNil(try mock.retrieve(key: "test_key"))
    }

    func testMockKeychainServiceRetrieveNonexistentKeyReturnsNil() throws {
        let mock = MockKeychainService()
        XCTAssertNil(try mock.retrieve(key: "nonexistent_key"))
    }

    func testMockKeychainServiceStoreOverwritesOldValue() throws {
        let mock = MockKeychainService()
        try mock.store(key: "key", value: "value1")
        try mock.store(key: "key", value: "value2")
        XCTAssertEqual(try mock.retrieve(key: "key"), "value2")
    }

    // MARK: - KeychainError 枚举

    func testKeychainErrorEncodingFailedErrorDescriptionNonEmpty() {
        XCTAssertFalse(KeychainError.encodingFailed.errorDescription?.isEmpty ?? true)
    }

    func testKeychainErrorStoreFailedErrorDescriptionContainsStatusCode() {
        let status: OSStatus = -25291
        let error = KeychainError.storeFailed(status)
        XCTAssertTrue(error.errorDescription?.contains("\(status)") ?? false)
    }

    func testKeychainErrorRetrieveFailedErrorDescriptionContainsStatusCode() {
        let status: OSStatus = -25300
        let error = KeychainError.retrieveFailed(status)
        XCTAssertTrue(error.errorDescription?.contains("\(status)") ?? false)
    }

    func testKeychainErrorDeleteFailedErrorDescriptionContainsStatusCode() {
        let status: OSStatus = -25299
        let error = KeychainError.deleteFailed(status)
        XCTAssertTrue(error.errorDescription?.contains("\(status)") ?? false)
    }

    func testKeychainErrorUnexpectedDataErrorDescriptionNonEmpty() {
        XCTAssertFalse(KeychainError.unexpectedData.errorDescription?.isEmpty ?? true)
    }

    // MARK: - 真实 KeychainService（模拟器无 entitlements 降级路径）

    /// 模拟器环境下 Keychain 通常返回 errSecMissingEntitlement，
    /// DEBUG 模式下应降级到 KeyStore（UserDefaults）回退缓存
    func testStoreSimulatorDegradesToKeyStoreCache() throws {
        // 此测试验证 DEBUG 降级路径：模拟器无 entitlements 时写入 UserDefaults
        // 若真实 Keychain 可用（有 entitlements），则直接写入 Keychain
        try service.store(key: "batch6b_test_store", value: "test_value")
        // 不崩溃即通过（降级路径或真实 Keychain 均可）
    }

    func testRetrieveSimulatorDegradesFromKeyStoreCache() throws {
        try service.store(key: "batch6b_test_retrieve", value: "retrieve_value")
        let retrieved = try service.retrieve(key: "batch6b_test_retrieve")
        // 降级路径或真实 Keychain 均应返回存储的值
        XCTAssertEqual(retrieved, "retrieve_value")
    }

    func testDeleteSimulatorDegradesClearsKeyStoreCache() throws {
        try service.store(key: "batch6b_test_delete", value: "delete_value")
        try service.delete(key: "batch6b_test_delete")
        // 删除后读取应返回 nil
        let retrieved = try service.retrieve(key: "batch6b_test_delete")
        XCTAssertNil(retrieved)
    }

    func testRetrieveNonexistentKeyReturnsNil() throws {
        let retrieved = try service.retrieve(key: "batch6b_nonexistent_\(UUID().uuidString)")
        XCTAssertNil(retrieved)
    }

    // MARK: - 并发覆盖写入稳定性（缺陷 #166）

    func testConcurrentStoreSameKeySucceedsWithoutDuplicateItemFailure() async throws {
        let key = "concurrent_store_\(UUID().uuidString)"
        defer { try? service.delete(key: key) }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 0..<12 {
                group.addTask { [service] in
                    try service?.store(key: key, value: "val_\(idx)")
                }
            }
            try await group.waitForAll()
        }

        let finalValue = try service.retrieve(key: key)
        XCTAssertNotNil(finalValue, "并发写入同一 Key 后应保留有效值且不因 errSecDuplicateItem 报错")
    }

    // MARK: - 缺陷 #281 回归：原子覆盖写入不先删除旧凭据

    func testOverwriteExistingKeyNeverLeavesNilWindowDuringConcurrentReads() async throws {
        let key = "atomic_overwrite_\(UUID().uuidString)"
        defer { try? service.delete(key: key) }

        try service.store(key: key, value: "initial_token")

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [service] in
                for idx in 1...20 {
                    try service?.store(key: key, value: "token_\(idx)")
                }
            }
            group.addTask { [service] in
                for _ in 0..<40 {
                    let value = try service?.retrieve(key: key)
                    XCTAssertNotNil(value, "原子覆盖更新期间绝不应出现先删后写导致的 nil 空窗期")
                }
            }
            try await group.waitForAll()
        }

        let finalValue = try service.retrieve(key: key)
        XCTAssertEqual(finalValue, "token_20", "所有覆盖写入完成后应保留最新值")
    }

    // MARK: - 缺陷 #341 回归：拦截空/纯空白 Keychain 键名

    func testBlankOrWhitespaceKeyRejectedByStoreAndDeleteAndReturnsNilOnRetrieve() throws {
        XCTAssertThrowsError(try service.store(key: "", value: "secret")) { error in
            guard case KeychainError.invalidKey = error else {
                XCTFail("空 key 应抛出 KeychainError.invalidKey，实际：\(error)")
                return
            }
        }
        XCTAssertThrowsError(try service.store(key: "   \n\t ", value: "secret")) { error in
            guard case KeychainError.invalidKey = error else {
                XCTFail("纯空白 key 应抛出 KeychainError.invalidKey，实际：\(error)")
                return
            }
        }
        XCTAssertThrowsError(try service.delete(key: "   ")) { error in
            guard case KeychainError.invalidKey = error else {
                XCTFail("删除纯空白 key 应抛出 KeychainError.invalidKey，实际：\(error)")
                return
            }
        }
        XCTAssertNil(try service.retrieve(key: "   \n "), "读取纯空白 key 应安全返回 nil")
        XCTAssertFalse(KeychainError.invalidKey.errorDescription?.isEmpty ?? true)
    }
}

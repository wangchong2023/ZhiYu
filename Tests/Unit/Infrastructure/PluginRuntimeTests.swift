//
//  PluginRuntimeTests.swift
//  ZhiYuTests
//
//  系统层级：[Tests] 单元测试层
//  核心职责：验证 PluginRuntime 的插件加载/卸载、封禁持久化、拦截管道限流与超时熔断逻辑。
//

import XCTest
@testable import ZhiYuUnitTestHost
@testable import UFPCore

@MainActor
final class PluginRuntimeTests: XCTestCase {

    private var runtime: PluginRuntime!
    private var registry: PluginRegistry!
    private var mockKeyStore: MockKeyStoreForPlugins!

    override func setUp() async throws {
        try await super.setUp()
        mockKeyStore = MockKeyStoreForPlugins()
        ServiceContainer.shared.register(mockKeyStore as any KeyStoreProtocol, for: (any KeyStoreProtocol).self)
        registry = PluginRegistry()
        ServiceContainer.shared.register(registry, for: PluginRegistry.self)
        runtime = registry.runtime
        runtime.reset()
    }

    override func tearDown() async throws {
        runtime.reset()
        ServiceContainer.shared.register(UserFaultsKeyStoreFallback.shared as any KeyStoreProtocol, for: (any KeyStoreProtocol).self)
        runtime = nil
        registry = nil
        mockKeyStore = nil
        try await super.tearDown()
    }

    // MARK: - 辅助方法

    private func makeManifest(id: String = "test.plugin", permissions: [String] = ["writeContent"]) -> PluginManifest {
        PluginManifest(id: id, version: "2.0.0", permissions: permissions, names: ["en": "Test"], descriptions: ["en": "Test plugin"])
    }

    // MARK: - loadPlugin

    func testLoadPlugin_addsToRegistry() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "load.test"))
        runtime.loadPlugin(plugin)

        XCTAssertTrue(registry.plugins.contains(where: { $0.manifest.id == "load.test" }))
        XCTAssertTrue(plugin.didCallOnLoad)
    }

    func testLoadPlugin_duplicateId_skipsLoading() {
        let plugin1 = MockKnowledgePlugin(manifest: makeManifest(id: "dup.test"))
        let plugin2 = MockKnowledgePlugin(manifest: makeManifest(id: "dup.test"))

        runtime.loadPlugin(plugin1)
        runtime.loadPlugin(plugin2)

        XCTAssertEqual(registry.plugins.filter { $0.manifest.id == "dup.test" }.count, 1)
        XCTAssertFalse(plugin2.didCallOnLoad)
    }

    func testLoadPlugin_suspendedPlugin_skipsLoading() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "suspended.test"))
        runtime.suspendPlugin("suspended.test")

        runtime.loadPlugin(plugin)
        XCTAssertFalse(registry.plugins.contains(where: { $0.manifest.id == "suspended.test" }))
        XCTAssertFalse(plugin.didCallOnLoad)
    }

    func testLoadPlugin_initializesResourceUsage() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "resource.test"))
        runtime.loadPlugin(plugin)

        XCTAssertNotNil(runtime.pluginResourceUsage["resource.test"])
        XCTAssertEqual(runtime.pluginResourceUsage["resource.test"]?.callCount, 0)
    }

    func testLoadPlugin_v1xVersion_logsAdapterShim() {
        let manifest = PluginManifest(id: "v1.plugin", version: "1.5.0", permissions: [], names: ["en": "V1"], descriptions: ["en": "V1 plugin"])
        let plugin = MockKnowledgePlugin(manifest: manifest)
        runtime.loadPlugin(plugin)
        XCTAssertTrue(registry.plugins.contains(where: { $0.manifest.id == "v1.plugin" }), "v1 插件应成功注册")
    }

    // MARK: - unloadPlugin

    func testUnloadPlugin_removesFromRegistry() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "unload.test"))
        runtime.loadPlugin(plugin)

        runtime.unloadPlugin(id: "unload.test")
        XCTAssertFalse(registry.plugins.contains(where: { $0.manifest.id == "unload.test" }))
        XCTAssertTrue(plugin.didCallOnUnload)
    }

    func testUnloadPlugin_nonExistentId_noCrash() {
        runtime.unloadPlugin(id: "nonexistent.plugin")
        XCTAssertFalse(registry.plugins.contains(where: { $0.manifest.id == "nonexistent.plugin" }), "不存在的插件卸载后仍不应在注册表中")
    }

    func testUnloadPlugin_clearsExtensionPoints() {
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: "ext.test"))
        runtime.loadPlugin(plugin)

        runtime.unloadPlugin(id: "ext.test")
        XCTAssertFalse(registry.intercepters.contains(where: { $0.manifest.id == "ext.test" }))
    }

    // MARK: - suspendPlugin

    func testSuspendPlugin_addsToSuspendedSet() {
        runtime.suspendPlugin("ban.test")
        XCTAssertTrue(runtime.suspendedPluginIDs.contains("ban.test"))
    }

    func testSuspendPlugin_persistsToKeyStore() {
        runtime.suspendPlugin("persist.test")
        let saved = mockKeyStore.object(forKey: AppConstants.Keys.Storage.suspendedPlugins) as? [String]
        XCTAssertNotNil(saved)
        XCTAssertTrue(saved?.contains("persist.test") ?? false)
    }

    func testSuspendPlugin_removesFromRegistry() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "ban.remove"))
        runtime.loadPlugin(plugin)

        runtime.suspendPlugin("ban.remove")
        XCTAssertFalse(registry.plugins.contains(where: { $0.manifest.id == "ban.remove" }))
        XCTAssertTrue(plugin.didCallOnUnload)
    }

    func testSuspendPlugin_updatesResourceStatus() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "status.test"))
        runtime.loadPlugin(plugin)

        runtime.suspendPlugin("status.test")
        XCTAssertEqual(runtime.pluginResourceUsage["status.test"]?.status, .suspended)
    }

    // MARK: - emitEvent

    func testEmitEvent_callsMatchingListeners() {
        let plugin = MockEventListenerPlugin(manifest: makeManifest(id: "event.test"), events: ["page.created"])
        runtime.loadPlugin(plugin)

        runtime.emitEvent("page.created", data: "hello")
        XCTAssertTrue(plugin.didReceiveEvent)
        XCTAssertEqual(plugin.receivedData as? String, "hello")
    }

    func testEmitEvent_noMatchingListeners_noEffect() {
        let plugin = MockEventListenerPlugin(manifest: makeManifest(id: "event.test2"), events: ["other.event"])
        runtime.loadPlugin(plugin)

        runtime.emitEvent("page.created", data: nil)
        XCTAssertFalse(plugin.didReceiveEvent)
    }

    // MARK: - applyPreProcess

    func testApplyPreProcess_noPlugins_returnsOriginalContent() {
        let result = runtime.applyPreProcess(to: "original content")
        XCTAssertEqual(result, "original content")
    }

    func testApplyPreProcess_interceptionPlugin_modifiesContent() {
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: "intercept.modify"))
        plugin.processedContent = "modified content"
        runtime.loadPlugin(plugin)

        let result = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(result, "modified content")
    }

    func testApplyPreProcess_suspendedPlugin_skipped() {
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: "intercept.banned"))
        plugin.processedContent = "should not appear"
        runtime.loadPlugin(plugin)
        runtime.suspendPlugin("intercept.banned")

        let result = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(result, "original")
    }

    func testApplyPreProcess_pluginWithoutWriteContentPermission_skipped() {
        let manifest = makeManifest(id: "no.perm", permissions: ["readContent"])
        let plugin = MockInterceptionPlugin(manifest: manifest)
        plugin.processedContent = "should not appear"
        runtime.loadPlugin(plugin)

        let result = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(result, "original")
    }

    func testApplyPreProcess_throwingPlugin_doesNotCrash() {
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: "throwing.plugin"))
        plugin.shouldThrow = true
        runtime.loadPlugin(plugin)

        let result = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(result, "original")
    }

    func testApplyPreProcess_updatesResourceUsage() {
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: "usage.track"))
        plugin.processedContent = "processed"
        runtime.loadPlugin(plugin)

        _ = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(runtime.pluginResourceUsage["usage.track"]?.callCount, 1)
    }

    /// 缺陷 #229 回归：applyPreProcess 严格执行 maxCallsPerWindow 上限（不得 off-by-one 多放行 1 次）
    func testApplyPreProcess_enforcesExactMaxCallsPerWindowLimit() {
        let pluginID = "intercept.exact.limit"
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: pluginID))
        plugin.processedContent = "mutated"
        runtime.loadPlugin(plugin)

        let limit = PluginConstants.Sandbox.maxCallsPerWindow
        for _ in 0..<limit {
            let output = runtime.applyPreProcess(to: "original")
            XCTAssertEqual(output, "mutated")
        }

        // 第 limit + 1 次必须被流控拦截，返回原文且不再累加 callCount
        let throttledOutput = runtime.applyPreProcess(to: "original")
        XCTAssertEqual(throttledOutput, "original", "达到 maxCallsPerWindow 后第 limit+1 次调用必须被限流拦截")
        XCTAssertEqual(runtime.pluginResourceUsage[pluginID]?.callCount, limit)
    }

    // MARK: - consumeAICallQuota

    func testConsumeAICallQuota_allowsCallsWithinWindowLimit() {
        let limit = PluginConstants.Sandbox.maxCallsPerWindow
        for index in 0..<limit {
            XCTAssertTrue(
                runtime.consumeAICallQuota(pluginID: "ai.limit.\(index)"),
                "窗口内未超上限的调用应被允许"
            )
        }
    }

    func testConsumeAICallQuota_deniesCallBeyondWindowLimit() {
        let limit = PluginConstants.Sandbox.maxCallsPerWindow
        let pluginID = "ai.over"
        for _ in 0..<limit {
            XCTAssertTrue(runtime.consumeAICallQuota(pluginID: pluginID))
        }
        XCTAssertFalse(
            runtime.consumeAICallQuota(pluginID: pluginID),
            "超过窗口上限后的调用应被拒绝"
        )
    }

    func testConsumeAICallQuota_countsAreIsolatedPerPlugin() {
        let limit = PluginConstants.Sandbox.maxCallsPerWindow
        let pluginA = "ai.isolated.a"
        let pluginB = "ai.isolated.b"
        for _ in 0..<limit {
            XCTAssertTrue(runtime.consumeAICallQuota(pluginID: pluginA))
        }
        XCTAssertFalse(runtime.consumeAICallQuota(pluginID: pluginA))
        XCTAssertTrue(
            runtime.consumeAICallQuota(pluginID: pluginB),
            "不同插件的 AI 调用配额应相互独立"
        )
    }

    func testReset_clearsAICallQuotaCounters() {
        let limit = PluginConstants.Sandbox.maxCallsPerWindow
        let pluginID = "ai.reset"
        for _ in 0..<limit {
            _ = runtime.consumeAICallQuota(pluginID: pluginID)
        }
        XCTAssertFalse(runtime.consumeAICallQuota(pluginID: pluginID))

        runtime.reset()

        XCTAssertTrue(
            runtime.consumeAICallQuota(pluginID: pluginID),
            "reset 后应清空 AI 调用计数，允许再次调用"
        )
    }

    // MARK: - reset

    func testReset_clearsAllState() {
        let plugin = MockKnowledgePlugin(manifest: makeManifest(id: "reset.test"))
        runtime.loadPlugin(plugin)
        runtime.suspendPlugin("extra.ban")

        runtime.reset()
        XCTAssertTrue(registry.plugins.isEmpty)
        XCTAssertTrue(runtime.suspendedPluginIDs.isEmpty)
        XCTAssertTrue(runtime.pluginResourceUsage.isEmpty)
    }

    // MARK: - currentHostVersion

    func testCurrentHostVersion_is2_0_0() {
        XCTAssertEqual(runtime.currentHostVersion, "2.0.0")
    }

    // MARK: - 磁盘清理精确匹配与路径安全（缺陷 #165）

    func testShouldRemovePluginFile_BlocksCollateralDeletionAndPathTraversal() {
        // 1. 合法精确匹配（完整 ID、去除 officialPrefix 后的短名、规范点号后缀）
        XCTAssertTrue(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "toc-generator", pluginID: "com.zhiyu.plugin.toc-generator"))
        XCTAssertTrue(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "toc-generator", pluginID: "com.zhiyu.plugin.local.toc-generator"))
        XCTAssertTrue(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "com.zhiyu.plugin.toc", pluginID: "com.zhiyu.plugin.toc"))

        // 2. 卸载短 ID 插件绝不能通过子串 contains 误删其他无关插件
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "toc-generator", pluginID: "com.zhiyu.plugin.toc"))
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "ai-summarizer", pluginID: "ai"))
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "auto-toc-pro", pluginID: "toc"))

        // 3. 拦截空文件名与路径穿越 pluginID
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "", pluginID: "com.zhiyu.plugin.toc"))
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "evil", pluginID: "../evil"))
        XCTAssertFalse(PluginRuntime.shouldRemovePluginFile(fileNameWithoutExtension: "a", pluginID: "com.zhiyu.plugin."))
    }

    // MARK: - 缺陷 #349 回归：卸载/封禁清理限流状态与资源快照、触发限流更新 .throttled 状态

    func testUnloadPlugin_clearsResourceUsageAndThrottleQuotaAndPrivateData() {
        let pluginID = "com.zhiyu.plugin.unload.cleanup.\(UUID().uuidString)"
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: pluginID))
        plugin.processedContent = "mutated"
        runtime.loadPlugin(plugin)

        // 消耗满 AI 配额并写入私有数据
        for _ in 0..<PluginConstants.Sandbox.maxCallsPerWindow {
            _ = runtime.consumeAICallQuota(pluginID: pluginID)
        }
        XCTAssertFalse(runtime.consumeAICallQuota(pluginID: pluginID))
        registry.savePluginData(pluginID: pluginID, key: "secret", value: "val")
        XCTAssertEqual(registry.loadPluginData(pluginID: pluginID, key: "secret"), "val")

        runtime.unloadPlugin(id: pluginID)

        XCTAssertNil(runtime.pluginResourceUsage[pluginID], "卸载后应清理 pluginResourceUsage 快照")
        XCTAssertTrue(runtime.consumeAICallQuota(pluginID: pluginID), "卸载后应取消并清理残留限流计数")
        XCTAssertNil(registry.loadPluginData(pluginID: pluginID, key: "secret"), "卸载后应清理插件私有数据文件，避免孤儿残留")
    }

    func testApplyPreProcess_throttledPluginUpdatesStatusToThrottled() {
        let pluginID = "com.zhiyu.plugin.throttle.status"
        let plugin = MockInterceptionPlugin(manifest: makeManifest(id: pluginID))
        plugin.processedContent = "ok"
        runtime.loadPlugin(plugin)

        for _ in 0..<PluginConstants.Sandbox.maxCallsPerWindow {
            _ = runtime.applyPreProcess(to: "in")
        }
        _ = runtime.applyPreProcess(to: "in")

        XCTAssertEqual(runtime.pluginResourceUsage[pluginID]?.status, .throttled, "触发流控时应将插件状态标记为 .throttled")
    }
}

// MARK: - Mock 类

@MainActor
private class MockKnowledgePlugin: KnowledgePlugin {
    let manifest: PluginManifest
    var monetization: MonetizationInfo?
    var didCallOnLoad = false
    var didCallOnUnload = false

    init(manifest: PluginManifest) {
        self.manifest = manifest
    }

    func onLoad(context: PluginContext) {
        didCallOnLoad = true
    }

    func onUnload() {
        didCallOnUnload = true
    }
}

@MainActor
private final class MockInterceptionPlugin: MockKnowledgePlugin, InterceptionPlugin {
    var processedContent: String = ""
    var shouldThrow = false

    func preProcess(content: String) throws -> String {
        if shouldThrow { throw NSError(domain: "test", code: 1) }
        return processedContent
    }

    func postProcess(content: String) throws -> String {
        return content
    }
}

@MainActor
private final class MockEventListenerPlugin: MockKnowledgePlugin {
    let events: [String]
    var didReceiveEvent = false
    var receivedData: Any?

    init(manifest: PluginManifest, events: [String]) {
        self.events = events
        super.init(manifest: manifest)
    }

    override func onLoad(context: PluginContext) {
        super.onLoad(context: context)
        for event in events {
            context.addEventListener(event: event) { [weak self] data in
                self?.didReceiveEvent = true
                self?.receivedData = data
            }
        }
    }
}

private final class MockKeyStoreForPlugins: KeyStoreProtocol, @unchecked Sendable {
    private var storage: [String: Any] = [:]

    func bool(forKey key: String) -> Bool { storage[key] as? Bool ?? false }
    func string(forKey key: String) -> String? { storage[key] as? String }
    func data(forKey key: String) -> Data? { storage[key] as? Data }
    func integer(forKey key: String) -> Int { storage[key] as? Int ?? 0 }
    func double(forKey key: String) -> Double { storage[key] as? Double ?? 0 }
    func object(forKey key: String) -> Any? { storage[key] }
    func set(_ value: Any?, forKey key: String) { storage[key] = value }
    func set(_ value: Bool, forKey key: String) { storage[key] = value }
    func removeObject(forKey key: String) { storage.removeValue(forKey: key) }
    func dictionaryRepresentation() -> [String: Any] { storage }
}

private final class UserFaultsKeyStoreFallback: KeyStoreProtocol, @unchecked Sendable {
    static let shared = UserFaultsKeyStoreFallback()
    private var storage: [String: Any] = [:]

    func bool(forKey key: String) -> Bool { storage[key] as? Bool ?? false }
    func string(forKey key: String) -> String? { storage[key] as? String }
    func data(forKey key: String) -> Data? { storage[key] as? Data }
    func integer(forKey key: String) -> Int { storage[key] as? Int ?? 0 }
    func double(forKey key: String) -> Double { storage[key] as? Double ?? 0 }
    func object(forKey key: String) -> Any? { storage[key] }
    func set(_ value: Any?, forKey key: String) { storage[key] = value }
    func set(_ value: Bool, forKey key: String) { storage[key] = value }
    func removeObject(forKey key: String) { storage.removeValue(forKey: key) }
    func dictionaryRepresentation() -> [String: Any] { storage }
}

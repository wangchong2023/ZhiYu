//
//  InferenceParametersStoreTests.swift
//  ZhiYuTests
//
//  系统层级：[L1] 基础设施层测试
//  核心职责：验证 InferenceParametersStore 的保存/加载/删除/清空流程
//

import XCTest
@testable import ZhiYuUnitTestHost

@MainActor
final class InferenceParametersStoreTests: XCTestCase {

    nonisolated(unsafe) private var store: InferenceParametersStore!

    override func setUp() async throws {
        try await super.setUp()
        store = InferenceParametersStore.shared
        store.clearAll()
    }

    override func tearDown() {
        store = nil
        super.tearDown()
    }

    // MARK: - 保存与加载

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testSaveAndLoadParameters() {
        let config = InferenceParametersConfig(
            modelId: "test-model-1",
            presetName: "creative",
            temperature: 0.8,
            topP: 0.9,
            topK: 40,
            maxTokens: 1024
        )
        store.saveParameters(config)

        let loaded = store.loadParameters(for: "test-model-1")
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.modelId, "test-model-1")
        XCTAssertEqual(loaded?.presetName, "creative")
        XCTAssertEqual(loaded?.temperature, 0.8)
        XCTAssertEqual(loaded?.topP, 0.9)
        XCTAssertEqual(loaded?.topK, 40)
        XCTAssertEqual(loaded?.maxTokens, 1024)
    }

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testLoadParametersReturnsNilForNonExistentModel() {
        let loaded = store.loadParameters(for: "non-existent-model")
        XCTAssertNil(loaded)
    }

    // MARK: - 删除

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testDeleteParametersRemovesConfig() {
        let config = InferenceParametersConfig(
            modelId: "test-model-2",
            presetName: "balanced",
            temperature: 0.5,
            topP: 0.95,
            topK: 50,
            maxTokens: 2048
        )
        store.saveParameters(config)
        XCTAssertNotNil(store.loadParameters(for: "test-model-2"))

        store.deleteParameters(for: "test-model-2")
        XCTAssertNil(store.loadParameters(for: "test-model-2"))
    }

    // MARK: - 全量配置

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testAllConfigurationsReturnsSortedByUpdatedAt() async {
        let config1 = InferenceParametersConfig(
            modelId: "model-old",
            presetName: "precise",
            temperature: 0.2,
            topP: 0.8,
            topK: 30,
            maxTokens: 512,
            updatedAt: Date(timeIntervalSince1970: 1000)
        )
        store.saveParameters(config1)

        // 等待确保时间戳不同
        try? await Task.sleep(nanoseconds: 10_000_000)

        let config2 = InferenceParametersConfig(
            modelId: "model-new",
            presetName: "custom",
            temperature: 1.0,
            topP: 0.7,
            topK: 60,
            maxTokens: 4096,
            updatedAt: Date(timeIntervalSince1970: 2000)
        )
        store.saveParameters(config2)

        let all = store.allConfigurations()
        XCTAssertEqual(all.count, 2)
        // 按 updatedAt 降序排列
        XCTAssertEqual(all.first?.modelId, "model-new")
        XCTAssertEqual(all.last?.modelId, "model-old")
    }

    // MARK: - 清空

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testClearAllRemovesAllConfigurations() {
        let config = InferenceParametersConfig(
            modelId: "test-model-3",
            presetName: "creative",
            temperature: 0.7,
            topP: 0.9,
            topK: 40,
            maxTokens: 1024
        )
        store.saveParameters(config)
        XCTAssertEqual(store.allConfigurations().count, 1)

        store.clearAll()
        XCTAssertTrue(store.allConfigurations().isEmpty)
        XCTAssertNil(store.loadParameters(for: "test-model-3"))
    }

    // MARK: - 覆盖更新

    // @flaky: @MainActor 测试 + @Dependency(\.keyStore) liveValue 解析在 CI 覆盖率 + 进程级并行下偶发类级 hang（本地稳定通过），故 CI 跳过（本地可用 xcodebuild 单独执行）
    func testSaveParametersOverwritesExistingConfig() {
        let config1 = InferenceParametersConfig(
            modelId: "test-model-4",
            presetName: "creative",
            temperature: 0.8,
            topP: 0.9,
            topK: 40,
            maxTokens: 1024
        )
        store.saveParameters(config1)

        let config2 = InferenceParametersConfig(
            modelId: "test-model-4",
            presetName: "precise",
            temperature: 0.2,
            topP: 0.8,
            topK: 30,
            maxTokens: 512
        )
        store.saveParameters(config2)

        let loaded = store.loadParameters(for: "test-model-4")
        XCTAssertEqual(loaded?.presetName, "precise")
        XCTAssertEqual(loaded?.temperature, 0.2)
        XCTAssertEqual(store.allConfigurations().count, 1)
    }

    // MARK: - 缺陷 #300 回归：NaN/Infinity 毒丸防持久化崩溃、空白 modelId 拦截与超参安全钳位

    /// 验证保存含 NaN/Infinity/越界超参的配置会被安全钳位，不破坏 JSONEncoder 持久化且拒绝空白 modelId
    func testSaveParameters_sanitizesNaNInfinityOutOfBoundsAndRejectsBlankModelId() {
        let blankConfig = InferenceParametersConfig(
            modelId: "   \t  ",
            presetName: "custom",
            temperature: 0.7,
            topP: 0.9,
            topK: 40,
            maxTokens: 1024
        )
        store.saveParameters(blankConfig)
        XCTAssertTrue(store.allConfigurations().isEmpty, "纯空白 modelId 的推理配置必须被拒绝")

        let poisonedConfig = InferenceParametersConfig(
            modelId: "model-poison",
            presetName: "   ",
            temperature: .nan,
            topP: .infinity,
            topK: -5,
            maxTokens: 0
        )
        store.saveParameters(poisonedConfig)

        let loaded = store.loadParameters(for: "model-poison")
        XCTAssertNotNil(loaded)
        XCTAssertTrue(loaded?.temperature.isFinite ?? false, "NaN temperature 必须回退至有限默认值")
        XCTAssertEqual(loaded?.temperature, 0.7)
        XCTAssertTrue(loaded?.topP.isFinite ?? false, "Infinity topP 必须回退至有限默认值")
        XCTAssertEqual(loaded?.topP, 0.9)
        XCTAssertEqual(loaded?.topK, 1, "非正 topK 必须钳位至下限 1")
        XCTAssertEqual(loaded?.maxTokens, 1, "非正 maxTokens 必须钳位至下限 1")
        XCTAssertEqual(loaded?.presetName, "balanced", "纯空白预设名应回退默认值")

        // 验证极端越界大值被钳位到上限
        let oversized = InferenceParametersConfig(
            modelId: "model-oversized",
            presetName: "custom",
            temperature: 99.0,
            topP: 5.0,
            topK: 999,
            maxTokens: 999_999
        )
        store.saveParameters(oversized)
        let clamped = store.loadParameters(for: "model-oversized")
        XCTAssertEqual(clamped?.temperature, 2.0)
        XCTAssertEqual(clamped?.topP, 1.0)
        XCTAssertEqual(clamped?.topK, 100)
        XCTAssertEqual(clamped?.maxTokens, 32_768)
    }
}

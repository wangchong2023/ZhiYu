//
//  SynthesisStoreFailurePathDeepTests.swift
//  ZhiYuTests
//
//  系统层级：[Test] 单元测试
//  核心职责：SynthesisStore 深度补盲测试（失败路径分片）— 覆盖 performSynthesis LLM 抛错降级（6 类）、
//            空内容/过短内容 fallback 自愈、失败时 TaskCenter 任务标记 failed、
//            saveSynthesisResult 防空门禁（空/空白/骨架关键字/过短/恰好10字节/状态/头部插入/持久化），
//            以发现生产代码潜在 bug 为首要目标。
//
//  说明：从 SynthesisStoreDeepTests.swift 拆分而来（按 MARK 分段）。本文件聚焦 LLM 失败降级链与
//        saveSynthesisResult 的防空门禁边界场景。
//

import XCTest
import UFPCore
import Combine
import Dependencies
@testable import ZhiYuUnitTestHost

// MARK: - SynthesisStore 失败路径深度测试

@MainActor
final class SynthesisStoreFailurePathDeepTests: XCTestCase {

    // MARK: - 测试夹具

    private var mockLLM: SynthesisStoreControllableLLM!
    private var taskCenter: TaskCenter!
    private var store: SynthesisStore!

    /// 与 SynthesisStore 的 @Dependency(\.keyStore) 使用同一存储实例，
    /// 避免穿透抽象层直接读 UserDefaults.standard 导致存储实例不一致
    private var keyStore: (any KeyStoreProtocol)? {
        ServiceContainer.shared.resolveOptional((any KeyStoreProtocol).self) ?? UserDefaultsKeyStore.shared
    }

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        resetPersistentTestState()

        // 创建可控 LLM Mock 并通过 ServiceContainer 注入（AISynthesisService.currentLLM 动态优先从 DI 解析）
        let llm = SynthesisStoreControllableLLM()
        self.mockLLM = llm
        ServiceContainer.shared.register(llm as any LLMServiceProtocol, for: (any LLMServiceProtocol).self)

        // 创建独立的 TaskCenter 实例，通过 withDependencies 注入到 SynthesisStore
        self.taskCenter = TaskCenter(activityService: nil)
        self.taskCenter.reset()

        // 清理 UserDefaults.standard 中可能残留的合成文档键（跨测试隔离）
        for type in SynthesisStore.SynthesisType.allCases {
            let key = AppConstants.Keys.Storage.Legacy.synthesisDocsPrefix + type.rawValue
            UserDefaults.standard.removeObject(forKey: key)
        }

        // 在 withDependencies 闭包内创建 SynthesisStore，确保 @Dependency(\.taskCenter) 解析到自定义实例
        self.store = withDependencies {
            $0.taskCenter = self.taskCenter
        } operation: {
            SynthesisStore()
        }
        self.store.clearAll()
    }

    override func tearDown() async throws {
        store?.clearAll()
        for type in SynthesisStore.SynthesisType.allCases {
            let key = AppConstants.Keys.Storage.Legacy.synthesisDocsPrefix + type.rawValue
            UserDefaults.standard.removeObject(forKey: key)
        }
        store = nil
        taskCenter = nil
        mockLLM = nil
        await MainActor.run { resetPersistentTestState() }
        try await super.tearDown()
    }

    // MARK: - 辅助方法

    /// 构造足够长的有效合成内容（>= minValidSynthesisTextBytes = 10 字节）
    private func validContent(for type: SynthesisStore.SynthesisType) -> String {
        switch type {
        case .mindmap:
            return """
            # 测试思维导图

            ```mermaid
            mindmap
              root((测试主题))
                分支一
                  要点1
                  要点2
                分支二
                  要点3
            ```
            """
        case .slides:
            return "# 幻灯片1\n这是足够长的演示文稿内容用于通过最小字节校验阈值\n---\n# 幻灯片2\n第二页内容"
        case .quiz:
            return """
            {"title":"测试测验","questions":[{"id":1,"text":"1+1=?","options":["1","2"],"answer":1,"explanation":"1+1=2"}]}
            """
        case .report:
            return "# 测试报告\n这是足够长的报告正文内容用于通过最小字节校验阈值。"
        case .infographic:
            return """
            # 测试信息图表

            ```mermaid
            graph TD
              A[核心数据] --> B[存储层]
              A --> C[展现层]
            ```
            """
        case .expansion:
            return "# 知识扩充\n这是足够长的知识扩充正文内容用于通过最小字节校验阈值。"
        }
    }

    // MARK: - performSynthesis LLM 失败路径

    /// 验证 performSynthesis 在 LLM 抛错时（mindmap 走 generateMindMap 无 try? 降级）应向上抛出。
    func testPerformSynthesisMindmapLLMThrowsPropagatesUp() async throws {
        mockLLM.shouldThrow = true
        mockLLM.throwError = LLMError.notConfigured

        do {
            _ = try await store.performSynthesis(type: .mindmap, combinedContent: "源内容")
            XCTFail("mindmap 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }

        // 状态应被标记为 error
        XCTAssertTrue(store.synthesisStates[.mindmap]?.isError ?? false, "失败后状态应为 .error")
        // 不应生成文档
        XCTAssertTrue(store.synthesisResults[.mindmap]?.isEmpty ?? true, "失败不应生成文档")
    }

    /// 验证 performSynthesis(.slides) 在严格模式（propagateErrors: true）下 LLM 抛错时向上传播并标记 .error。
    func testPerformSynthesisSlidesLLMThrowsDegradesToFallback() async throws {
        mockLLM.shouldThrow = true

        do {
            _ = try await store.performSynthesis(type: .slides, combinedContent: "源内容")
            XCTFail("严格模式下 slides 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.slides]?.isError ?? false, "失败后状态应为 .error")
        XCTAssertTrue(store.synthesisResults[.slides]?.isEmpty ?? true, "失败不应生成文档")
    }

    /// 验证 performSynthesis(.quiz) 在严格模式下 LLM 抛错时向上传播并标记 .error。
    func testPerformSynthesisQuizLLMThrowsDegradesToFallback() async throws {
        mockLLM.shouldThrow = true

        do {
            _ = try await store.performSynthesis(type: .quiz, combinedContent: "源内容")
            XCTFail("严格模式下 quiz 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.quiz]?.isError ?? false)
        XCTAssertTrue(store.synthesisResults[.quiz]?.isEmpty ?? true)
    }

    /// 验证 performSynthesis(.report) 在严格模式下 LLM 抛错时向上传播并标记 .error。
    func testPerformSynthesisReportLLMThrowsDegradesToFallback() async throws {
        mockLLM.shouldThrow = true

        do {
            _ = try await store.performSynthesis(type: .report, combinedContent: "源内容")
            XCTFail("严格模式下 report 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.report]?.isError ?? false)
        XCTAssertTrue(store.synthesisResults[.report]?.isEmpty ?? true)
    }

    /// 验证 performSynthesis(.infographic) 在严格模式下 LLM 抛错时向上传播并标记 .error。
    func testPerformSynthesisInfographicLLMThrowsDegradesToFallback() async throws {
        mockLLM.shouldThrow = true

        do {
            _ = try await store.performSynthesis(type: .infographic, combinedContent: "源内容")
            XCTFail("严格模式下 infographic 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.infographic]?.isError ?? false)
        XCTAssertTrue(store.synthesisResults[.infographic]?.isEmpty ?? true)
    }

    /// 验证 performSynthesis(.expansion) 在严格模式下 LLM 抛错时向上传播并标记 .error。
    func testPerformSynthesisExpansionLLMThrowsDegradesToFallback() async throws {
        mockLLM.shouldThrow = true

        do {
            _ = try await store.performSynthesis(type: .expansion, combinedContent: "源内容")
            XCTFail("严格模式下 expansion 在 LLM 抛错时应向上传播")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.expansion]?.isError ?? false)
        XCTAssertTrue(store.synthesisResults[.expansion]?.isEmpty ?? true)
    }

    // MARK: - performSynthesis 空内容路径

    /// 验证 performSynthesis(.mindmap) 在严格模式（requireResult: true）下 LLM 返回空字符串时抛错并标记 .error。
    func testPerformSynthesisMindmapLLMReturnsEmptyTriggersFallback() async throws {
        mockLLM.defaultResponse = ""

        do {
            _ = try await store.performSynthesis(type: .mindmap, combinedContent: "# 标题\n- 要点1\n- 要点2")
            XCTFail("严格模式下空响应必须抛错，避免静默产出伪合成文档")
        } catch {
            // 预期抛出无效合成结果错误
        }
        XCTAssertTrue(store.synthesisStates[.mindmap]?.isError ?? false)
    }

    /// 验证 performSynthesis(.report) 在严格模式下 LLM 返回空字符串时抛错并标记 .error。
    func testPerformSynthesisReportLLMReturnsEmptyTriggersFallback() async throws {
        mockLLM.defaultResponse = ""

        do {
            _ = try await store.performSynthesis(type: .report, combinedContent: "源内容")
            XCTFail("严格模式下 report 空响应必须抛错")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.report]?.isError ?? false)
    }

    // MARK: - performSynthesis 内容过短路径

    /// 验证 performSynthesis(.mindmap) 在严格模式下 LLM 返回过短内容（< minValidSynthesisTextBytes）时抛错。
    func testPerformSynthesisMindmapLLMReturnsTooShortContent() async throws {
        mockLLM.defaultResponse = "短"

        do {
            _ = try await store.performSynthesis(type: .mindmap, combinedContent: "源内容")
            XCTFail("严格模式下过短响应必须抛错")
        } catch {
            // 预期抛出
        }
        XCTAssertTrue(store.synthesisStates[.mindmap]?.isError ?? false)
    }

    // MARK: - performSynthesis 失败时 TaskCenter 任务状态推演

    /// 验证 performSynthesis 失败时 TaskCenter 任务标记为 failed。
    func testPerformSynthesisFailureTaskCenterTaskFails() async throws {
        mockLLM.shouldThrow = true
        mockLLM.throwError = LLMError.notConfigured

        let initialTaskCount = taskCenter.tasks.count
        do {
            _ = try await store.performSynthesis(type: .mindmap, combinedContent: "源内容")
            XCTFail("应向上抛出")
        } catch {
            // 预期
        }

        XCTAssertEqual(taskCenter.tasks.count, initialTaskCount + 1, "失败也应新增任务记录")
        let task = try XCTUnwrap(taskCenter.tasks.first)
        if case .failed = task.status {
            // 预期
        } else {
            XCTFail("任务状态应为 .failed，实际：\(task.status)")
        }
    }

    // MARK: - saveSynthesisResult 防空门禁

    /// 验证 saveSynthesisResult 拒绝空内容返回 nil。
    func testSaveSynthesisResultRejectsEmptyContentReturnsNil() {
        let result = store.saveSynthesisResult(type: .report, content: "")
        XCTAssertNil(result, "空内容应返回 nil")
        XCTAssertTrue(store.synthesisResults[.report]?.isEmpty ?? true)
    }

    /// 验证 saveSynthesisResult 拒绝纯空白内容返回 nil。
    func testSaveSynthesisResultRejectsPureWhitespaceReturnsNil() {
        let result = store.saveSynthesisResult(type: .report, content: "  \n  \t  ")
        XCTAssertNil(result, "纯空白应返回 nil")
    }

    /// 验证 saveSynthesisResult 拒绝 "mindmap" 骨架关键字。
    func testSaveSynthesisResultRejectsMindmapSkeleton() {
        let result = store.saveSynthesisResult(type: .mindmap, content: "mindmap")
        XCTAssertNil(result, "纯 'mindmap' 骨架应拒绝")
    }

    /// 验证 saveSynthesisResult 拒绝 "graph TD" 骨架关键字。
    func testSaveSynthesisResultRejectsGraphTDSkeleton() {
        let result = store.saveSynthesisResult(type: .infographic, content: "graph TD")
        XCTAssertNil(result, "纯 'graph TD' 骨架应拒绝")
    }

    /// 验证 saveSynthesisResult 拒绝 "graph" 骨架关键字。
    func testSaveSynthesisResultRejectsGraphSkeleton() {
        let result = store.saveSynthesisResult(type: .infographic, content: "graph")
        XCTAssertNil(result, "纯 'graph' 骨架应拒绝")
    }

    /// 验证 saveSynthesisResult 拒绝小于 minValidSynthesisTextBytes 的内容。
    func testSaveSynthesisResultRejectsTooShortContent() {
        // 9 字节 < 10 字节
        let result = store.saveSynthesisResult(type: .report, content: "123456789")
        XCTAssertNil(result, "9 字节内容应拒绝（< 10 字节阈值）")
    }

    /// 验证 saveSynthesisResult 接受恰好 10 字节的内容。
    func testSaveSynthesisResultAcceptsExactly10Bytes() {
        // 10 字节 ASCII
        let result = store.saveSynthesisResult(type: .report, content: "1234567890")
        XCTAssertNotNil(result, "10 字节内容应接受")
        XCTAssertEqual(result?.size, 10)
    }

    /// 验证 saveSynthesisResult 成功后状态设为 .completed。
    func testSaveSynthesisResultSuccessStateIsCompleted() {
        store.saveSynthesisResult(type: .report, content: "# 报告\n这是有效正文内容。")
        XCTAssertEqual(store.synthesisStates[.report], .completed)
    }

    /// 验证 saveSynthesisResult 新文档插入到列表头部。
    func testSaveSynthesisResultNewDocInsertedAtHead() {
        store.saveSynthesisResult(type: .report, content: "# 第一份\n正文内容一。")
        // 短暂延迟确保 createdAt 不同
        store.saveSynthesisResult(type: .report, content: "# 第二份\n正文内容二。")

        let docs = store.synthesisResults[.report] ?? []
        XCTAssertEqual(docs.count, 2)
        XCTAssertEqual(docs.first?.name, "第二份 - \(formatDate(docs.first?.createdAt))", "新文档应在头部")
    }

    /// 验证 saveSynthesisResult 持久化到 UserDefaults。
    func testSaveSynthesisResultPersistsToUserDefaults() {
        let content = "# 持久化测试\n正文内容。"
        store.saveSynthesisResult(type: .report, content: content)

        let key = AppConstants.Keys.Storage.Legacy.synthesisDocsPrefix + SynthesisStore.SynthesisType.report.rawValue
        XCTAssertNotNil(keyStore?.data(forKey: key), "应持久化到 keyStore")
    }

    // MARK: - extractTitle 私有方法（通过 saveSynthesisResult 间接验证）

    /// 验证 saveSynthesisResult 从 H1 标题提取文档名称。
    func testSaveSynthesisResultExtractsTitleFromH1() {
        store.saveSynthesisResult(type: .report, content: "# 提取的标题\n正文内容。")

        let name = store.synthesisResults[.report]?.first?.name ?? ""
        XCTAssertTrue(name.contains("提取的标题"), "文档名称应包含从 H1 提取的标题")
    }

    /// 验证 saveSynthesisResult 在无 H1 标题时使用 SynthesisType.title 作为回退。
    func testSaveSynthesisResultNoH1UsesTypeTitleFallback() {
        store.saveSynthesisResult(type: .report, content: "无标题的正文内容足够长。")

        let name = store.synthesisResults[.report]?.first?.name ?? ""
        XCTAssertTrue(name.contains(SynthesisStore.SynthesisType.report.title), "无 H1 时应使用 type.title 回退")
    }

    /// 验证 saveSynthesisResult(.quiz) 从 JSON 提取 title 字段。
    func testSaveSynthesisResultQuizExtractsTitleFromJSON() {
        let quizJSON = "{\"title\":\"JSON测验标题\",\"questions\":[]}"
        store.saveSynthesisResult(type: .quiz, content: quizJSON)

        let name = store.synthesisResults[.quiz]?.first?.name ?? ""
        XCTAssertTrue(name.contains("JSON测验标题"), "quiz 应从 JSON title 字段提取标题")
    }

    // MARK: - 辅助格式化方法

    /// 辅助方法：格式化 Date 为文档名称中的日期部分（用于断言）
    private func formatDate(_ date: Date?) -> String {
        guard let date = date else { return "" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

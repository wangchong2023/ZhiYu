//
//  LLMServiceValidationTests.swift
//  ZhiYu
//
//  系统层级：[Shared] 测试层
//  核心职责：验证 LLMService.validateAPIKey 的连通性检测结果映射与错误码分类。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class LLMServiceValidationTests: XCTestCase {

    private var config: LLMConfigManager!
    private var mockChat: MockChatLLMService!

    override func setUp() async throws {
        try await super.setUp()
        ServiceContainer.shared.reset()
        config = LLMConfigManager()
        ServiceContainer.shared.register(config, for: LLMConfigManager.self)
        mockChat = MockChatLLMService()
        ServiceContainer.shared.register(mockChat as any LLMChatServiceProtocol, for: (any LLMChatServiceProtocol).self)
    }

    override func tearDown() async throws {
        config = nil
        mockChat = nil
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 成功路径

    func testValidateAPIKeySuccessReturnsIsSuccessTrue() async throws {
        let service = LLMService()
        let result = try await service.validateAPIKey()
        XCTAssertTrue(result.isSuccess, "Mock 返回成功时 isSuccess 应为 true")
        XCTAssertNil(result.errorCode, "成功时 errorCode 应为 nil")
        XCTAssertNil(result.errorMessage, "成功时 errorMessage 应为 nil")
        XCTAssertGreaterThanOrEqual(result.latencyMS, 0, "延迟应为非负数")
    }

    // MARK: - 失败路径：unauthorized

    func testValidateAPIKeyUnauthorizedReturns401() async {
        mockChat.stubGenerateError = LLMError.unauthorized
        let service = LLMService()
        let result = try? await service.validateAPIKey()
        XCTAssertEqual(result?.isSuccess, false, "unauthorized 时 isSuccess 应为 false")
        XCTAssertEqual(result?.errorCode, "401", "unauthorized 应映射为 401")
    }

    // MARK: - 失败路径：rateLimited

    func testValidateAPIKeyRateLimitedReturns429() async {
        mockChat.stubGenerateError = LLMError.rateLimited
        let service = LLMService()
        let result = try? await service.validateAPIKey()
        XCTAssertEqual(result?.isSuccess, false)
        XCTAssertEqual(result?.errorCode, "429", "rateLimited 应映射为 429")
    }

    // MARK: - 失败路径：httpError

    func testValidateAPIKeyHttpErrorReturnsStatusCode() async {
        mockChat.stubGenerateError = LLMError.httpError(500)
        let service = LLMService()
        let result = try? await service.validateAPIKey()
        XCTAssertEqual(result?.isSuccess, false)
        XCTAssertEqual(result?.errorCode, "500", "httpError(500) 应映射为 500")
    }

    // MARK: - 失败路径：其他错误

    func testValidateAPIKeyOtherErrorReturnsERR() async {
        mockChat.stubGenerateError = LLMError.invalidResponse
        let service = LLMService()
        let result = try? await service.validateAPIKey()
        XCTAssertEqual(result?.isSuccess, false)
        XCTAssertEqual(result?.errorCode, "ERR", "未分类错误应映射为 ERR")
    }

    // MARK: - ValidationResult 结构

    func testValidationResultStoresAllFields() {
        let result = LLMService.ValidationResult(
            isSuccess: true,
            latencyMS: 150,
            streamTested: true,
            streamOK: true,
            errorCode: nil,
            errorMessage: nil
        )
        XCTAssertTrue(result.isSuccess)
        XCTAssertEqual(result.latencyMS, 150)
        XCTAssertTrue(result.streamTested)
        XCTAssertTrue(result.streamOK)
    }

    // MARK: - 缺陷 #356 回归：流式探活返回空流不得误报 isSuccess == true

    func testValidateAPIKey_emptyStreamResponse_returnsFailureWithStreamEmptyCode() async throws {
        mockChat.stubStreamChunks = []
        let service = LLMService()
        let result = try await service.validateAPIKey()

        XCTAssertFalse(result.isSuccess, "流式信道未返回任何非空 chunk 时不得误报连通成功")
        XCTAssertTrue(result.streamTested, "应标记已执行流式信道测试")
        XCTAssertFalse(result.streamOK, "空流时 streamOK 必须为 false")
        XCTAssertEqual(result.errorCode, "STREAM_EMPTY")
    }

    // MARK: - 缺陷 #357 回归：LLMRequestBuilder 省略空白 system 消息、钳位异常 temperature 并过滤非正 maxTokens

    func testLLMRequestBuilder_sanitizesBlankSystemNanTemperatureAndNonPositiveMaxTokens() throws {
        let blankSystemMsgs = LLMRequestBuilder.systemUserMessages(systemPrompt: "   \n ", userPrompt: "hi")
        XCTAssertEqual(blankSystemMsgs.count, 1, "纯空白 systemPrompt 应省略空 system 消息以兼容严格网关")
        XCTAssertEqual(blankSystemMsgs.first?[LLMConstants.APIKey.role], LLMConstants.Role.user)

        let nanBody = LLMRequestBuilder.body(
            model: "test-model",
            messages: blankSystemMsgs,
            temperature: .nan,
            maxTokens: 0
        )
        XCTAssertTrue(JSONSerialization.isValidJSONObject(nanBody), "NaN temperature 回退后必须可安全序列化为 JSON")
        XCTAssertNil(nanBody[LLMConstants.APIKey.maxTokens], "maxTokens <= 0 不得写入请求体")
        let temp = try XCTUnwrap(nanBody[LLMConstants.APIKey.temperature] as? Double)
        XCTAssertEqual(temp, AppConfig.AI.defaultTemperature, accuracy: 0.0001)

        let clampedBody = LLMRequestBuilder.body(
            model: "test-model",
            messages: blankSystemMsgs,
            temperature: 9.9,
            maxTokens: -10
        )
        XCTAssertEqual(try XCTUnwrap(clampedBody[LLMConstants.APIKey.temperature] as? Double), 2.0, accuracy: 0.0001)
        XCTAssertNil(clampedBody[LLMConstants.APIKey.maxTokens])
    }
}

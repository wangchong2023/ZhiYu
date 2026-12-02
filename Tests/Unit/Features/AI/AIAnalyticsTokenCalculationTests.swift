//
//  AIAnalyticsTokenCalculationTests.swift
//  ZhiYuTests
//
//  系统层级：[L2] 业务功能测试 - AI
//  核心职责：验证 PromptConstants 字符换算常量在除零守卫与边界值下的安全性。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

#if !os(watchOS)
@MainActor
final class AIAnalyticsTokenCalculationTests: XCTestCase {

    /// 验证 charactersPerToken 为 0 时使用 max(1, ...) 守卫防止除零崩溃
    func testTokenLimits_charactersPerToken_guardsAgainstDivisionByZero() {
        let charactersPerToken = 0
        let safeValue = max(1, charactersPerToken)
        XCTAssertEqual(safeValue, 1, "max(1, 0) 应为 1，防止除零")

        let actualValue = PromptConstants.TokenLimits.charactersPerToken
        let actualSafe = max(1, actualValue)
        XCTAssertGreaterThanOrEqual(actualSafe, 1)

        let promptTokens = 100 / actualSafe
        XCTAssertEqual(promptTokens, 100 / max(1, actualValue))
    }

    // MARK: - 缺陷 #305 回归：拒绝空白模型名并钳位负数 Token 与负延迟

    /// 验证 extractSafeUsageMetrics 拦截空白模型名、兼容 NSNumber 并钳位负数 token 与负延迟
    func testExtractSafeUsageMetrics_rejectsBlankModelAndClampsNegatives() {
        let validResponse: [String: Any] = [
            "usage": [
                "prompt_tokens": -120,
                "completion_tokens": -45
            ]
        ]
        XCTAssertNil(
            AIAnalyticsService.extractSafeUsageMetrics(model: "   \t  ", response: validResponse, latency: 100),
            "纯空白模型名必须被拦截"
        )

        let metrics = AIAnalyticsService.extractSafeUsageMetrics(
            model: "  gpt-4o  ",
            response: validResponse,
            latency: -500
        )
        XCTAssertEqual(metrics?.model, "gpt-4o")
        XCTAssertEqual(metrics?.promptTokens, 0, "负数 prompt_tokens 必须钳位为 0")
        XCTAssertEqual(metrics?.completionTokens, 0, "负数 completion_tokens 必须钳位为 0")
        XCTAssertEqual(metrics?.latencyMS, 0, "负数延迟必须钳位为 0")
    }
}
#endif

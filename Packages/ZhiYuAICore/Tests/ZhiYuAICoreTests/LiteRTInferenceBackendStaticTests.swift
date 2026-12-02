//
//  LiteRTInferenceBackendStaticTests.swift
//  ZhiYuAICoreTests
//
//  系统层级：[ZhiYuAICoreTests]
//  核心职责：缺陷 #289 回归——验证 LiteRTInferenceBackend 静态辅助方法在
//           取消路径/零 generatedChars/空 thought 等边界情况下的行为正确性。

import XCTest
@testable import ZhiYuAICore

final class LiteRTInferenceBackendStaticTests: XCTestCase {

    // MARK: - computeStreamMetrics 边界

    /// generatedChars 为 0 时不崩溃，decode TPS 返回正数（最小估算 1 token）
    func testComputeStreamMetrics_zeroGeneratedChars_noCrashAndPositiveTPS() {
        let start: UInt64 = 1_000_000_000  // 1秒基准
        let end: UInt64   = 2_000_000_000  // 2秒
        let (ttftMs, decodeTPS) = LiteRTInferenceBackend.computeStreamMetrics(
            startNano: start,
            firstTokenNano: nil,
            endNano: end,
            generatedChars: 0           // 取消路径：0 个字符
        )
        // 不崩溃是核心断言，同时校验返回值合理性
        XCTAssertGreaterThanOrEqual(ttftMs, 0.0,
            "TTFT 不应为负数，实际：\(ttftMs)")
        XCTAssertGreaterThan(decodeTPS, 0.0,
            "decodeTPS 在 generatedChars=0 时应至少返回最小估算正值，实际：\(decodeTPS)")
    }

    /// firstTokenNano 存在时 TTFT 应小于总时间
    func testComputeStreamMetrics_withFirstTokenNano_ttftLessThanTotal() {
        let start: UInt64 = 0
        let first: UInt64 = 500_000_000   // 0.5秒
        let end: UInt64 = 2_000_000_000 // 2秒
        let (ttftMs, _) = LiteRTInferenceBackend.computeStreamMetrics(
            startNano: start,
            firstTokenNano: first,
            endNano: end,
            generatedChars: 100
        )
        XCTAssertEqual(ttftMs, 500.0, accuracy: 1.0,
            "TTFT 应约为 500ms，实际：\(ttftMs)")
    }

    /// endNano < startNano（时钟回拨边界）时不崩溃，返回非负值
    func testComputeStreamMetrics_clockWrapAround_noCrash() {
        let (ttftMs, decodeTPS) = LiteRTInferenceBackend.computeStreamMetrics(
            startNano: 1_000_000_000,
            firstTokenNano: nil,
            endNano: 0,                 // 时钟回拨
            generatedChars: 50
        )
        XCTAssertGreaterThanOrEqual(ttftMs, 0.0, "时钟回拨下 TTFT 不应为负")
        XCTAssertGreaterThan(decodeTPS, 0.0, "时钟回拨下 TPS 应使用最小 elapsed 兜底")
    }

    // MARK: - extractChunkPayloads 边界

    /// thought 和 text 均非空时，应产出两个 payload
    func testExtractChunkPayloads_bothNonEmpty_twoPayloads() {
        let payloads = LiteRTInferenceBackend.extractChunkPayloads(
            thought: "思考过程",
            text: "最终回答"
        )
        XCTAssertEqual(payloads.count, 2,
            "thought 非空 + text 非空应产出 2 个 payload，实际：\(payloads.count)")
    }

    /// thought 为 nil 时，只产出 text payload
    func testExtractChunkPayloads_nilThought_oneTextPayload() {
        let payloads = LiteRTInferenceBackend.extractChunkPayloads(
            thought: nil,
            text: "回答"
        )
        XCTAssertEqual(payloads.count, 1, "thought=nil 应只产出 1 个 payload")
    }

    /// thought 为空字符串时，不产出 thought payload（视为无效）
    func testExtractChunkPayloads_emptyThought_noThoughtPayload() {
        let payloads = LiteRTInferenceBackend.extractChunkPayloads(
            thought: "",
            text: "回答"
        )
        XCTAssertEqual(payloads.count, 1,
            "空 thought 不应产出 thought payload，实际：\(payloads.count)")
    }

    /// text 为空字符串时，不产出 text payload
    func testExtractChunkPayloads_emptyText_noTextPayload() {
        let payloads = LiteRTInferenceBackend.extractChunkPayloads(
            thought: "思考",
            text: ""
        )
        XCTAssertEqual(payloads.count, 1,
            "空 text 不应产出 text payload，实际：\(payloads.count)")
    }

    /// thought 和 text 均为空时，产出 0 个 payload
    func testExtractChunkPayloads_bothEmpty_zeroPayloads() {
        let payloads = LiteRTInferenceBackend.extractChunkPayloads(
            thought: "",
            text: ""
        )
        XCTAssertEqual(payloads.count, 0,
            "两者均空时应产出 0 个 payload，实际：\(payloads.count)")
    }

    // MARK: - isRuntimeLinked

    /// isRuntimeLinked 应返回明确 Bool，不崩溃
    func testIsRuntimeLinked_returnsBoolWithoutCrash() {
        // 不要求值为 true 或 false（取决于运行环境），只要不崩溃
        let linked = LiteRTInferenceBackend.isRuntimeLinked
        XCTAssertTrue(linked == true || linked == false,
            "isRuntimeLinked 应返回明确的 Bool，不崩溃")
    }
}

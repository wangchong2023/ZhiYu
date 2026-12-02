//
//  JSONRepairProcessorNestedTests.swift
//  ZhiYuAICoreTests
//
//  系统层级：[ZhiYuAICoreTests]
//  核心职责：缺陷 #288 回归——验证 extractOutermostJSONSlice 在嵌套对象/尾随文本/
//           嵌套数组场景下正确定位根级闭合括号，不再误截或多截。

import XCTest
@testable import ZhiYuAICore

final class JSONRepairProcessorNestedTests: XCTestCase {

    // MARK: - 缺陷 #288：嵌套对象场景

    /// 嵌套对象完整输入应保持完整，不因内层 `}` 被截断
    func testNestedObject_preservedIntact() {
        let input = #"{"outer": {"inner": 1}}"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "嵌套对象应为合法 JSON，实际：\(result)"
        )
        XCTAssertTrue(result.contains("\"inner\""),
            "嵌套 key `inner` 应保留，实际：\(result)")
        XCTAssertTrue(result.contains("\"outer\""),
            "外层 key `outer` 应保留，实际：\(result)")
    }

    /// 三层嵌套对象完整输入应保持完整
    func testTripleNestedObject_preservedIntact() {
        let input = #"{"a": {"b": {"c": 42}}}"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "三层嵌套对象应为合法 JSON，实际：\(result)"
        )
    }

    // MARK: - 缺陷 #288：尾随文本截断

    /// 对象后跟尾随中文注释 `}` 时，只提取对象部分，不截入尾随文本
    func testObjectWithTrailingChineseComment_onlyObjectExtracted() {
        let input = #"{"key": "value"} 注：这是说明 }"#
        let result = JSONRepairProcessor.repair(input)
        // 至少必须能解析出合法 JSON
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "提取后的 JSON 应合法，实际：\(result)"
        )
        // 结果不应包含尾随中文文本
        XCTAssertFalse(result.contains("注："),
            "尾随文本不应截入 JSON 结果，实际：\(result)")
    }

    /// 对象后跟英文尾随文本时，只提取对象部分
    func testObjectWithTrailingEnglishText_onlyObjectExtracted() {
        let input = #"{"key": "value"} trailing text }"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "提取后的 JSON 应合法，实际：\(result)"
        )
        XCTAssertFalse(result.contains("trailing"),
            "尾随文本不应截入 JSON 结果，实际：\(result)")
    }

    // MARK: - 缺陷 #288：数组场景

    /// 嵌套数组完整输入应保持完整
    func testNestedArray_preservedIntact() {
        let input = #"[{"id": 1}, {"id": 2}]"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "嵌套数组应为合法 JSON，实际：\(result)"
        )
    }

    /// 字符串值内含 `}` 时不应被误当作闭合括号
    func testStringValueContainingClosingBrace_notMistreatedAsClose() {
        let input = #"{"template": "Hello {name}"}"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "字符串值内的 `}` 不应截断 JSON，实际：\(result)"
        )
    }

    // MARK: - 缺陷 #288：前缀说明文字剥离

    /// 对象前有说明文字时应正确定位 JSON 起始位置
    func testPrefixTextBeforeObject_correctlyStripped() {
        let input = #"以下是 JSON 结果：{"ok": true}"#
        let result = JSONRepairProcessor.repair(input)
        XCTAssertNotNil(
            try? JSONSerialization.jsonObject(with: Data(result.utf8)),
            "前缀说明文字应被剥离，实际：\(result)"
        )
    }
}

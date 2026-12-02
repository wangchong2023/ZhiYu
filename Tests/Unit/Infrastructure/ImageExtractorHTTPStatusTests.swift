//
//  ImageExtractorHTTPStatusTests.swift
//  ZhiYuTests
//
//  系统层级：[Unit Test / Infrastructure]
//  核心职责：缺陷 #290 回归——验证 ImageExtractor.parseImageURLs 的去重逻辑
//           以及 parseImageURLs 对含前导空格 src 的正确处理。

import XCTest
@testable import ZhiYuUnitTestHost

final class ImageExtractorHTTPStatusTests: XCTestCase {

    private var extractor: ImageExtractor!

    override func setUp() {
        super.setUp()
        extractor = ImageExtractor()
    }

    // MARK: - 缺陷 #290：parseImageURLs 去重

    /// 相同 URL 出现多次时，解析结果中只保留一个（去重）
    func testParseImageURLs_duplicateSrcs_deduplicatedToOne() {
        let html = """
        <img src="https://example.com/photo.jpg">
        <img src="https://example.com/photo.jpg">
        <img src="https://example.com/photo.jpg">
        """
        let urls = extractor.parseImageURLs(from: html, baseURL: nil)
        XCTAssertEqual(urls.count, 1,
            "重复 src 应去重为 1 个，实际 count=\(urls.count)")
        XCTAssertEqual(urls.first?.absoluteString, "https://example.com/photo.jpg")
    }

    /// 不同 URL 不应被去重
    func testParseImageURLs_distinctSrcs_allPreserved() {
        let html = """
        <img src="https://example.com/a.jpg">
        <img src="https://example.com/b.jpg">
        """
        let urls = extractor.parseImageURLs(from: html, baseURL: nil)
        XCTAssertEqual(urls.count, 2,
            "不同 URL 不应被去重，实际 count=\(urls.count)")
    }

    /// 顺序相同的重复图片混合不同图片时，唯一 URL 保持原始首次出现顺序
    func testParseImageURLs_mixedDuplicates_orderPreserved() {
        let html = """
        <img src="https://example.com/first.jpg">
        <img src="https://example.com/second.jpg">
        <img src="https://example.com/first.jpg">
        """
        let urls = extractor.parseImageURLs(from: html, baseURL: nil)
        XCTAssertEqual(urls.count, 2, "去重后应有 2 个唯一 URL")
        XCTAssertTrue(urls[0].absoluteString.contains("first"), "首次出现顺序应保留")
        XCTAssertTrue(urls[1].absoluteString.contains("second"), "第二个唯一 URL 应为 second")
    }

    // MARK: - 缺陷 #290：src 前导/尾随空格处理

    /// src 属性值含前导空格时仍应成功解析
    func testParseImageURLs_srcWithLeadingSpace_parsed() {
        let html = #"<img src=" https://example.com/space.jpg">"#
        let urls = extractor.parseImageURLs(from: html, baseURL: nil)
        // 修复后 trim 能正确处理空格，URL 应成功解析
        XCTAssertEqual(urls.count, 1,
            "含前导空格的 src 应被正确解析，实际 count=\(urls.count)")
    }

    /// src 属性值含尾随空格时仍应成功解析
    func testParseImageURLs_srcWithTrailingSpace_parsed() {
        let html = #"<img src="https://example.com/trail.jpg ">"#
        let urls = extractor.parseImageURLs(from: html, baseURL: nil)
        XCTAssertEqual(urls.count, 1,
            "含尾随空格的 src 应被正确解析，实际 count=\(urls.count)")
    }

    // MARK: - 状态码边界（使用 formatOCRResults 验证辅助方法）

    /// formatOCRResults 在 results 为空时返回空字符串
    func testFormatOCRResults_emptyResults_returnsEmptyString() {
        let result = ImageExtractor.formatOCRResults([])
        XCTAssertEqual(result, "", "空 results 应返回空字符串")
    }

    /// formatOCRResults 在有结果时返回非空 Markdown 引用块
    func testFormatOCRResults_nonEmptyResults_returnsMarkdownBlock() {
        let result = ImageExtractor.formatOCRResults(["1. 图片文字"])
        XCTAssertFalse(result.isEmpty, "非空 results 应返回 Markdown 引用块")
        XCTAssertTrue(result.contains(">"), "引用块应包含 `>` 符号")
    }
}

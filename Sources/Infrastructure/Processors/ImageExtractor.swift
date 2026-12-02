//
//  ImageExtractor.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/10.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：从 HTML/文档中提取图片 URL，下载并通过 OCR 识别嵌入文字到内容中

import Foundation
import UFPCore
import Dependencies

/// 网页/PDF/Office 图片提取 + OCR 处理器
struct ImageExtractor: Sendable {

    private let maxImageSize = AppConstants.Keys.ImportLimits.maxImageSizeBytes
    private let maxImages = AppConstants.Keys.ImportLimits.maxImagesPerPage
    @Dependency(\.ocrService) private var ocrService: any OCRServiceProtocol

    // MARK: - HTML

    /// 从 HTML 内容中提取图片、下载并 OCR，返回追加的 Markdown 文本
    func extractImagesFromHTML(_ html: String, baseURL: URL?) async -> String {
        let imgURLs = parseImageURLs(from: html, baseURL: baseURL)
        guard !imgURLs.isEmpty else { return "" }

        let urls = Array(imgURLs.prefix(maxImages))
        var results: [String] = []
        var okCount = 0

        for url in urls {
            if Task.isCancelled { break }
            guard let data = await downloadImage(url) else { continue }
            if data.count > maxImageSize { continue }
            if Task.isCancelled { break }
            await ocrAndAppend(data: data, okCount: &okCount, results: &results, template: ProcessorConstants.OCRAnnotation.htmlImageTemplate)
        }

        return Self.formatOCRResults(results)
    }

    // MARK: - PDF

    /// 从 PDF 文件提取页面图像并 OCR
    func extractImagesFromPDF(at url: URL, pdfService: any PDFServiceProtocol) async -> String {
        let images = await pdfService.extractImages(from: url)
        return await ocrImageBatch(images, prefix: ProcessorConstants.FileFormat.pdf)
    }

    // MARK: - Office (DOCX/XLSX ZIP)

    /// 从 DOCX/XLSX 文件中提取嵌入图片并 OCR
    func extractImagesFromOfficeFile(at url: URL) async -> String {
        let imageFolders = ProcessorConstants.OOXML.imageMediaFolders
        var allData: [Data] = []

        guard let archive = ZipUtility.readZipArchive(at: url) else { return "" }
        let sortedEntries = archive.sorted {
            $0.key.localizedStandardCompare($1.key) == .orderedAscending
        }
        for (path, data) in sortedEntries {
            if Task.isCancelled { break }
            let lower = path.lowercased()
            guard imageFolders.contains(where: { lower.hasPrefix($0) }) else { continue }
            guard AppConstants.Keys.ImportLimits.imageExtensions.contains(where: { lower.hasSuffix($0) }) else { continue }
            let excluded = AppConstants.Keys.ImportLimits.officeImageExcludeKeywords
            guard excluded.allSatisfy({ !lower.contains($0) }) else { continue }
            if data.count <= maxImageSize {
                allData.append(data)
            }
        }
        let limited = Array(allData.prefix(maxImages))
        return await ocrImageBatch(limited, prefix: ProcessorConstants.FileFormat.office)
    }

    // MARK: - OCR 批处理

    func ocrImageBatch(_ dataList: [Data], prefix: String) async -> String {
        var results: [String] = []
        var okCount = 0

        for data in dataList {
            if Task.isCancelled { break }
            await ocrAndAppend(data: data, okCount: &okCount, results: &results, template: ProcessorConstants.OCRAnnotation.prefixedImageTemplate, prefixArgs: prefix)
        }
        return Self.formatOCRResults(results)
    }

    // MARK: - 共享辅助

    /// 统一的 OCR 单图处理 + 计数 + 结果追加辅助，消除 extractImagesFromHTML / ocrImageBatch 两处重复的 guard + okCount + append 样板。
    /// - Parameters:
    ///   - data: 待 OCR 的图像数据
    ///   - okCount: 当前成功计数（传入 inout，成功时自增）
    ///   - results: 结果数组（传入 inout，成功时追加格式化字符串）
    ///   - template: 格式化模板（含 okCount 与 text 占位符）
    ///   - templateArgs: 模板前缀参数（HTML 模板无前缀，Office 模板含 prefix）
    /// - Returns: 无（通过 inout 参数输出）
    private func ocrAndAppend(data: Data, okCount: inout Int, results: inout [String], template: String, prefixArgs: CVarArg...) async {
        guard data.count <= maxImageSize,
              let text = await ocrImage(data),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        okCount += 1
        if prefixArgs.isEmpty {
            results.append(String(format: template, okCount, text))
        } else {
            results.append(String(format: template, prefixArgs[0], okCount, text))
        }
    }

    /// 格式化 OCR 结果为 Markdown 引用块，消除 extractImagesFromHTML / ocrImageBatch 两处重复的 `guard !results.isEmpty` + 拼接样板。
    static func formatOCRResults(_ results: [String]) -> String {
        guard !results.isEmpty else { return "" }
        return "\n\n> \(L10n.Ingest.imageOCRLabel)\n\(results.joined(separator: "\n"))"
    }

    // MARK: - HTML 解析

    /// 从 HTML 中提取所有 <img> 标签的 src 属性（去重并保持原始顺序）
    func parseImageURLs(from html: String, baseURL: URL?) -> [URL] {
        guard let pattern = try? Regex(ProcessorConstants.HTMLRegex.imgSrcTag) else { return [] }
        var urls: [URL] = []
        var seen: Set<URL> = []
        for match in html.matches(of: pattern) {
            let output = match.output
            guard let src = output[output.startIndex.advanced(by: 1)].substring else { continue }
            let trimmedSrc = String(src).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSrc.isEmpty,
                  let url = resolveURL(trimmedSrc, baseURL: baseURL) else { continue }
            // 过滤明显不是图片的 URL（SVG 跳过，图标太小）
            let ext = url.pathExtension.lowercased()
            guard ext != ProcessorConstants.FileFormat.svg else { continue }
            // VULN-007 修复：SSRF 防护 — 拒绝内网/环回/链路本地图片地址
            guard SSRFGuard.isSafeURL(url) else { continue }
            if seen.insert(url).inserted {
                urls.append(url)
            }
        }
        return urls
    }

    // MARK: - 下载

    private func downloadImage(_ url: URL) async -> Data? {
        // VULN-007 修复：SSRF 防护 — 下载前再次校验（防止 resolveURL 绕过）
        guard SSRFGuard.isSafeURL(url) else { return nil }
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = AppConstants.Keys.ImportLimits.imageDownloadTimeoutSeconds
        // VULN-290 修复：逐跳校验重定向目标，禁止跳到内网地址
        let session = URLSession(
            configuration: config,
            delegate: SSRFRedirectGuardDelegate(),
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(from: url)
            // VULN-290 修复：校验 HTTP 响应状态码，4xx/5xx 错误页面直接拒绝
            guard let http = response as? HTTPURLResponse,
                  SystemConstants.HTTPStatusCode.isSuccess(http.statusCode),
                  !data.isEmpty else { return nil }
            return data
        } catch {
            return nil
        }
    }

    // MARK: - OCR

    private func ocrImage(_ data: Data) async -> String? {
        guard let image = AppImage(data: data) else { return nil }
        return try? await ocrService.recognizeText(from: image)
    }

    // MARK: - Helpers

    /// 下载重定向守卫：对每一跳目标重新执行 SSRF 校验，不安全则取消重定向
    private final class SSRFRedirectGuardDelegate: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let url = request.url, SSRFGuard.isSafeURL(url) else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    private enum SchemeConstants {
        static let allowedSchemes: Set<String> = ["http", "https"]
    }

    private func resolveURL(_ src: String, baseURL: URL?) -> URL? {
        let lowerSrc = src.lowercased()
        let resolved: URL?
        if lowerSrc.hasPrefix(SystemConstants.URLScheme.http) || lowerSrc.hasPrefix(SystemConstants.URLScheme.https) {
            resolved = URL(string: src)
        } else if src.hasPrefix(ProcessorConstants.MarkdownSyntax.doubleSlash) {
            resolved = URL(string: "\(ProcessorConstants.WebScraper.httpsPrefix)\(src)")
        } else if let base = baseURL {
            // 原生相对解析，保留 query string（?w=800）与 fragment
            resolved = URL(string: src, relativeTo: base)?.absoluteURL
        } else {
            resolved = nil
        }

        // 协议白名单：仅允许 HTTP/HTTPS，拦截 javascript:/data:/file: 等非网络协议
        guard let candidate = resolved,
              let scheme = candidate.scheme?.lowercased(),
              SchemeConstants.allowedSchemes.contains(scheme) else {
            return nil
        }
        return candidate
    }
}

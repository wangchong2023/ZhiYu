//
//  WebScraperProcessor.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：文档处理器：Markdown 解析、文本分块、图谱布局、网页抓取。
//
import Foundation
import UFPCore

/// 网页抓取处理器责任链接口
protocol WebScraperHandler: Sendable {
    var next: WebScraperHandler? { get }

    /// 处理
    /// /// - Parameter url: url
    /// /// - Parameter startTime: 启动Time
    func handle(url: URL, startTime: Date) async throws -> (markdown: String, title: String)
}

extension WebScraperHandler {

    /// 记录日志Scraper
    /// /// - Parameter url: url
    /// /// - Parameter msg: msg
    /// /// - Parameter length: length
    /// /// - Parameter startTime: 启动Time
    func logScraper(url: URL, msg: String, length: Int, startTime: Date) {
        let duration = Date().timeIntervalSince(startTime)
        Logger.shared.addLog(
            action: .ingest,
            target: url.host ?? url.absoluteString,
            details: String(format: ProcessorConstants.WebScraper.logDetailsTemplate, msg, length),
            duration: duration,
            startTime: startTime,
            endTime: Date(),
            module: ProcessorConstants.Module.webScraper
        )
    }

    /// 统一的抓取成功处理：记录成功日志并从 HTML 提取 Markdown，消除各 Handler 间的重复样板。
    /// - Parameters:
    ///   - url: 抓取目标 URL
    ///   - htmlContent: 抓取到的 HTML 原文
    ///   - successLog: 成功日志消息
    ///   - startTime: 抓取开始时间
    /// - Returns: 提取后的 (markdown, title) 元组
    func handleScraperSuccess(url: URL, htmlContent: String, successLog: String, startTime: Date) -> (markdown: String, title: String) {
        logScraper(url: url, msg: successLog, length: htmlContent.count, startTime: startTime)
        return DumbExtractorHandler.extractFromHTML(htmlContent)
    }
}

/// 网页内容提取处理器：负责从 URL 提取 Markdown 内容
/// 使用责任链模式 (Chain of Responsibility) 以消除深层嵌套
final class WebScraperProcessor: Sendable {

    enum ScraperError: Error {
        case invalidURL
        case networkError(Error)
        case parsingFailed
        case chainExhausted
    }

    private let chain: WebScraperHandler

    /// 初始化网页抓取处理器。
    /// - Parameter chainHead: 责任链首节点。默认 nil 构建真实抓取链（Jina → Googlebot → Archive → DumbExtractor）；
    ///   测试环境可注入测试专用链首（如 MockScraperHandler，定义于 Tests/Shared/Mocks/），避免生产代码内嵌测试逻辑。
    init(chainHead: WebScraperHandler? = nil) {
        // 构建抓取责任链: Jina -> Googlebot -> Archive -> DumbExtractor
        let dumbExtractor = DumbExtractorHandler(next: nil)
        let archive = ArchiveScraperHandler(next: dumbExtractor)
        let googlebot = GooglebotScraperHandler(next: archive)
        let jina = JinaScraperHandler(next: googlebot)
        self.chain = chainHead ?? jina
    }

    private enum URLValidationConstants {
        static let schemeDelimiter = "://"
        static let allowedSchemes: Set<String> = ["http", "https"]
        static let blockedSchemePrefixes: [String] = ["javascript:", "data:", "file:"]
    }

    /// 责任链遍历入口：按 Jina → Googlebot → Archive → DumbExtractor 顺序尝试抓取。
    /// 自动补全 https:// 前缀，拒绝空输入与非 http/https 危险协议（如 file://、javascript:）。
    func fetchMarkdown(from urlString: String) async throws -> (markdown: String, title: String) {
        try Task.checkCancellation()
        let startTime = Date()
        var normalizedString = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedString.isEmpty else {
            throw ScraperError.invalidURL
        }

        let lowercased = normalizedString.lowercased()
        let hasExplicitScheme = lowercased.contains(URLValidationConstants.schemeDelimiter)
            || URLValidationConstants.blockedSchemePrefixes.contains(where: { lowercased.hasPrefix($0) })
        if !hasExplicitScheme {
            normalizedString = SystemConstants.URLScheme.https + normalizedString
        }

        guard let url = URL(string: normalizedString),
              let scheme = url.scheme?.lowercased(),
              URLValidationConstants.allowedSchemes.contains(scheme),
              let host = url.host,
              !host.isEmpty else {
            throw ScraperError.invalidURL
        }

        // VULN-006 修复：SSRF 防护 — 拒绝内网/环回/链路本地地址
        guard SSRFGuard.isSafeURL(url) else {
            Logger.shared.warning("[WebScraper] SSRF 拦截: \(url.host ?? "unknown")")
            throw ScraperError.invalidURL
        }

        return try await chain.handle(url: url, startTime: startTime)
    }
}

// MARK: - Handlers

/// Level 1: 通过 r.jina.ai 获取干净的 Markdown 内容。
/// Jina Reader 直接返回语义化 Markdown，是首选的高质量抓取方案。
struct JinaScraperHandler: WebScraperHandler {
    var next: WebScraperHandler?

    /// 处理
    /// /// - Parameter url: url
    /// /// - Parameter startTime: 启动Time
    /// /// - Returns: 返回值
    func handle(url: URL, startTime: Date) async throws -> (markdown: String, title: String) {
        do {
            let jinaURLString = "\(AppConfig.jinaReaderURL)\(url.absoluteString)"
            guard let jinaURL = URL(string: jinaURLString) else {
                throw WebScraperProcessor.ScraperError.invalidURL
            }

            var request = URLRequest(url: jinaURL)
            request.timeoutInterval = ProcessorConstants.WebScraper.jinaTimeoutInterval

            let content = try await fetchUTF8Content(for: request)

            let lines = content.components(separatedBy: .newlines)
            let extractedTitle = lines
                .first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(ProcessorConstants.MarkdownSyntax.h1Prefix) })
                .map { line -> String in
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    return String(trimmed.dropFirst(ProcessorConstants.MarkdownSyntax.h1Prefix.count))
                        .trimmingCharacters(in: .whitespaces)
                }
                .flatMap { $0.isEmpty ? nil : $0 }
            let title = extractedTitle ?? url.host ?? ""

            logScraper(url: url, msg: L10n.Ingest.Status.webscraperLevel1Success, length: content.count, startTime: startTime)
            return (content, title)

        } catch {
            return try await forwardToNext(error: error, url: url, startTime: startTime, failureLog: L10n.Ingest.Status.webscraperLevel1Failed)
        }
    }
}

/// Level 2: Jina 失败时，伪装 Googlebot 直连 HTML 并通过 DumbExtractor 转换为 Markdown。
struct GooglebotScraperHandler: WebScraperHandler {
    var next: WebScraperHandler?

    /// 处理
    /// /// - Parameter url: url
    /// /// - Parameter startTime: 启动Time
    /// /// - Returns: 返回值
    func handle(url: URL, startTime: Date) async throws -> (markdown: String, title: String) {
        var request = URLRequest(url: url)
        request.timeoutInterval = ProcessorConstants.WebScraper.directTimeoutInterval
        let ua = ["Mozilla/\(ProcessorConstants.WebScraper.mozillaVersion)", "(compatible;", "Googlebot/\(ProcessorConstants.WebScraper.googlebotVersion);", "+http://www.google.com/bot.html)"].joined(separator: ProcessorConstants.Whitespace.space)
        request.setValue(ua, forHTTPHeaderField: SystemConstants.HTTPHeader.userAgent)
        request.setValue("text/html,application/xhtml+xml,application/xml;q=\(ProcessorConstants.WebScraper.acceptQValueHigh),*/*;q=\(ProcessorConstants.WebScraper.acceptQValueLow)", forHTTPHeaderField: SystemConstants.HTTPHeader.accept)

        return try await fetchHTMLAndExtract(
            url: url,
            request: request,
            successLog: L10n.Ingest.Status.webscraperLevel2Success,
            failureLog: L10n.Ingest.Status.webscraperLevel2Failed,
            startTime: startTime,
            requireStatusCodeOk: false
        )
    }
}

/// Level 3: 前两级均失败时，通过 archive.org 获取历史网页快照作为兜底。
struct ArchiveScraperHandler: WebScraperHandler {
    var next: WebScraperHandler?

    /// 处理
    /// /// - Parameter url: url
    /// /// - Parameter startTime: 启动Time
    /// /// - Returns: 返回值
    func handle(url: URL, startTime: Date) async throws -> (markdown: String, title: String) {
        let archiveURLString = "\(APIPaths.webArchivePrefix)\(url.absoluteString)"
        guard let archiveURL = URL(string: archiveURLString) else {
            throw WebScraperProcessor.ScraperError.invalidURL
        }

        var archiveReq = URLRequest(url: archiveURL)
        archiveReq.timeoutInterval = ProcessorConstants.WebScraper.archiveTimeoutInterval
        let archiveUA = ProcessorConstants.WebScraper.desktopUserAgent
        archiveReq.setValue(archiveUA, forHTTPHeaderField: SystemConstants.HTTPHeader.userAgent)

        return try await fetchHTMLAndExtract(
            url: url,
            request: archiveReq,
            successLog: L10n.Ingest.Status.webscraperLevel3Success,
            failureLog: L10n.Ingest.Status.webscraperLevel3Failed,
            startTime: startTime
        )
    }
}

/// Level 4: 责任链末端——纯 HTML 文本提取器，直接抛出 chainExhausted。
/// 其静态方法 extractFromHTML 负责将原始 HTML 转换为简单 Markdown（标题 + 段落）。
struct DumbExtractorHandler: WebScraperHandler {
    var next: WebScraperHandler?

    /// 处理
    /// /// - Parameter url: url
    /// /// - Parameter startTime: 启动Time
    /// /// - Returns: 返回值
    func handle(url: URL, startTime: Date) async throws -> (markdown: String, title: String) {
        // 由于这只是一个抽取器，如果到了这里通常意味着需要直接对某个 html 执行抽取，但这里位于责任链末端。
        // 如果链条走到这里，说明所有前面的网络请求都失败了，抛出错误。
        throw WebScraperProcessor.ScraperError.chainExhausted
    }
    
    // MARK: - Dumb HTML Extractor
    
    /// 精简 HTML 文本提取器：按优先级提取 <article> → <main> → 全文，抽取 <title> 与 <p> 段落并转为简易 Markdown。
    /// - Parameter html: 原始 HTML 字符串
    /// - Returns: (markdown文本, 标题)
    static func extractFromHTML(_ html: String) -> (markdown: String, title: String) {
        // Step 1: 提取 <title> 并清洗 HTML 实体与嵌套标签
        let titleRegex = try? NSRegularExpression(pattern: ProcessorConstants.HTMLRegex.titleTag, options: [.caseInsensitive, .dotMatchesLineSeparators])
        var title = ""

        if let regex = titleRegex,
           let match = regex.firstMatch(in: html, options: [], range: NSRange(html.startIndex..., in: html)) {
            if let titleRange = Range(match.range(at: 1), in: html) {
                title = cleanHTMLTags(String(html[titleRange]))
            }
        }

        // Step 2: 优先提取 <article>，回退到 <main>，最终使用全文
        var contentToParse = html

        if let articleRegex = try? NSRegularExpression(pattern: ProcessorConstants.HTMLRegex.articleTag, options: [.caseInsensitive, .dotMatchesLineSeparators]),
           let match = articleRegex.firstMatch(in: html, options: [], range: NSRange(html.startIndex..., in: html)),
           let articleRange = Range(match.range(at: 1), in: html) {
            contentToParse = String(html[articleRange])
        } else if let mainRegex = try? NSRegularExpression(pattern: ProcessorConstants.HTMLRegex.mainTag, options: [.caseInsensitive, .dotMatchesLineSeparators]),
                   let match = mainRegex.firstMatch(in: html, options: [], range: NSRange(html.startIndex..., in: html)),
                   let mainRange = Range(match.range(at: 1), in: html) {
            contentToParse = String(html[mainRange])
        }

        // Step 3: 去除 <script> 和 <style> 标签（不区分大小写，防止大写 <SCRIPT> 逃逸）
        contentToParse = contentToParse.replacingOccurrences(
            of: ProcessorConstants.SanitizationRegex.scriptBlock,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        contentToParse = contentToParse.replacingOccurrences(
            of: ProcessorConstants.SanitizationRegex.styleBlockCaseInsensitive,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )

        // Step 4: 提取所有 <p> 段落并清洗 HTML 标签
        let pRegex = try? NSRegularExpression(pattern: ProcessorConstants.HTMLRegex.paragraphTag, options: [.caseInsensitive, .dotMatchesLineSeparators])
        var paragraphs: [String] = []

        if let regex = pRegex {
            let matches = regex.matches(in: contentToParse, options: [], range: NSRange(contentToParse.startIndex..., in: contentToParse))
            for match in matches {
                if let pRange = Range(match.range(at: 1), in: contentToParse) {
                    let rawParagraph = String(contentToParse[pRange])
                    let cleanParagraph = cleanHTMLTags(rawParagraph)
                    if !cleanParagraph.isEmpty {
                        paragraphs.append(cleanParagraph)
                    }
                }
            }
        }

        var markdown = "# \(title)\n\n"
        if paragraphs.isEmpty {
            markdown += ""
        } else {
            markdown += paragraphs.joined(separator: "\n\n")
        }

        return (markdown, title)
    }

    private enum HTMLEntityOrder {
        static let ampersandEntity = "&amp;"
    }

    /// 清洗 HTML 标签与字符实体：去除所有尖括号标签，按确定性顺序解码 HTML 实体（&amp; 最后解码，防止 &amp;lt; 双重解码）。
    static func cleanHTMLTags(_ text: String) -> String {
        var clean = text.replacingOccurrences(of: ProcessorConstants.SanitizationRegex.allTags, with: "", options: .regularExpression)
        for (entity, char) in ProcessorConstants.HTMLEntity.decodeMap where entity != HTMLEntityOrder.ampersandEntity {
            clean = clean.replacingOccurrences(of: entity, with: char)
        }
        if let ampChar = ProcessorConstants.HTMLEntity.decodeMap[HTMLEntityOrder.ampersandEntity] {
            clean = clean.replacingOccurrences(of: HTMLEntityOrder.ampersandEntity, with: ampChar)
        }
        return clean.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

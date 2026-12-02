//
//  iOSExportService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 iOSExport 模块的核心业务逻辑服务。
//
#if canImport(WebKit)
import Foundation
import WebKit
import UFPCore

/// JS 模板字面量转义符（注入 WebView 前需转义反斜杠/反引号/美元符号/行分隔符）
private enum JSTemplateEscape {
    static let backslash: String = SystemConstants.Character.backslash
    static let doubleBackslash: String = "\\\\"
    static let backtick: String = "`"
    static let escapedBacktick: String = "\\`"
    static let dollar: String = "$"
    static let escapedDollar: String = "\\$"
    static let lineSeparator: String = "\u{2028}"
    static let escapedLineSeparator: String = "\\u2028"
    static let paragraphSeparator: String = "\u{2029}"
    static let escapedParagraphSeparator: String = "\\u2029"
    static let scriptCloseTag: String = "</script"
    static let escapedScriptCloseTag: String = "<\\/script"
    static let defaultExportFileName: String = "export"
    static let unsafeFileNameTokens: [String] = ["..", "/", "\\", ":", "\"", "'", "\n", "\r"]
    static let replacementUnderscore: String = "_"
    static let leadingDotCharacter: Character = "."
    static let exportSlotRetryDelayMs: Int = 500
    static let headingPrefixChar: Character = "#"
    static let slideDelimiterPrefix: String = "## "
    static let dashBulletPrefix: String = "- "
    static let asteriskBulletPrefix: String = "* "
    static let bulletPrefixLength: Int = 2
    static let crlfSequence: String = "\r\n"
    static let crSequence: String = "\r"
    static let lfSequence: String = "\n"
    static let sanitizeContentDOMScript: String = """
    const sanitizeNode = (rootNode) => {
        if (!rootNode) return;
        rootNode.querySelectorAll('script, iframe, object, embed, link, meta').forEach(el => el.remove());
        rootNode.querySelectorAll('*').forEach(el => {
            Array.from(el.attributes).forEach(attr => {
                const name = attr.name.toLowerCase();
                const val = (attr.value || '').trim().toLowerCase();
                if (name.startsWith('on') || ((name === 'href' || name === 'src' || name === 'xlink:href') && (val.startsWith('javascript:') || val.startsWith('vbscript:')))) {
                    el.removeAttribute(attr.name);
                }
            });
        });
    };
    """
    static let resetContainersScript: String = """
    (() => {
        const contentNode = document.getElementById('content');
        if (contentNode) contentNode.innerHTML = '';
        const mermaidNode = document.getElementById('mermaid-root');
        if (mermaidNode) mermaidNode.innerHTML = '';
    })();
    """
}

/// iOS 导出服务实现
@MainActor
final class iOSExportService: NSObject, ExportServiceProtocol {
    private var webView: WKWebView?
    internal var isExporting = false
    
    override init() {
        super.init()
        setupWebView()
    }
    
    private func setupWebView() {
        // 本地 JS 库均通过 loadLocalJS 内联注入，禁用 allowFileAccessFromFileURLs 防止沙盒本地文件跨域泄露
        let config = WKWebViewConfiguration()
        
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 1000), configuration: config)
        webView?.navigationDelegate = self
        
        // 读取本地 JS 内容
        let pptxJS = loadLocalJS(named: "pptxgen.bundle")
        let markedJS = loadLocalJS(named: "marked.min")
        let mermaidJS = loadLocalJS(named: "mermaid.min")
        
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="utf-8">
            <script>\(pptxJS)</script>
            <script>\(markedJS)</script>
            <script>\(mermaidJS)</script>
            <style>
                body { font-family: -apple-system, sans-serif; padding: 40px; color: #333; line-height: 1.6; background-color: white; }
                h1 { color: #222; text-align: center; margin-bottom: 40px; padding-bottom: 10px; }
                pre { background: #f6f8fa; padding: 16px; border-radius: 8px; white-space: pre-wrap; word-break: break-all; }
                code { font-family: ui-monospace, monospace; }
                blockquote { border-left: 4px solid #dfe2e5; color: #6a737d; padding-left: 16px; margin-left: 0; }
                table { border-collapse: collapse; width: 100%; margin: 16px 0; }
                th, td { border: 1px solid #dfe2e5; padding: 8px 12px; }
                th { background-color: #f6f8fa; }
                #mermaid-root { width: 100%; display: flex; justify-content: center; }
                img { max-width: 100%; height: auto; }
            </style>
        </head>
        <body>
            <div id="content"></div>
            <div id="mermaid-root"></div>
        </body>
        </html>
        """
        webView?.loadHTMLString(html, baseURL: Bundle.main.bundleURL)
    }

    private func loadLocalJS(named name: String) -> String {
        if let url = Bundle.main.url(forResource: name, withExtension: "js"),
           let content = try? String(contentsOf: url, encoding: .utf8) {
            return content
        }
        return "// JS Library \(name) not found in Bundle"
    }

    /// 等待导出引擎空闲槽位（支持结构化并发取消传播；单次等待后复检，仍忙则抛 systemBusy）
    internal func waitForExportSlot() async throws {
        try Task.checkCancellation()
        if isExporting {
            try await Task.sleep(for: .milliseconds(JSTemplateEscape.exportSlotRetryDelayMs))
            try Task.checkCancellation()
            if isExporting { throw ExportError.systemBusy }
        }
    }

    /// 转义 JS 模板字面量特殊字符（反斜杠/反引号/美元符号/行分隔符/闭合 script 标签）
    internal static func escapeJSTemplateLiteral(_ raw: String) -> String {
        raw.replacingOccurrences(of: JSTemplateEscape.backslash, with: JSTemplateEscape.doubleBackslash)
            .replacingOccurrences(of: JSTemplateEscape.backtick, with: JSTemplateEscape.escapedBacktick)
            .replacingOccurrences(of: JSTemplateEscape.dollar, with: JSTemplateEscape.escapedDollar)
            .replacingOccurrences(of: JSTemplateEscape.lineSeparator, with: JSTemplateEscape.escapedLineSeparator)
            .replacingOccurrences(of: JSTemplateEscape.paragraphSeparator, with: JSTemplateEscape.escapedParagraphSeparator)
            .replacingOccurrences(of: JSTemplateEscape.scriptCloseTag, with: JSTemplateEscape.escapedScriptCloseTag, options: .caseInsensitive)
    }

    /// 转义内联 JSON 文本中的 JS 行/段分隔符与闭合 script 标签，防止脚本语法断裂或标签逃逸
    internal static func escapeJSONForInlineJS(_ json: String) -> String {
        json.replacingOccurrences(of: JSTemplateEscape.lineSeparator, with: JSTemplateEscape.escapedLineSeparator)
            .replacingOccurrences(of: JSTemplateEscape.paragraphSeparator, with: JSTemplateEscape.escapedParagraphSeparator)
            .replacingOccurrences(of: JSTemplateEscape.scriptCloseTag, with: JSTemplateEscape.escapedScriptCloseTag, options: .caseInsensitive)
    }

    /// 清洗导出文件名：移除路径穿越字符、斜杠、引号、控制字符/空字节、换行与前导点，异常或空串回退至默认名
    internal static func sanitizedExportFileName(_ raw: String) -> String {
        let withoutControlChars = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        let withoutLeadingDots = String(
            withoutControlChars
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .drop(while: { $0 == JSTemplateEscape.leadingDotCharacter })
        )
        let replaced = JSTemplateEscape.unsafeFileNameTokens.reduce(withoutLeadingDots) { partial, token in
            partial.replacingOccurrences(of: token, with: JSTemplateEscape.replacementUnderscore)
        }
        let cleaned = String(replaced.drop(while: { $0 == JSTemplateEscape.leadingDotCharacter }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let meaningful = cleaned.trimmingCharacters(
            in: CharacterSet(charactersIn: JSTemplateEscape.replacementUnderscore + String(JSTemplateEscape.leadingDotCharacter))
        )
        guard !cleaned.isEmpty, !meaningful.isEmpty, cleaned != PlatformConstants.PDFSecurity.currentDirectoryMarker else {
            return JSTemplateEscape.defaultExportFileName
        }
        return cleaned
    }

    /// 占用导出槽位并执行闭包；释放锁前同步完成 DOM 容器重置，杜绝前序清理覆盖后续请求内容
    private func withExportSlot<T: Sendable>(
        resetDOMOnFinish: Bool = true,
        _ body: @MainActor @Sendable (WKWebView) async throws -> T
    ) async throws -> T {
        try await waitForExportSlot()
        isExporting = true
        do {
            guard let webView = webView else { throw ExportError.engineNotReady }
            let result = try await body(webView)
            if resetDOMOnFinish {
                _ = try? await webView.evaluateJavaScript(JSTemplateEscape.resetContainersScript)
            }
            isExporting = false
            return result
        } catch {
            if resetDOMOnFinish, let webView = webView {
                _ = try? await webView.evaluateJavaScript(JSTemplateEscape.resetContainersScript)
            }
            isExporting = false
            throw error
        }
    }

    /// 导出ToPDF
    /// - Parameter markdown: markdown
    /// - Parameter fileName: fileName
    /// - Returns: 链接
    func exportToPDF(markdown: String, fileName: String) async throws -> URL {
        let escapedMarkdown = Self.escapeJSTemplateLiteral(markdown)
        return try await withExportSlot { webView in
        
        let js = """
        (async () => {
            \(JSTemplateEscape.sanitizeContentDOMScript)
            const root = document.getElementById('mermaid-root');
            if (root) root.innerHTML = '';
            const content = document.getElementById('content');
            if (content) {
                content.innerHTML = marked.parse(`\(escapedMarkdown)`);
                sanitizeNode(content);
            }
            
            await new Promise(r => {
                if (document.readyState === 'complete') r();
                else window.addEventListener('load', r);
                setTimeout(r, 800);
            });
            return true;
        })();
        """
        _ = try await webView.evaluateJavaScript(js)
        
        return try await createPDF(fileName: fileName)
        }
    }

    /// 导出MindmapToPDF
    /// - Parameter mermaidCode: mermaidCode
    /// - Parameter fileName: fileName
    /// - Returns: 链接
    func exportMindmapToPDF(mermaidCode: String, fileName: String) async throws -> URL {
        let escapedCode = Self.escapeJSTemplateLiteral(mermaidCode)
        return try await withExportSlot { webView in
        let js = """
        (async () => {
            const content = document.getElementById('content');
            if (content) content.innerHTML = '';
            const root = document.getElementById('mermaid-root');
            if (!root) return false;
            
            mermaid.initialize({ startOnLoad: false, theme: 'neutral', securityLevel: 'strict', mindmap: { useMaxWidth: true } });
            try {
                const { svg } = await mermaid.render('mindmap-export', `\(escapedCode)`);
                root.innerHTML = svg;
            } catch (e) {
                root.textContent = '';
                const errNode = document.createElement('div');
                errNode.style.color = 'red';
                errNode.textContent = e && e.message ? e.message : String(e);
                root.appendChild(errNode);
            }
            await new Promise(r => setTimeout(r, 800));
            return true;
        })();
        """
        _ = try await webView.evaluateJavaScript(js)
        
        return try await createPDF(fileName: fileName)
        }
    }

    private func createPDF(fileName: String) async throws -> URL {
        guard let webView = webView else { throw ExportError.engineNotReady }
        
        return try await withCheckedThrowingContinuation { continuation in
            let config = WKPDFConfiguration()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                webView.createPDF(configuration: config) { result in
                    switch result {
                    case .success(let data):
                        guard Int64(data.count) >= AppConstants.ExportLimits.minValidPDFBytes else {
                            continuation.resume(throwing: ExportError.internalError("PDF_Content_Empty"))
                            return
                        }
                        let safeName = Self.sanitizedExportFileName(fileName)
                        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
                        do {
                            try data.write(to: url)
                            continuation.resume(returning: url)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
    
    /// 导出ToPPTX
    /// - Parameter markdown: markdown
    /// - Parameter fileName: fileName
    /// - Returns: 链接
    func exportToPPTX(markdown: String, fileName: String) async throws -> URL {
        let safeName = Self.sanitizedExportFileName(fileName)
        let slides = Self.parseMarkdownForSlides(markdown)
        let slidesJSON = try JSONEncoder().encode(slides)
        let slidesJSString = Self.escapeJSONForInlineJS(String(data: slidesJSON, encoding: .utf8) ?? "[]")

        return try await withExportSlot(resetDOMOnFinish: false) { webView in
        let js = """
        (async () => {
            const pptx = new PptxGenJS();
            pptx.title = "\(safeName)";
            pptx.layout = 'LAYOUT_16x9';
            
            const slidesData = \(slidesJSString);
            
            slidesData.forEach(data => {
                let slide = pptx.addSlide();
                slide.background = { fill: 'F5F7FA' };
                
                slide.addText(data.title, { 
                    x: 0.5, y: 0.5, w: '90%', h: 1, 
                    fontSize: 36, bold: true, color: '2D3436',
                    fontFace: 'Arial', align: 'center'
                });
                
                if (data.bullets && data.bullets.length > 0) {
                    slide.addText(data.bullets.map(b => ({ text: b, options: { bullet: true, indentLevel: 0, breakLine: true } })), { 
                        x: 1.0, y: 1.8, w: '80%', h: 3.5, 
                        fontSize: 20, color: '636E72', valign: 'top',
                        lineSpacing: 28
                    });
                }
                
                ""
            });
            
            const base64 = await pptx.write('base64');
            return base64;
        })();
        """
        
        guard let base64String = try await self.evaluatePPTXScript(webView, js: js) as? String,
              let data = Data(base64Encoded: base64String) else {
            throw ExportError.internalError("PPTX_Failed")
        }
        
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pptx")
        try data.write(to: url)
        return url
        }
    }
    
    internal struct SlideData: Codable, Equatable {
        let title: String
        let bullets: [String]
    }

    /// 执行 PPTX 生成脚本，将底层 WKWebView 错误统一包装为 ExportError
    private func evaluatePPTXScript(_ webView: WKWebView, js: String) async throws -> Any? {
        do {
            return try await webView.evaluateJavaScript(js)
        } catch {
            throw ExportError.internalError("PPTX_ScriptError: \(error.localizedDescription)")
        }
    }
    
    /// 按二级标题（`## `）切分幻灯片，仅剥离行首标题/列表标记而不破坏正文内的 `#`、`-`、`*`
    internal static func parseMarkdownForSlides(_ markdown: String) -> [SlideData] {
        let normalized = markdown
            .replacingOccurrences(of: JSTemplateEscape.crlfSequence, with: JSTemplateEscape.lfSequence)
            .replacingOccurrences(of: JSTemplateEscape.crSequence, with: JSTemplateEscape.lfSequence)
        let lines = normalized.components(separatedBy: JSTemplateEscape.lfSequence)

        var sections: [[String]] = []
        var currentSection: [String] = []
        for line in lines {
            if line.hasPrefix(JSTemplateEscape.slideDelimiterPrefix) && !currentSection.isEmpty {
                sections.append(currentSection)
                currentSection = [line]
            } else {
                currentSection.append(line)
            }
        }
        if !currentSection.isEmpty {
            sections.append(currentSection)
        }

        return sections.map { sectionLines in
            let rawTitle = sectionLines.first?.trimmingCharacters(in: .whitespaces) ?? ""
            let strippedHeading = rawTitle.drop(while: { $0 == JSTemplateEscape.headingPrefixChar })
            let title = String(strippedHeading).trimmingCharacters(in: .whitespaces)
            let bullets = sectionLines.dropFirst().compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix(JSTemplateEscape.dashBulletPrefix) || trimmed.hasPrefix(JSTemplateEscape.asteriskBulletPrefix) {
                    return String(trimmed.dropFirst(JSTemplateEscape.bulletPrefixLength)).trimmingCharacters(in: .whitespaces)
                }
                return nil
            }
            return SlideData(title: title, bullets: bullets)
        }
    }
}

extension iOSExportService: WKNavigationDelegate {

    /// webView回调
    /// - Parameter webView: webView
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Logger.shared.error("Export_Failed", error: error)
    }
}
#endif

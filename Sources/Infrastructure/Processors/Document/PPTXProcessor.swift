//
//  PPTXProcessor.swift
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

/// 简易原生 PPTX 生成器 (OpenXML 架构)
/// 遵循微软 OpenXML 标准，通过生成 XML 目录结构并使用系统 zip 工具打包。
///
/// 依赖注入：通过构造函数接收 `FileArchiverProtocol`，避免方法内 `@Inject`
/// 导致的全局 `ServiceContainer.shared` 状态污染（测试间 Mock 串扰）。
/// 生产环境使用 `shared` 单例（从 DI 容器解析 archiver），
/// 测试环境直接构造专用实例注入 Mock/真实 archiver。
final class PPTXProcessor {

    /// 压缩归档器（构造函数注入，隔离全局 DI 容器状态）
    private let archiver: any FileArchiverProtocol

    /// 构造函数注入 archiver
    /// - Parameter archiver: 文件归档器实现（生产用 ZIPFoundationArchiver，测试可注入 Mock）
    init(archiver: any FileArchiverProtocol) {
        self.archiver = archiver
    }

    struct Slide {
        let title: String
        let bullets: [String]
    }

    private enum XMLConstants {
        static let fallbackTitle = "Presentation"
        static let defaultFirstSlideTitle = "Slide 1"
        static let fileExtension = ".pptx"
        static let ampersand = "&"
        static let ampersandEntity = "&amp;"
        static let lessThan = "<"
        static let lessThanEntity = "&lt;"
        static let greaterThan = ">"
        static let greaterThanEntity = "&gt;"
        static let doubleQuote = "\""
        static let doubleQuoteEntity = "&quot;"
        static let singleQuote = "'"
        static let singleQuoteEntity = "&apos;"
        static let xmlMinPrintableScalar: UInt32 = 0x20
        static let xmlTabScalar: UInt32 = 0x09
        static let xmlLineFeedScalar: UInt32 = 0x0A
        static let xmlCarriageReturnScalar: UInt32 = 0x0D
        static let pathInvalidCharacters = CharacterSet(
            charactersIn: SystemConstants.Character.slash
                + SystemConstants.Character.backslash
                + SystemConstants.Character.dot
                + SystemConstants.Character.colon
                + SystemConstants.Character.asterisk
                + SystemConstants.Character.questionMark
                + SystemConstants.Character.doubleQuote
                + SystemConstants.Character.lessThan
                + SystemConstants.Character.greaterThan
                + SystemConstants.Character.pipe
        ).union(.controlCharacters).union(.newlines)
        static let h2Marker = "##"
        static let h1Marker = "#"
        static let h2Prefix = "## "
        static let crlf = "\r\n"
        static let carriageReturn = "\r"
        static let lineFeed = "\n"
    }

    /// 清理输出文件名，防止标题含 `/`、`\`、`..`、控制字符或跨平台非法字符触发路径穿越或写入失败
    internal static func sanitizeOutputFilename(_ rawTitle: String) -> String {
        let cleaned = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: XMLConstants.pathInvalidCharacters)
            .joined(separator: SystemConstants.Character.underscore)
            .trimmingCharacters(in: CharacterSet(charactersIn: SystemConstants.Character.underscore))
        return cleaned.isEmpty ? XMLConstants.fallbackTitle : cleaned
    }

    /// 过滤 XML 1.0 禁止的控制字符并转义保留实体，防止 PowerPoint / Keynote 报文件损坏
    internal static func escapeXML(_ text: String) -> String {
        let validScalars = text.unicodeScalars.filter { scalar in
            let v = scalar.value
            return v >= XMLConstants.xmlMinPrintableScalar
                || v == XMLConstants.xmlTabScalar
                || v == XMLConstants.xmlLineFeedScalar
                || v == XMLConstants.xmlCarriageReturnScalar
        }
        return String(String.UnicodeScalarView(validScalars))
            .replacingOccurrences(of: XMLConstants.ampersand, with: XMLConstants.ampersandEntity)
            .replacingOccurrences(of: XMLConstants.lessThan, with: XMLConstants.lessThanEntity)
            .replacingOccurrences(of: XMLConstants.greaterThan, with: XMLConstants.greaterThanEntity)
            .replacingOccurrences(of: XMLConstants.doubleQuote, with: XMLConstants.doubleQuoteEntity)
            .replacingOccurrences(of: XMLConstants.singleQuote, with: XMLConstants.singleQuoteEntity)
    }

    /// 生成
    /// - Parameter markdown: markdown
    /// - Parameter title: title
    /// - Returns: 链接
    func generate(markdown: String, title: String) async throws -> URL {
        try Task.checkCancellation()
        let slides = parseMarkdown(markdown)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. 创建目录结构
        try createDirectoryStructure(at: tempDir)

        // 2. 生成静态 XML 文件
        try generateContentTypes(at: tempDir, slideCount: slides.count)
        try generateRels(at: tempDir)
        try generatePresentation(at: tempDir, slideCount: slides.count)
        try generatePresentationRels(at: tempDir, slideCount: slides.count)

        // 3. 生成幻灯片内容
        for (index, slide) in slides.enumerated() {
            try Task.checkCancellation()
            try generateSlide(at: tempDir, slide: slide, index: index + 1)
        }

        // 4. 打包为 .pptx (本质是 zip)
        try Task.checkCancellation()
        let safeTitle = Self.sanitizeOutputFilename(title)
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(safeTitle + XMLConstants.fileExtension)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        try await archiver.zip(directory: tempDir, to: outputURL)
        return outputURL
    }

    /// 将 Markdown 文本解析为 Slide 数组：兼容 CRLF 与首行 `## `，仅剥离行首标题/列表前缀保护正文中的 `# ` / `- ` / `* `。
    internal func parseMarkdown(_ markdown: String) -> [Slide] {
        let normalized = markdown
            .replacingOccurrences(of: XMLConstants.crlf, with: XMLConstants.lineFeed)
            .replacingOccurrences(of: XMLConstants.carriageReturn, with: XMLConstants.lineFeed)
        let allLines = normalized.components(separatedBy: XMLConstants.lineFeed)

        var sections: [[String]] = []
        var currentSection: [String] = []
        for line in allLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == XMLConstants.h2Marker || trimmed.hasPrefix(XMLConstants.h2Prefix) {
                if !currentSection.isEmpty {
                    sections.append(currentSection)
                }
                currentSection = [line]
            } else if !currentSection.isEmpty || !trimmed.isEmpty {
                currentSection.append(line)
            }
        }
        if !currentSection.isEmpty {
            sections.append(currentSection)
        }

        if sections.isEmpty {
            return [Slide(title: XMLConstants.defaultFirstSlideTitle, bullets: [])]
        }

        return sections.enumerated().map { index, lines in
            let rawHeader = lines.first?.trimmingCharacters(in: .whitespaces) ?? ""
            let cleanedTitle = Self.stripLeadingHeadingPrefix(rawHeader)
            let title = cleanedTitle.isEmpty ? "Slide \(index + 1)" : cleanedTitle
            let bullets = lines.dropFirst().compactMap { Self.stripLeadingBulletPrefix($0) }
            return Slide(title: title, bullets: bullets)
        }
    }

    private static func stripLeadingHeadingPrefix(_ line: String) -> String {
        if line == XMLConstants.h2Marker || line == XMLConstants.h1Marker {
            return ""
        }
        if line.hasPrefix(XMLConstants.h2Prefix) {
            return String(line.dropFirst(XMLConstants.h2Prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        if line.hasPrefix(ProcessorConstants.MarkdownSyntax.h1Prefix) {
            return String(line.dropFirst(ProcessorConstants.MarkdownSyntax.h1Prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    private static func stripLeadingBulletPrefix(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(ProcessorConstants.MarkdownSyntax.bulletDash) {
            let content = String(trimmed.dropFirst(ProcessorConstants.MarkdownSyntax.bulletDash.count))
                .trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : content
        }
        if trimmed.hasPrefix(ProcessorConstants.MarkdownSyntax.bulletAsterisk) {
            let content = String(trimmed.dropFirst(ProcessorConstants.MarkdownSyntax.bulletAsterisk.count))
                .trimmingCharacters(in: .whitespaces)
            return content.isEmpty ? nil : content
        }
        return nil
    }

    /// 创建 OpenXML PPTX 所需的目录结构：_rels, ppt, ppt/slides, ppt/theme。
    private func createDirectoryStructure(at url: URL) throws {
        let dirs = ["_rels", "ppt", "ppt/_rels", "ppt/slides", "ppt/theme"]
        for dir in dirs {
            try FileManager.default.createDirectory(at: url.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
    }

    /// 生成 [Content_Types].xml — 声明包内文件类型与每张幻灯片的 MIME 映射。
    private func generateContentTypes(at url: URL, slideCount: Int) throws {
        var slideOverrides = ""
        if slideCount > 0 {
            for i in 1...slideCount {
                slideOverrides += "\n    <Override PartName=\"/ppt/slides/slide\(i).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
            }
        }
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="xml" ContentType="application/xml"/>
            <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
            <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>\(slideOverrides)
        </Types>
        """
        try xml.write(to: url.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
    }

    /// 生成 _rels/.rels — 顶级关系定义，指向主演示文稿。
    private func generateRels(at url: URL) throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
        </Relationships>
        """
        try xml.write(to: url.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
    }

    /// 生成 ppt/presentation.xml — 主演示文稿定义，包含幻灯片 ID 列表。
    private func generatePresentation(at url: URL, slideCount: Int) throws {
        var slideList = ""
        if slideCount > 0 {
            for i in 1...slideCount {
                slideList += ["<p:sldId", "id=\"\(ProcessorConstants.OOXML.pptxSlideIdBase + i)\"", "r:id=\"rId\(i + 1)\"/>"].joined(separator: " ")
            }
        }

        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
            <p:sldIdLst>\(slideList)</p:sldIdLst>
            <p:notesSz cx="9144000" cy="11430000"/>
        </p:presentation>
        """
        try xml.write(to: url.appendingPathComponent("ppt/presentation.xml"), atomically: true, encoding: .utf8)
    }

    /// 生成 ppt/_rels/presentation.xml.rels — 演示文稿关系文件，映射每张幻灯片与主题。
    private func generatePresentationRels(at url: URL, slideCount: Int) throws {
        var rels = ""
        if slideCount > 0 {
            for i in 1...slideCount {
                rels += "<Relationship Id=\"rId\(i + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide\(i).xml\"/>"
            }
        }

        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>
            \(rels)
        </Relationships>
        """
        try xml.write(to: url.appendingPathComponent("ppt/_rels/presentation.xml.rels"), atomically: true, encoding: .utf8)
    }

    /// 生成单张幻灯片 XML（ppt/slides/slideN.xml），包含标题栏与列表正文。
    /// 第一张幻灯片时同步生成默认主题 theme1.xml。
    private func generateSlide(at url: URL, slide: Slide, index: Int) throws {
        var bodyText = ""
        for bullet in slide.bullets {
            let escapedBullet = Self.escapeXML(bullet)
            bodyText += """
            <a:p>
                <a:pPr lvl="0"/>
                <a:r>
                    <a:rPr lang="zh-CN" smtClean="0"/>
                    <a:t>\(escapedBullet)</a:t>
                </a:r>
            </a:p>
            """
        }

        let escapedTitle = Self.escapeXML(slide.title)
        let xml = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
            <p:cSld>
                <p:spTree>
                    <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
                    <p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
                    <p:sp>
                        <p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
                        <p:spPr/>
                        <p:txBody>
                            <a:bodyPr/><a:lstStyle/>
                            <a:p><a:r><a:t>\(escapedTitle)</a:t></a:r></a:p>
                        </p:txBody>
                    </p:sp>
                    <p:sp>
                        <p:nvSpPr><p:cNvPr id="3" name="Content"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr>
                        <p:spPr/>
                        <p:txBody>
                            <a:bodyPr/><a:lstStyle/>
                            \(bodyText)
                        </p:txBody>
                    </p:sp>
                    <p:sp>
                        <p:nvSpPr><p:cNvPr id="4" name="SlideNumber"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr><p:ph type="sldNum" sz="quarter" idx="2"/></p:nvPr></p:nvSpPr>
                        <p:spPr/>
                        <p:txBody>
                            <a:bodyPr/><a:lstStyle/>
                            <a:p><a:fld id="{00000000-0000-0000-0000-000000000000}" type="slidenum"><a:rPr lang="en-US" smtClean="0"/><a:t>\(index)</a:t></a:fld></a:p>
                        </p:txBody>
                    </p:sp>
                </p:spTree>
            </p:cSld>
        </p:sld>
        """
        try xml.write(to: url.appendingPathComponent("ppt/slides/slide\(index).xml"), atomically: true, encoding: .utf8)

        // 生成默认主题 (简化)
        if index == 1 {
            let themeXml = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Office Theme">
                <a:themeElements><a:clrScheme name="Office"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="44546A"/></a:dk2><a:lt2><a:srgbClr val="E7E6E6"/></a:lt2><a:accent1><a:srgbClr val="4472C4"/></a:accent1><a:accent2><a:srgbClr val="ED7D31"/></a:accent2><a:accent3><a:srgbClr val="A5A5A5"/></a:accent3><a:accent4><a:srgbClr val="FFC000"/></a:accent4><a:accent5><a:srgbClr val="5B9BD5"/></a:accent5><a:accent6><a:srgbClr val="70AD47"/></a:accent6><a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme><a:fontScheme name="Office"><a:majorFont><a:latin panose="020F0302020204030204" pitchFamily="34" charset="0" typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont><a:minorFont><a:latin panose="020F0502020204030204" pitchFamily="34" charset="0" typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme><a:fmtScheme name="Office"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350" cap="flat" cmpd="sng" algn="ctr"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements>
            </a:theme>
            """
            try themeXml.write(to: url.appendingPathComponent("ppt/theme/theme1.xml"), atomically: true, encoding: .utf8)
        }
    }
}

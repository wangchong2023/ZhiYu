//
//  MermaidSanitizer.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/08/01.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：Mermaid 语法状态机清洗器（按 mermaid.js 开源规范移植）。
//
import Foundation
import UFPCore

/// Mermaid 语法状态机清洗器
public enum MermaidSanitizer {

    private enum Constants {
        static let fullMatchGroup: Int = 0
        static let nodeIDCaptureGroup: Int = 1
        static let labelCaptureGroup: Int = 2
        static let crlf = SystemConstants.Character.carriageReturn + SystemConstants.Character.newline
        static let preservedDeclarationPrefixes: [String] = [
            ProcessorConstants.MarkdownSyntax.hash,
            ProcessorConstants.MarkdownSyntax.codeFence,
            ProcessorConstants.MermaidSyntax.graph,
            ProcessorConstants.MermaidSyntax.flowchart,
            "sequenceDiagram",
            "classDiagram",
            "stateDiagram",
            "erDiagram",
            "gantt",
            "pie"
        ]
    }

    /// 使用状态机清洗与修复 Mermaid 节点的语法
    /// - Parameter code: 原始 Mermaid 代码
    /// - Returns: 经转义与结构纠错后的 Mermaid 代码
    public static func sanitize(_ code: String) -> String {
        let normalizedCode = code
            .replacingOccurrences(of: Constants.crlf, with: ProcessorConstants.Whitespace.newline)
            .replacingOccurrences(of: SystemConstants.Character.carriageReturn, with: ProcessorConstants.Whitespace.newline)
        let lines = normalizedCode.components(separatedBy: ProcessorConstants.Whitespace.newline)
        var sanitizedLines: [String] = []

        LineIterationHelpers.iterateTrimmedLines(lines) { trimmed, line in
            // 保留标题、关键字、图表类型结构声明
            if trimmed == ProcessorConstants.MermaidSyntax.mindmap
                || Constants.preservedDeclarationPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
                sanitizedLines.append(line)
                return
            }

            // 对带 [内容] 或 (内容) 的节点文本进行安全转义处理
            let sanitizedLine = sanitizeLineNodes(line)
            sanitizedLines.append(sanitizedLine)
        }

        return sanitizedLines.joined(separator: ProcessorConstants.Whitespace.newline)
    }

    private static let nestedRegex = try? NSRegularExpression(pattern: ProcessorConstants.RegexPattern.mermaidNodeNested)
    private static let standardRegex = try? NSRegularExpression(pattern: ProcessorConstants.RegexPattern.mermaidNodeStandard)

    /// 行级节点文本引用与符号转义
    private static func sanitizeLineNodes(_ line: String) -> String {
        // 无成对方括号的行不可能命中 NodeID[Label]，直接快路径返回避免无效正则扫描
        guard line.contains(SystemConstants.Character.openBracket),
              line.contains(SystemConstants.Character.closeBracket) else {
            return line
        }

        // 缺陷 #11 修复：正则 [^"\]]+ 不允许 ] 字符，导致含嵌套方括号的标签无法匹配
        // 采用两步策略：
        // 1. 先匹配含嵌套 ] 的 NodeID[Label[...]]（更具体模式优先）
        // 2. 再匹配不含 ] 的标准 NodeID[Label]（兼容原有行为）
        var result = line

        applyNodeReplacements(in: &result, regex: nestedRegex)
        applyNodeReplacements(in: &result, regex: standardRegex)
        return result
    }

    private static func applyNodeReplacements(in text: inout String, regex: NSRegularExpression?) {
        guard let regex else { return }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let idRange = Range(match.range(at: Constants.nodeIDCaptureGroup), in: text),
                  let labelRange = Range(match.range(at: Constants.labelCaptureGroup), in: text),
                  let fullRange = Range(match.range(at: Constants.fullMatchGroup), in: text) else { continue }

            let nodeID = String(text[idRange])
            let labelText = String(text[labelRange]).trimmingCharacters(in: .whitespaces)

            // 已被首尾双引号包裹的节点不重复转义
            let isAlreadyQuoted = labelText.hasPrefix(SystemConstants.Character.doubleQuote)
                && labelText.hasSuffix(SystemConstants.Character.doubleQuote)
            guard !isAlreadyQuoted else { continue }

            let containsQuote = labelText.contains(SystemConstants.Character.doubleQuote)
            if containsQuote || labelText.contains(where: { ProcessorConstants.Synthesis.mermaidSpecialChars.contains($0) }) {
                let safeLabel = labelText.replacingOccurrences(
                    of: SystemConstants.Character.doubleQuote,
                    with: SystemConstants.Character.singleQuote
                )
                let replacement = "\(nodeID)\(ProcessorConstants.Synthesis.mermaidQuotedNodeOpen)\(safeLabel)\(ProcessorConstants.Synthesis.mermaidQuotedNodeClose)"
                text.replaceSubrange(fullRange, with: replacement)
            }
        }
    }
}

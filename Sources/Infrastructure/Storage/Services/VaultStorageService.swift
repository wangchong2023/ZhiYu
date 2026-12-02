//
//  VaultStorageService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：实现 VaultStorage 模块的核心业务逻辑服务。
//
import Foundation
import UFPStorage
import UFPCore

@MainActor
struct ExternalPage {
    let url: URL
    let title: String
    let content: String
    let lastModified: Date
}

final class VaultStorageService {

    private enum ScanConstants {
        static let codeFencePrefix: String = "```"
    }

    /// 扫描指定文件夹下的所有常规 Markdown 文件（过滤同名 `.md` 目录并按路径确定性排序）
    func scan(directory: URL) -> [ExternalPage] {
        var results: [ExternalPage] = []
        let fileManager = FileManager.default

        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return []
        }

        for case let fileURL as URL in enumerator where fileURL.pathExtension.lowercased() == StorageConstants.SourceType.md {
            let isRegularFile = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isRegularFile else { continue }
            if let page = processFile(at: fileURL) {
                results.append(page)
            }
        }
        return results.sorted { $0.url.path < $1.url.path }
    }

    private func processFile(at url: URL) -> ExternalPage? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let modificationDate = attributes[.modificationDate] as? Date ?? Date()
            let content = try String(contentsOf: url, encoding: .utf8)

            // 提取标题（优先找正文 H1，否则用文件名）
            let title = extractTitle(from: content) ?? url.deletingPathExtension().lastPathComponent

            return ExternalPage(
                url: url,
                title: title,
                content: content,
                lastModified: modificationDate
            )
        } catch {
            Logger.shared.addLog(action: .error, target: StorageConstants.LogTarget.vaultStorageService, details: StorageConstants.LogDetails.vaultFailed1)
            return nil
        }
    }

    /// 提取首个非空 H1 标题：跳过围栏代码块内注释，仅剥离行首 `# ` 前缀以保留标题中的 `C# ` 等字符
    internal func extractTitle(from content: String) -> String? {
        let lines = content.components(separatedBy: .newlines)
        var inCodeBlock = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(ScanConstants.codeFencePrefix) {
                inCodeBlock.toggle()
                continue
            }
            guard !inCodeBlock else { continue }
            if trimmed.hasPrefix(StorageConstants.MarkdownSyntax.hashSpace) {
                let candidate = String(trimmed.dropFirst(StorageConstants.MarkdownSyntax.hashSpace.count))
                    .trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return nil
    }
}

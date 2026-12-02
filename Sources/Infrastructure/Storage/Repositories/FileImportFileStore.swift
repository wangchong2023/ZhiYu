//
//  FileImportFileStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/11.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：导入原始文件持久化实现

import Foundation
import UFPCore
import Dependencies

struct FileImportFileStore: ImportFileStore, Sendable {

    init() {
        // 无需预先创建 recordsDir，全部采用动态延迟计算
    }

    /// Factory 风格：属性类型标注为可选（T?），@Dependency 自动使用 resolveOptional
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    private func getRecordsDir(for category: ImportCategory) -> URL {
        let fm = FileManager.default
        let categoryDirName = category.directoryName
        
        let appSupport = ApplicationStorageLocation.applicationSupport
        
        // KeyStore reads require @MainActor due to KeyStoreProtocol isolation;
        // use assumeIsolated in @unchecked Sendable class where runtime context is known-safe
        let vaultIDString = runOnMainSync({ keyStore?.string(forKey: AppConstants.Keys.Storage.vaultsSelectedID) })
        let englishName = runOnMainSync({ keyStore?.string(forKey: AppConstants.Keys.Storage.vaultSelectedEnglishName) })
        
        if let vaultIDString, let englishName, !vaultIDString.isEmpty, !englishName.isEmpty {
            let safeVaultID = Self.sanitizeComponent(vaultIDString)
            let safeEnglishName = Self.sanitizeComponent(englishName)
            // 物理落盘到 Vaults/{Vault_UUID}/raw/{笔记本英文名}/{Category}/
            let vaultsDir = appSupport
                .appendingPathComponent(AppConstants.Storage.vaultsDirectoryName)
                .appendingPathComponent(safeVaultID)
                .appendingPathComponent("raw")
                .appendingPathComponent(safeEnglishName)
                .appendingPathComponent(categoryDirName)
            
            try? fm.createDirectory(at: vaultsDir, withIntermediateDirectories: true)
            return vaultsDir
        } else {
            // fallback 兜底路径: Application Support/import_records/
            return ApplicationStorageLocation.dataDirectory(
                named: StorageConstants.Subdirectory.importRecords,
                fileManager: fm
            )
        }
    }

    func saveContent(_ content: String, category: ImportCategory, ext: String = "md") -> String? {
        guard let data = content.data(using: .utf8) else { return nil }
        return saveData(data, category: category, ext: ext)
    }

    func saveData(_ data: Data, category: ImportCategory, ext: String) -> String? {
        let ts = DateFormatterFactory.shared.string(from: Date(), format: CopyFileConstants.timestampFormat)
        let uniqueSuffix = String(UUID().uuidString.prefix(CopyFileConstants.uniqueSuffixLength))
        let safeExt = Self.sanitizeComponent(ext)
        let baseName = [category.rawValue, ts, uniqueSuffix].joined(separator: CopyFileConstants.replacementToken)
        let fileName = safeExt.isEmpty
            ? baseName
            : baseName + CopyFileConstants.dotSeparator + safeExt
        let recordsDir = getRecordsDir(for: category)
        let fileURL = recordsDir.appendingPathComponent(fileName)
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            Logger.shared.error("[ImportFileStore] 保存文件失败: \(error)", error: error)
            return nil
        }
    }

    private enum CopyFileConstants {
        static let unsafeTokens: [String] = ["..", "/", "\\", ":"]
        static let replacementToken: String = SystemConstants.Character.underscore
        static let dotSeparator: String = SystemConstants.Character.dot
        static let timestampFormat: String = "yyyyMMdd_HHmmss"
        static let uniqueSuffixLength: Int = 8
    }

    /// 清洗文件名片段中的路径穿越、控制字符/换行与前导/尾随点号（防隐藏文件与双点后缀）
    internal static func sanitizeComponent(_ raw: String) -> String {
        let disallowed = CharacterSet.controlCharacters.union(.newlines)
        let withoutControl = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !disallowed.contains($0) }))
        let dotSet = CharacterSet(charactersIn: CopyFileConstants.dotSeparator)
        let trimmed = withoutControl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: dotSet)
        let replaced = CopyFileConstants.unsafeTokens.reduce(trimmed) { partial, token in
            partial.replacingOccurrences(of: token, with: CopyFileConstants.replacementToken)
        }
        return replaced.trimmingCharacters(in: dotSet)
    }

    /// 将指定路径的外部物理文件复制到沙盒内部
    /// - Parameters:
    ///   - url: 外部文件 URL
    ///   - category: 导入资源类别
    /// - Returns: 拷贝后的沙盒内绝对路径，失败时返回 nil
    func copyFile(at url: URL, category: ImportCategory) -> String? {
        let fileManager = FileManager.default
        
        // 针对可能需要安全访问权限的外部 URL 获取权限
        let isSecurityScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isSecurityScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        // 仅允许复制常规物理文件，拒绝目录或不存在路径
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return nil
        }

        let ext = Self.sanitizeComponent(url.pathExtension)
        let cleanedStem = Self.sanitizeComponent(url.deletingPathExtension().lastPathComponent)
        let nameWithoutExt = cleanedStem.isEmpty ? category.rawValue : cleanedStem
        
        let ts = DateFormatterFactory.shared.string(from: Date(), format: CopyFileConstants.timestampFormat)
        let uniqueSuffix = String(UUID().uuidString.prefix(CopyFileConstants.uniqueSuffixLength))
        
        // 构造带时间戳与短随机后缀的新物理文件名，杜绝同秒重名覆盖（无扩展名时不拼尾随点）
        let baseName = [nameWithoutExt, ts, uniqueSuffix].joined(separator: CopyFileConstants.replacementToken)
        let newFileName = ext.isEmpty
            ? baseName
            : baseName + CopyFileConstants.dotSeparator + ext
        let recordsDir = getRecordsDir(for: category)
        let destinationURL = recordsDir.appendingPathComponent(newFileName)
        
        // 同路径原地文件直接返回，防止先删后拷自毁源文件
        if url.standardizedFileURL == destinationURL.standardizedFileURL {
            return destinationURL.path
        }

        do {
            // 如若目标物理文件此前已存在，先执行删除
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            
            // 执行物理拷贝
            try fileManager.copyItem(at: url, to: destinationURL)
            return destinationURL.path
        } catch {
            Logger.shared.error("[ImportFileStore] 拷贝外部文件失败: \(error)", error: error)
            return nil
        }
    }
}

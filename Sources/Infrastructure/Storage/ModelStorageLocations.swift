//
//  ModelStorageLocations.swift
//  ZhiYu
//
//  系统层级：[L1] 服务层
//  核心职责：统一解析本地大模型权重的持久化目录（Application Support/Models），
//           并负责把旧版散落在用户文档目录根部的模型文件一次性迁移归档。
//
import Foundation

// MARK: - 本地模型存储位置

enum ModelStorageLocations {

    /// 旧版直接落在 Documents 根目录的模型文件扩展名（小写，不含点号）。
    private static let legacyModelExtensions: Set<String> = [
        "bin",
        "gguf",
        "litertlm",
        "task",
        "mlmodelc"
    ]

    /// 本地模型权重根目录，自动创建并把旧 Documents 根部模型文件迁移进来。
    static func directory(root: URL? = nil, fileManager: FileManager = .default) -> URL {
        let directory = ApplicationStorageLocation.dataDirectory(
            named: StorageConstants.Subdirectory.models,
            root: root,
            fileManager: fileManager
        )
        guard root == nil else { return directory }
        migrateLegacyModelFiles(into: directory, fileManager: fileManager)
        return directory
    }

    /// 扫描旧 Documents 根部并移动受支持的模型文件/目录到新存储目录。
    private static func migrateLegacyModelFiles(into directory: URL, fileManager: FileManager) {
        let legacyRoot = ApplicationStorageLocation.legacyDocumentsRoot
        guard legacyRoot.standardizedFileURL != directory.standardizedFileURL,
              let entries = try? fileManager.contentsOfDirectory(
                  at: legacyRoot,
                  includingPropertiesForKeys: nil,
                  options: [.skipsHiddenFiles]
              ) else {
            return
        }
        for entry in entries {
            let fileExtension = entry.pathExtension.lowercased()
            guard legacyModelExtensions.contains(fileExtension) else { continue }
            ApplicationStorageLocation.migrateLegacyItem(
                named: entry.lastPathComponent,
                from: legacyRoot,
                to: directory.appendingPathComponent(entry.lastPathComponent),
                fileManager: fileManager
            )
        }
    }
}

//
//  ApplicationStorageLocation+Data.swift
//  ZhiYu
//
//  系统层级：[L0] 基础设施层
//  核心职责：统一解析业务持久数据（Application Support）、可重建缓存（Caches）
//           与临时文件（Temporary）目录，并负责旧版 Documents 数据的
//           一次性迁移，避免用户可见文档目录被应用内部数据污染。
//
import Foundation
import UFPCore

// MARK: - 目录解析与旧数据迁移

extension ApplicationStorageLocation {

    /// 旧版用户可见 Documents 根目录。
    /// 仅用于迁移历史数据，新代码禁止再向该目录写入业务数据。
    /// 当上层注入隔离存储根（单元测试 / UI 测试）时收敛到注入根，避免触碰真实用户文档。
    static var legacyDocumentsRoot: URL {
        // inject_exempt: 可选应用级存储位置，未配置时回退到系统文档目录供一次性迁移
        if let injected = ServiceContainer.shared.resolveOptional(ApplicationStorageLocation.self) {
            return injected.root
        }
        // 唯一允许读取 .documentDirectory 的入口，新代码禁止再向该目录写入业务数据
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    /// 可重建缓存根目录。
    static var cachesRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    /// 解析并确保存在 Application Support 下的持久数据子目录，同时迁移旧 Documents 同名单级目录。
    static func dataDirectory(
        named name: String,
        root: URL? = nil,
        legacyDocuments: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let target = (root ?? applicationSupport).appendingPathComponent(name, isDirectory: true)
        migrateLegacyItemIfNeeded(
            named: name,
            root: root,
            legacyDocuments: legacyDocuments,
            to: target,
            fileManager: fileManager
        )
        try? fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    /// 解析 Application Support 下的单文件持久数据路径，同时迁移旧 Documents 同名文件。
    static func dataFile(
        named name: String,
        root: URL? = nil,
        legacyDocuments: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let base = root ?? applicationSupport
        let target = base.appendingPathComponent(name)
        migrateLegacyItemIfNeeded(
            named: name,
            root: root,
            legacyDocuments: legacyDocuments,
            to: target,
            fileManager: fileManager
        )
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        return target
    }

    /// 解析并确保存在 Caches 下的可重建缓存子目录。
    static func cacheDirectory(
        named name: String,
        root: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let target = (root ?? cachesRoot).appendingPathComponent(name, isDirectory: true)
        try? fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    /// 解析并确保存在临时目录下的子目录（系统可随时清理）。
    static func temporaryDirectory(
        named name: String,
        root: URL? = nil,
        fileManager: FileManager = .default
    ) -> URL {
        let target = (root ?? fileManager.temporaryDirectory).appendingPathComponent(name, isDirectory: true)
        try? fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    /// 仅在未注入隔离根目录（生产环境）或显式指定旧目录时执行迁移，
    /// 避免单元测试注入临时根目录时误移动开发者本机真实数据。
    private static func migrateLegacyItemIfNeeded(
        named name: String,
        root: URL?,
        legacyDocuments: URL?,
        to target: URL,
        fileManager: FileManager
    ) {
        guard root == nil || legacyDocuments != nil else { return }
        migrateLegacyItem(
            named: name,
            from: legacyDocuments ?? legacyDocumentsRoot,
            to: target,
            fileManager: fileManager
        )
    }

    /// 将旧 Documents 下的同名文件或目录迁移到目标路径。
    /// - 目标已存在时保持现状，避免覆盖新数据；
    /// - 跨卷移动失败时退化为复制后删除源。
    /// - Returns: 实际完成迁移返回 true。
    @discardableResult
    static func migrateLegacyItem(
        named name: String,
        from legacyDocuments: URL,
        to target: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        let source = legacyDocuments.appendingPathComponent(name)
        guard fileManager.fileExists(atPath: source.path),
              !fileManager.fileExists(atPath: target.path) else {
            return false
        }
        do {
            try fileManager.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try fileManager.moveItem(at: source, to: target)
            return true
        } catch {
            guard (try? fileManager.copyItem(at: source, to: target)) != nil else { return false }
            try? fileManager.removeItem(at: source)
            return true
        }
    }
}

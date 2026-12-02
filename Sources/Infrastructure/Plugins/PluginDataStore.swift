//
//  PluginDataStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/07.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：插件私有数据持久化——JSON 加密存储与读取。
//           从 PluginRegistry 独立提取，遵循单一职责原则 (SRP)。
//
import Foundation
import os
import UFPCore

/// 插件数据持久化管理器
/// 负责插件私有 key-value 数据的线程安全加密存储与读取。
final class PluginDataStore: Sendable {

    private enum DataStoreConstants {
        static let directoryName = "PluginsData"
        static let fileExtension = SystemConstants.FileExtension.json
    }

    /// 串行化插件私有存储的读-改-写临界区，防止并发写入不同 key 时发生覆盖丢失
    private let ioLock = OSAllocatedUnfairLock()

    /// 获取插件专用存储路径（强制校验 pluginID 安全并限制落盘在 PluginsData 目录内，防御沙盒穿越）
    internal func dataURL(for pluginID: String) -> URL? {
        guard PluginMarketService.isSafePluginID(pluginID) else { return nil }
        let fileManager = FileManager.default
        let directoryURL = ApplicationStorageLocation
            .dataDirectory(named: DataStoreConstants.directoryName, fileManager: fileManager)
            .standardizedFileURL

        let candidate = directoryURL.appendingPathComponent("\(pluginID)\(SystemConstants.Character.dot)\(DataStoreConstants.fileExtension)").standardizedFileURL
        guard candidate.deletingLastPathComponent().path == directoryURL.path else {
            return nil
        }
        return candidate
    }

    /// 保存插件私有数据（AES-GCM 加密，受锁保护防止并发读-改-写丢失更新）
    /// - Parameters:
    ///   - pluginID: 插件唯一标识
    ///   - key: 数据键（拒绝纯空白键）
    ///   - value: 数据值
    func savePluginData(pluginID: String, key: String, value: String) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, let url = dataURL(for: pluginID) else { return }

        ioLock.withLock {
            var dict = loadAllPluginDataUnlocked(at: url)
            dict[trimmedKey] = value

            if let encodedData = try? JSONEncoder().encode(dict),
               let jsonString = String(data: encodedData, encoding: .utf8),
               let encrypted = try? SecurityManager.shared.encrypt(jsonString) {
                try? encrypted.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    /// 读取插件私有数据
    /// - Parameters:
    ///   - pluginID: 插件唯一标识
    ///   - key: 数据键
    /// - Returns: 对应的值，若不存在则返回 nil
    func loadPluginData(pluginID: String, key: String) -> String? {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return nil }
        return loadAllPluginData(pluginID: pluginID)[trimmedKey]
    }

    /// 获取插件的所有持久化数据（解密后）
    /// - Parameter pluginID: 插件唯一标识
    /// - Returns: 键值对字典
    func loadAllPluginData(pluginID: String) -> [String: String] {
        guard let url = dataURL(for: pluginID) else { return [:] }
        return ioLock.withLock {
            loadAllPluginDataUnlocked(at: url)
        }
    }

    /// 删除指定插件的持久化加密数据文件，防止卸载后孤儿数据残留磁盘
    /// - Parameter pluginID: 插件唯一标识
    func removeAllPluginData(pluginID: String) {
        guard let url = dataURL(for: pluginID) else { return }
        ioLock.withLock {
            let fileManager = FileManager.default
            if fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private func loadAllPluginDataUnlocked(at url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url) else {
            return [:]
        }

        if let contentString = String(data: data, encoding: .utf8),
           let decrypted = try? SecurityManager.shared.decrypt(contentString),
           let decryptedData = decrypted.data(using: .utf8),
           let dict = try? JSONDecoder().decode([String: String].self, from: decryptedData) {
            return dict
        } else if let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            return dict
        }

        return [:]
    }
}

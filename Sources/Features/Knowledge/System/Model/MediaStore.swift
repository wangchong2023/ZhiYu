//
//  MediaStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：数据模型与状态管理，定义数据结构与 @Observable 状态。
//
import Foundation
import CryptoKit

/// 媒体存储器
/// 专门物理托管特定笔记本（Vault）沙盒目录下的非文本型多媒体二进制资产。
public final class MediaStore: Sendable {
    /// 媒体存储配置常量
    private enum MediaConfig {
        /// 附件存储相对子目录名
        static let attachmentsDirectoryName = "Attachments"
        /// MD5 哈希十六进制格式字符串
        static let md5HexFormat = "%02hhx"
        /// 当前目录路径片段
        static let currentDir = "."
        /// 父目录路径穿越片段
        static let parentDir = ".."
        /// 正斜杠路径分隔符
        static let forwardSlash = "/"
        /// 反斜杠路径分隔符
        static let backslash = "\\"
        /// 扩展名分隔点
        static let extensionDot = "."
    }

    /// 目标笔记本的根路径
    public let vaultURL: URL

    /// 附件存储相对子路径
    private let attachmentsDirectoryName = MediaConfig.attachmentsDirectoryName
    
    /// 获取物理存储目录的绝对路径 URL
    public var attachmentsDirectoryURL: URL {
        vaultURL.appendingPathComponent(attachmentsDirectoryName, isDirectory: true)
    }
    
    /// 初始化媒体存储器
    /// - Parameter vaultURL: 物理笔记本的沙盒根路径
    public init(vaultURL: URL) {
        self.vaultURL = vaultURL
        ensureAttachmentsDirectoryExists()
    }
    
    /// 确保附件物理存储目录已在沙盒中创建
    private func ensureAttachmentsDirectoryExists() {
        let path = attachmentsDirectoryURL
        if !FileManager.default.fileExists(atPath: path.path) {
            do {
                try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true, attributes: nil)
            } catch {
                // 1. 静默创建失败时打印日志，不抛出异常以维持基础组件的高可用
                Logger.shared.error("[MediaStore] Failed to create media directory", error: error)
            }
        }
    }
    
    /// 校验附件文件名严格落在 `attachmentsDirectoryURL` 内，阻断 `../`、前导点隐藏文件与控制字符
    private func safeAttachmentURL(for fileName: String) throws -> URL {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed == fileName,
              trimmed != MediaConfig.currentDir,
              !trimmed.hasPrefix(MediaConfig.currentDir),
              !trimmed.contains(MediaConfig.parentDir),
              !trimmed.contains(MediaConfig.forwardSlash),
              !trimmed.contains(MediaConfig.backslash),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let baseDir = attachmentsDirectoryURL.standardizedFileURL
        let candidate = baseDir.appendingPathComponent(trimmed).standardizedFileURL
        guard candidate.deletingLastPathComponent().path == baseDir.path else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        return candidate
    }

    /// 清洗扩展名：仅保留 ASCII 字母和数字并转小写，防止构造 `../` 或尾随点非法文件名
    private func sanitizedExtension(from rawExtension: String) -> String {
        let allowed = CharacterSet.alphanumerics
        return String(
            rawExtension.unicodeScalars.filter { allowed.contains($0) }
        ).lowercased()
    }

    /// 将二进制附件物理保存到沙盒，并生成以 MD5 命名的唯一物理路径。
    ///
    /// - Parameters:
    ///   - data: 附件的原始二进制数据
    ///   - fileExtension: 文件扩展名（例如 "png"、"pdf"）
    /// - Returns: 保存成功后的相对路径或唯一文件名，可用于存储在数据库中
    /// - Throws: 物理写入失败时抛出错误
    public func saveMedia(data: Data, fileExtension: String) throws -> String {
        // 1. 计算二进制数据的 MD5 校验和作为唯一文件名
        // 注：MD5 仅用于去重命名，非安全用途，无需迁移至 SHA256
        let hash = Insecure.MD5.hash(data: data)
        let hexString = hash.map { String(format: MediaConfig.md5HexFormat, $0) }.joined()
        let cleanExt = sanitizedExtension(from: fileExtension)
        let fileName = cleanExt.isEmpty ? hexString : "\(hexString)\(MediaConfig.extensionDot)\(cleanExt)"
        
        let destinationURL = try safeAttachmentURL(for: fileName)
        // 写入前确保附件目录仍存在（防御运行期缓存清理或重置后目录缺失导致写入失败）
        try FileManager.default.createDirectory(at: attachmentsDirectoryURL, withIntermediateDirectories: true)
        
        // 2. 物理写入文件系统
        try data.write(to: destinationURL, options: .atomic)
        
        return fileName
    }
    
    /// 根据相对路径或文件名，读取物理附件数据。
    ///
    /// - Parameter fileName: 存储的唯一文件名
    /// - Returns: 物理文件的二进制数据
    /// - Throws: 文件不存在、文件名非法或读取失败时抛出 `CocoaError` 或 `URLError`
    public func loadMedia(fileName: String) throws -> Data {
        let fileURL = try safeAttachmentURL(for: fileName)
        return try Data(contentsOf: fileURL)
    }
    
    /// 从沙盒中物理删除指定的附件。
    ///
    /// - Parameter fileName: 待删除的唯一文件名
    /// - Throws: 文件名非法或物理删除失败时抛出错误
    public func deleteMedia(fileName: String) throws {
        let fileURL = try safeAttachmentURL(for: fileName)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}

//
//  ApplicationStorageLocation.swift
//  ZhiYu
//
//  系统层级：[L0] 基础设施层
//  核心职责：为独立应用环境提供可注入的文件存储根目录。
//
import Foundation
import UFPCore

/// 存储位置由应用组装层选择，业务层不判断运行环境。
struct ApplicationStorageLocation: Sendable {
    let root: URL

    static var applicationSupport: URL {
        // inject_exempt: 可选应用级存储位置，未配置时沿用现有系统目录
        if let location = ServiceContainer.shared.resolveOptional(ApplicationStorageLocation.self) {
            return location.root
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return applicationSupportRoot(
            base: base,
            isSandboxed: isSandboxed,
            bundleIdentifier: Bundle.main.bundleIdentifier
        )
    }

    /// 解析 Application Support 实际根目录。
    ///
    /// 沙盒环境下系统已按 App 隔离，可直接使用沙盒内的 Application Support；
    /// 非沙盒环境（如 ad-hoc 签名的 macOS Debug 构建）会与其它 App 共享
    /// `~/Library/Application Support`，必须按 Bundle ID 再嵌套一层，避免目录污染与冲突。
    static func applicationSupportRoot(
        base: URL,
        isSandboxed: Bool,
        bundleIdentifier: String?
    ) -> URL {
        guard !isSandboxed else { return base }
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return base }
        return base.appendingPathComponent(bundleIdentifier, isDirectory: true)
    }

    private enum SandboxPathConstants {
        static let containerPathSegment = "/Containers/"
    }

    /// 通过主目录是否位于系统容器路径判断当前进程是否运行在 App Sandbox 中。
    private static var isSandboxed: Bool {
        NSHomeDirectory().contains(SandboxPathConstants.containerPathSegment)
    }
}

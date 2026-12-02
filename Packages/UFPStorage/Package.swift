// swift-tools-version: 6.4
//
//  Package.swift
//  UFPStorage
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[UFPStorage]
//  核心职责：通用存储引擎包 (Universal Foundation Platform Storage)。
//           彻底封装底层 GRDB 依赖与物理数据库迁移/算子，上层模块绝对禁止直接 import GRDB。
//

import PackageDescription
import Foundation

// MARK: - 开源库本地路径自动智能推导（环境变量优先 -> 向上解析 Config/.env.local -> 默认降级路径）
let opensrcRoot: String = {
    if let env = ProcessInfo.processInfo.environment["OPENSRC_ROOT"], !env.isEmpty {
        return env
    }
    let envFile = URL(fileURLWithPath: #file)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Config/.env.local")
    if let content = try? String(contentsOf: envFile, encoding: .utf8) {
        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("OPENSRC_ROOT=") {
                let val = trimmed.replacingOccurrences(of: "OPENSRC_ROOT=", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !val.isEmpty { return val }
            }
        }
    }
    // 未配置 OPENSRC_ROOT 时回退到与仓库同级的 opensrc 目录（不再硬编码开发者本机绝对路径）；
    // 路径不存在时由 SwiftPM 给出明确的依赖缺失错误，提示补齐 Config/.env.local。
    let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    return repositoryRoot
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("opensrc/swift")
        .path
}()

let package = Package(
    name: "UFPStorage",
    platforms: [
        .iOS(.v27),
        .macOS(.v27),
        .watchOS(.v27)
    ],
    products: [
        .library(
            name: "UFPStorage",
            type: .static,
            targets: ["UFPStorage"]
        ),
        .library(
            name: "UFPStorageTestMocks",
            type: .static,
            targets: ["UFPStorageTestMocks"]
        )
    ],
    dependencies: [
        .package(path: "../UFPCore"),
        .package(path: "\(opensrcRoot)/GRDB.swift")
    ],
    targets: [
        .target(
            name: "UFPStorage",
            dependencies: [
                .product(name: "UFPCore", package: "UFPCore"),
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "UFPStorageTestMocks",
            dependencies: [
                "UFPStorage",
                .product(name: "UFPCoreTestMocks", package: "UFPCore")
            ]
        ),
        .testTarget(
            name: "UFPStorageTests",
            dependencies: [
                "UFPStorage",
                "UFPStorageTestMocks"
            ]
        )
    ]
)

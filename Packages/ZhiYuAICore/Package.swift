// swift-tools-version: 6.4
//
//  Package.swift
//  ZhiYuAICore
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[ZhiYuAICore]
//  核心职责：智宇 AI 中台包 (ZhiYu AI Core Package)。
//           提供 PromptSecuritySanitizer 提示词沙箱、ContextReranker 二阶段降噪重排与 Native/Swarm 记忆引擎适配器。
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
    name: "ZhiYuAICore",
    platforms: [
        .iOS(.v27),
        .macOS(.v27),
        .watchOS(.v27)
    ],
    products: [
        .library(
            name: "ZhiYuAICore",
            type: .static,
            targets: ["ZhiYuAICore"]
        ),
        .library(
            name: "ZhiYuAICoreTestMocks",
            type: .static,
            targets: ["ZhiYuAICoreTestMocks"]
        )
    ],
    dependencies: [
        .package(path: "../UFPCore"),
        .package(path: "../UFPStorage"),
        .package(path: "../ZhiYuDomain"),
        .package(path: "\(opensrcRoot)/SwiftJSONSanitizer"),
        .package(path: "\(opensrcRoot)/PartialJSON"),
        .package(path: "\(opensrcRoot)/LiteRT-LM")
    ],
    targets: [
        .target(
            name: "ZhiYuAICore",
            dependencies: [
                .product(name: "UFPCore", package: "UFPCore"),
                .product(name: "UFPStorage", package: "UFPStorage"),
                .product(name: "ZhiYuDomain", package: "ZhiYuDomain"),
                .product(name: "SwiftJSONSanitizer", package: "SwiftJSONSanitizer"),
                .product(name: "PartialJSON", package: "PartialJSON"),
                .product(name: "LiteRTLM", package: "LiteRT-LM", condition: .when(platforms: [.iOS, .macOS]))
            ]
        ),
        .target(
            name: "ZhiYuAICoreTestMocks",
            dependencies: [
                "ZhiYuAICore",
                .product(name: "ZhiYuDomainTestMocks", package: "ZhiYuDomain")
            ]
        ),
        .testTarget(
            name: "ZhiYuAICoreTests",
            dependencies: [
                "ZhiYuAICore",
                "ZhiYuAICoreTestMocks"
            ]
        )
    ]
)

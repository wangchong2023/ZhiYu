//
//  AppConfig.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L0] 底层基座层
//  核心职责：应用级编译时常量定义（存储 key、超时、默认值等）。
//
import Foundation
import UFPCore

/// 智宇 (ZhiYu) 全局配置中心
/// 采用“动态读取 + 静态分区”模式，确保系统的高可配置性与类型安全。
enum AppConfig {
    
    // MARK: - 强类型 Sendable 配置数据模型
    private struct ConfigData: Sendable {
        let network: [String: String]
        let security: [String: Bool]
        /// security 段中的字符串值通道（如合规 Patch RSA 公钥 PEM，审计 P2-3）
        let securityStrings: [String: String]
        let llmProviders: [String: String]
        let cdn: [String: String]
        let performanceNumbers: [String: Double]
        let performanceStrings: [String: String]
        let storage: [String: String]

        static let empty = ConfigData(
            network: [:],
            security: [:],
            securityStrings: [:],
            llmProviders: [:],
            cdn: [:],
            performanceNumbers: [:],
            performanceStrings: [:],
            storage: [:]
        )
    }

    // MARK: - 动态配置加载器（不可变只读 Sendable 模型，完全并发安全）
    private static let config: ConfigData = {
        guard let url = Bundle.main.url(forResource: CoreConstants.BundleResource.appConfig, withExtension: SystemConstants.FileExtension.json),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .empty
        }
        
        let network = json["network"] as? [String: String] ?? [:]
        
        var securityMap: [String: Bool] = [:]
        var securityStringMap: [String: String] = [:]
        if let secDict = json["security"] as? [String: Any] {
            for (k, v) in secDict {
                if let b = v as? Bool {
                    securityMap[k] = b
                } else if let s = v as? String {
                    // 字符串值保留原文（供合规公钥 PEM 等长文本使用），
                    // 仅 "true"/"false" 语义值归一化为 Bool
                    securityStringMap[k] = s
                    securityMap[k] = (s == SystemConstants.BooleanString.trueValue)
                }
            }
        }

        let llmProviders = json["llm_providers"] as? [String: String] ?? [:]
        let cdn = json["cdn"] as? [String: String] ?? [:]
        let storage = json["storage"] as? [String: String] ?? [:]

        var perfNumbers: [String: Double] = [:]
        var perfStrings: [String: String] = [:]
        if let perfDict = json["performance"] as? [String: Any] {
            for (k, v) in perfDict {
                if let num = v as? NSNumber {
                    perfNumbers[k] = num.doubleValue
                } else if let s = v as? String {
                    perfStrings[k] = s
                }
            }
        }

        return ConfigData(
            network: network,
            security: securityMap,
            securityStrings: securityStringMap,
            llmProviders: llmProviders,
            cdn: cdn,
            performanceNumbers: perfNumbers,
            performanceStrings: perfStrings,
            storage: storage
        )
    }()
    
    // MARK: - 内部键名定义
    private enum ConfigKey {
        enum Network: String {
            /// 插件市场生产环境 URL
            case pluginMarketProduction = "plugin_market_production"
            case jinaReaderBase = "jina_reader_base"
            case backendBaseURL = "backend_base_url"
            /// GitHub OAuth Client ID
            case gitHubOAuthClientId = "github_oauth_client_id"
        }

        enum Security: String {
            /// 是否信任自签名证书（仅本地开发/联调开启，生产必须关闭）
            case allowSelfSignedCert = "allow_self_signed_cert"
            /// 云端合规策略 Patch RSA 验签公钥（PEM，审计 P2-3：缺失时验签链路 fail-closed）
            case compliancePublicKeyPEM = "compliance_public_key_pem"
        }
        
        enum Performance: String {
            case searchDebounce = "search_debounce_ms"
            case rerankTopLimit = "rerank_top_limit"
            case maxLogEntries = "max_log_entries"
            case aiTemperature = "ai_temperature"
            case similarityThreshold = "similarity_threshold"
            case topKResults = "top_k_results"
            case rerankThreshold = "rerank_threshold"
            case maxContextLength = "max_context_length"
            case previewTextLength = "preview_text_length"
            case evaluatorModel = "evaluator_model"
            case defaultModel = "default_model"
        }
        
        enum Storage: String {
            case logsFilename = "logs_filename"
            case pagesFilename = "pages_filename"
            case sqliteFilename = "sqlite_filename"
        }
    }

    /// 获取Network
    /// - Parameter key: key
    /// - Returns: 字符串
    private static func getNetwork(_ key: ConfigKey.Network) -> String {
        config.network[key.rawValue] ?? ""
    }
    
    /// 获取Performance
    /// - Parameter key: key
    /// - Parameter default: default
    /// - Returns: 返回值
    private static func getPerformance<T>(_ key: ConfigKey.Performance, default: T) -> T {
        if let val = config.performanceNumbers[key.rawValue] {
            if let intVal = Int(exactly: val) as? T {
                return intVal
            }
            if let dblVal = val as? T {
                return dblVal
            }
            if let fltVal = Float(val) as? T {
                return fltVal
            }
            if let intCast = Int(val) as? T {
                return intCast
            }
        }
        if let str = config.performanceStrings[key.rawValue], let strVal = str as? T {
            return strVal
        }
        return `default`
    }

    /// 获取 Network 段布尔值（JSON 值可能为 Bool，兼容字符串）
    /// - Parameter key: key
    /// - Parameter default: default
    /// - Returns: 布尔值
    private static func getSecurityBool(_ key: ConfigKey.Security, default: Bool) -> Bool {
        config.security[key.rawValue] ?? `default`
    }

    /// 获取Storage
    /// - Parameter key: key
    /// - Returns: 字符串
    private static func getStorage(_ key: ConfigKey.Storage) -> String {
        config.storage[key.rawValue] ?? ""
    }

    /// 获取 LLM 提供商 URL
    /// - Parameter provider: 提供商 ID
    /// - Returns: Base URL
    static func llmProviderURL(for provider: String) -> String {
        config.llmProviders[provider] ?? ""
    }

    /// 获取 CDN 资源配置
    /// - Parameter resource: 资源名称
    /// - Returns: CDN URL 或 "local"
    static func cdnResource(_ resource: String) -> String {
        config.cdn[resource] ?? ""
    }

    // MARK: - 网络与服务器
    /// 插件市场生产环境物理分发 URL
    static var productionURL: String { getNetwork(.pluginMarketProduction) }

    static var jinaReaderURL: String { getNetwork(.jinaReaderBase) }
    
    /// Ollama 本地默认的大模型推理 API Base URL
    static var ollamaDefaultURL: String { llmProviderURL(for: CoreConstants.LLMProvider.ollama) }
    
    /// DeepSeek 官方默认的大模型 API Base URL
    static var deepseekDefaultURL: String { llmProviderURL(for: CoreConstants.LLMProvider.deepseek) }
    
    static var backendBaseURL: String {
        let value = getNetwork(.backendBaseURL)
#if DEBUG // debug_exempt: 本地调试构建才允许读取开发后端地址
        return value
#else
        // 生产构建拒绝私网/环回/本地开发地址，避免误连开发机（fail-closed）
        return isProductionBackend(value) ? value : ""
#endif
    }
    
    /// 是否信任自签名证书（本地开发/联调用，生产构建强制关闭）
    static var allowSelfSignedCert: Bool {
#if DEBUG // debug_exempt: 自签名证书信任仅限本地调试构建
        return getSecurityBool(.allowSelfSignedCert, default: false)
#else
        return false
#endif
    }

    /// 云端合规策略 Patch RSA 验签公钥（PEM 文本；空串表示未配置，验签链路 fail-closed）
    static var compliancePublicKeyPEM: String {
        config.securityStrings[ConfigKey.Security.compliancePublicKeyPEM.rawValue] ?? ""
    }

    /// 生产后端地址校验：必须为 HTTPS 且主机非私网/环回/本地域名
    private static func isProductionBackend(_ value: String) -> Bool {
        guard let components = URLComponents(string: value),
              components.scheme == PrivateHost.secureScheme,
              let host = components.host else {
            return false
        }
        return !isPrivateHost(host)
    }

    /// 判断主机是否属于私网/环回/本地域名段
    private static func isPrivateHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == PrivateHost.localhost || lower.hasSuffix(PrivateHost.mDNS) {
            return true
        }
        if lower.hasPrefix(PrivateHost.loopbackPrefix)
            || lower.hasPrefix(PrivateHost.classA10)
            || lower.hasPrefix(PrivateHost.classC192) {
            return true
        }
        let parts = lower.split(separator: ".").compactMap { Int($0) }
        if parts.count >= PrivateHost.minIPv4Octets,
           parts[PrivateHost.classBFirstOctetIndex] == PrivateHost.classBFirstOctet {
            return (PrivateHost.classBStartSecondOctet...PrivateHost.classBEndSecondOctet)
                .contains(parts[PrivateHost.classBSecondOctetIndex])
        }
        return false
    }

    private enum PrivateHost {
        static let secureScheme = "https"
        static let localhost = "localhost"
        static let mDNS = ".local"
        static let loopbackPrefix = "127."
        static let classA10 = "10."
        static let classC192 = "192.168."
        static let classBFirstOctet = 172
        static let classBFirstOctetIndex = 0
        static let classBSecondOctetIndex = 1
        static let classBStartSecondOctet = 16
        static let classBEndSecondOctet = 31
        static let minIPv4Octets = 2
    }
    
    /// GitHub OAuth Client ID（从 AppConfig.json 读取，为空时 GitHub 登录不可用）
    static var gitHubOAuthClientId: String { getNetwork(.gitHubOAuthClientId) }
    
    // MARK: - 性能参数
    static var searchDebounceMS: Int { getPerformance(.searchDebounce, default: 300) }
    static var rerankTopLimit: Int { getPerformance(.rerankTopLimit, default: 10) }
    static var maxLogEntries: Int { getPerformance(.maxLogEntries, default: 500) }
    
    // MARK: - 存储
    static var logsFileName: String { getStorage(.logsFilename) }
    static var pagesFileName: String { getStorage(.pagesFilename) }
    static var sqliteFileName: String { getStorage(.sqliteFilename) }

    // MARK: - AI 检索相关阈值 (业务调优参数)
    struct AI {
        /// 默认模型 Temperature
        static var defaultTemperature: Double { getPerformance(.aiTemperature, default: 0.3) }
        /// 向量相似度初始召回阈值
        static var similarityThreshold: Float { getPerformance(.similarityThreshold, default: 0.35) }
        /// 多路召回结果数 (Top K)
        static var topKResults: Int { getPerformance(.topKResults, default: 20) }
        /// Rerank 之后的接受阈值
        static var rerankScoreThreshold: Double { getPerformance(.rerankThreshold, default: 0.7) }
        /// 最大上下文 Token 长度 (估算)
        static var maxContextLength: Int { getPerformance(.maxContextLength, default: 3000) }
        /// 页面内容预览截断长度
        static var previewTextLength: Int { getPerformance(.previewTextLength, default: 1000) }
        
        /// 评估模型 (用于 LLM-as-a-Judge)
        static var evaluatorModel: String { getPerformance(.evaluatorModel, default: AppModel.gpt4o.rawValue) }
        
        /// 默认大模型名称
        static var defaultModel: String { getPerformance(.defaultModel, default: CoreConstants.DefaultModel.deepseekV4Pro) }

        // MARK: - RAG 评估参数
        /// Hit Rate 评估的 Top-K 值
        static let evaluationHitK: Int = 5
        /// NDCG 评估的 Top-K 值
        static let evaluationNDCGK: Int = 10
        /// Recall / F1 / MAP 评估的 Top-K 值
        static let evaluationRecallK: Int = 5

        // MARK: - 成本估算参数（GPT-4o 定价，单位：美元/1M tokens）
        /// Prompt Token 单价（$/1M）
        static let pricingPromptPer1M: Double = 2.50
        /// Completion Token 单价（$/1M）
        static let pricingCompletionPer1M: Double = 10.00
    }
    
    // MARK: - UI 交互与动画
    struct UI {
        static let graphLODZoomThreshold: CGFloat = 0.5
        static let animationDuration: Double = 0.3
        static let glassOpacity: Double = 0.15
    }

    // MARK: - 插件安全
    static let pluginTimeoutLimit: Double = 0.5
}

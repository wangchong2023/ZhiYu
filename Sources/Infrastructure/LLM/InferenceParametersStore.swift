//
//  InferenceParametersStore.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/05.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：推理参数持久化存储管理器，负责保存和加载每个模型的推理参数配置。
//

import Foundation
import Dependencies
import UFPCore

// MARK: - 推理参数配置结构

/// 推理参数配置
/// 存储单个模型的推理参数设置
public struct InferenceParametersConfig: Codable, Equatable {
    /// 模型唯一标识符
    public let modelId: String
    
    /// 预设名称：creative | balanced | precise | custom
    public let presetName: String
    
    /// 温度参数 (0.0 - 2.0)
    public let temperature: Double
    
    /// Top-P 采样参数 (0.0 - 1.0)
    public let topP: Double
    
    /// Top-K 采样参数 (1 - 100)
    public let topK: Int
    
    /// 最大生成令牌数 (128 - 4096)
    public let maxTokens: Int
    
    /// 最后更新时间
    public let updatedAt: Date
    
    public init(
        modelId: String,
        presetName: String,
        temperature: Double,
        topP: Double,
        topK: Int,
        maxTokens: Int,
        updatedAt: Date = Date()
    ) {
        self.modelId = modelId
        self.presetName = presetName
        self.temperature = temperature
        self.topP = topP
        self.topK = topK
        self.maxTokens = maxTokens
        self.updatedAt = updatedAt
    }
}

// MARK: - 推理参数存储管理器

/// 推理参数存储管理器
/// 使用 UserDefaults 持久化每个模型的推理参数配置
@MainActor
public final class InferenceParametersStore {
    
    // MARK: - 单例
    
    /// 全局共享实例
    public static let shared = InferenceParametersStore()
    
    // MARK: - 参数安全范围常量

    private enum ParameterBounds {
        static let minTemperature: Double = 0.0
        static let maxTemperature: Double = 2.0
        static let defaultTemperature: Double = 0.7
        static let minTopP: Double = 0.0
        static let maxTopP: Double = 1.0
        static let defaultTopP: Double = 0.9
        static let minTopK: Int = 1
        static let maxTopK: Int = 100
        static let minMaxTokens: Int = 1
        static let maxMaxTokens: Int = 32_768
        static let defaultPresetName: String = "balanced"
    }

    // MARK: - 私有属性
    
    /// UserDefaults 存储键
    private let userDefaultsKey = "ZhiYu.InferenceParameters"

    /// 键值存储抽象（DI 注入，替代 UserDefaults.standard 直接访问）
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    /// 内存缓存，避免频繁解码 JSON
    private var cache: [String: InferenceParametersConfig] = [:]
    
    // MARK: - 初始化
    
    private init() {
        loadCache()
    }
    
    // MARK: - 公开方法

    /// 清洗并钳位推理超参：拦截空白 modelId、替换 NaN/Infinity 为默认值并钳位合法范围，防止 JSONEncoder 持久化失败毒化全库缓存
    internal static func sanitized(_ config: InferenceParametersConfig) -> InferenceParametersConfig? {
        let trimmedModelId = config.modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModelId.isEmpty else { return nil }

        let trimmedPreset = config.presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        let safePreset = trimmedPreset.isEmpty ? ParameterBounds.defaultPresetName : trimmedPreset
        let safeTemperature = config.temperature.isFinite
            ? min(max(config.temperature, ParameterBounds.minTemperature), ParameterBounds.maxTemperature)
            : ParameterBounds.defaultTemperature
        let safeTopP = config.topP.isFinite
            ? min(max(config.topP, ParameterBounds.minTopP), ParameterBounds.maxTopP)
            : ParameterBounds.defaultTopP
        let safeTopK = min(max(config.topK, ParameterBounds.minTopK), ParameterBounds.maxTopK)
        let safeMaxTokens = min(max(config.maxTokens, ParameterBounds.minMaxTokens), ParameterBounds.maxMaxTokens)

        return InferenceParametersConfig(
            modelId: trimmedModelId,
            presetName: safePreset,
            temperature: safeTemperature,
            topP: safeTopP,
            topK: safeTopK,
            maxTokens: safeMaxTokens,
            updatedAt: config.updatedAt
        )
    }
    
    /// 保存推理参数配置（经安全清洗后写入内存缓存与持久化存储）
    /// - Parameter config: 推理参数配置
    public func saveParameters(_ config: InferenceParametersConfig) {
        guard let safeConfig = Self.sanitized(config) else {
            Logger.shared.warning("[InferenceParametersStore] 拒绝保存空白 modelId 的推理参数配置")
            return
        }
        // 更新内存缓存
        cache[safeConfig.modelId] = safeConfig
        
        // 持久化到 UserDefaults
        persistCache()
    }
    
    /// 加载指定模型的推理参数配置
    /// - Parameter modelId: 模型唯一标识符
    /// - Returns: 推理参数配置，如果不存在则返回 nil
    public func loadParameters(for modelId: String) -> InferenceParametersConfig? {
        return cache[modelId]
    }
    
    /// 删除指定模型的推理参数配置
    /// - Parameter modelId: 模型唯一标识符
    public func deleteParameters(for modelId: String) {
        cache.removeValue(forKey: modelId)
        persistCache()
    }
    
    /// 获取所有已保存的推理参数配置
    /// - Returns: 所有推理参数配置数组
    public func allConfigurations() -> [InferenceParametersConfig] {
        return Array(cache.values).sorted { $0.updatedAt > $1.updatedAt }
    }
    
    /// 清空所有配置（用于测试或重置）
    public func clearAll() {
        cache.removeAll()
        keyStore?.removeObject(forKey: userDefaultsKey)
    }
    
    // MARK: - 私有方法
    
    /// 从 UserDefaults 加载缓存
    private func loadCache() {
        guard let data = keyStore?.data(forKey: userDefaultsKey) else {
            return
        }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([String: InferenceParametersConfig].self, from: data)
            cache = decoded.values.reduce(into: [:]) { partial, item in
                if let safeItem = Self.sanitized(item) {
                    partial[safeItem.modelId] = safeItem
                }
            }
        } catch {
            Logger.shared.error("[InferenceParametersStore] Failed to load configuration: \(error.localizedDescription)", error: error)
            // 如果解码失败，清空缓存避免损坏数据
            cache = [:]
        }
    }

    /// 将缓存持久化到 UserDefaults
    private func persistCache() {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(cache)
            keyStore?.set(data, forKey: userDefaultsKey)
        } catch {
            Logger.shared.error("[InferenceParametersStore] Failed to save configuration: \(error.localizedDescription)", error: error)
        }
    }
}

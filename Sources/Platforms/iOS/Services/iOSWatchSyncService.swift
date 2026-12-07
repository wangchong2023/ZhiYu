//
//  iOSWatchSyncService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 iOSWatchSync 模块的核心业务逻辑服务。
//
#if os(iOS) && !os(watchOS)
import Foundation
import UFPCore
import WatchConnectivity
import Combine
import Dependencies

/// iOS 端手表同步实现
final class iOSWatchSyncService: NSObject, WatchSyncProtocol, WCSessionDelegate {
    @Published var lastReceivedText: String = ""
    @Published var latestBriefing: String?
    @Published var isBriefingLoading: Bool = false
    @Published var recentInsights: [String] = []
    @Published var todayCaptureCount: Int = 0
    
    /// Factory 风格：可选依赖，DI 未就绪时为 nil
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?
    
    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }
    
    /// 发送Content
    /// - Parameter text: text
    func sendContent(_ text: String) {
        let session = WCSession.default
        guard session.activationState == .activated else {
            Logger.shared.warning("WatchSync_Error1")
            return
        }
        guard session.isPaired else {
            Logger.shared.warning("WatchSync_Error2")
            return
        }
        guard session.isWatchAppInstalled else {
            Logger.shared.warning("WatchSync_Error3")
            return
        }
        
        let userInfo = ["type": "new_page", "content": text, "date": Date()] as [String: Any]
        session.transferUserInfo(userInfo)
        Logger.shared.info("WatchSync_Success")
    }
    
    /// 请求DailyBriefing
    func requestDailyBriefing() {
        // iOS 宿主端通常不主动请求，此接口预留
    }

    func syncDashboardSnapshotToWatch(insights: [String], todayCaptureCount: Int) {
        self.recentInsights = insights
        self.todayCaptureCount = todayCaptureCount
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext([
            "recent_insights": insights,
            "today_capture_count": todayCaptureCount,
            "updated_at": Date().timeIntervalSince1970
        ])
    }
    
    /// 处理BriefingResponse
    /// - Parameter text: text
    func handleBriefingResponse(_ text: String) {
        // iOS 宿主端不处理响应
    }
    
    /// 响应手表的简报请求，生成并推送（防并发重入并正确维护 isBriefingLoading 状态）
    @MainActor
    private func generateAndSendBriefing() {
        guard !isBriefingLoading else { return }
        isBriefingLoading = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isBriefingLoading = false }
            do {
                guard let appStore = ServiceContainer.shared.resolveOptional(AppStore.self), // inject_exempt: Task 内局部解析
                      let llmService = ServiceContainer.shared.resolveOptional((any LLMServiceProtocol).self) else { // inject_exempt: Task 内局部解析
                    return
                }
                
                let twentyFourHoursAgo = Date().addingTimeInterval(-AudioChunkLimits.briefingLookbackSeconds)
                let recentPages = await appStore.pageStore.pages.filter { $0.updatedAt > twentyFourHoursAgo }
                
                guard !recentPages.isEmpty else {
                    sendBriefingToWatch(content: L10n.Watch.briefingNoNewContent)
                    return
                }
                
                // 2. 聚合并使用 LLM 生成简报
                let combinedContent = recentPages
                    .map { "- \($0.title): \($0.content.prefix(AudioChunkLimits.briefingContentPreviewLength))" }
                    .joined(separator: "\n")
                let prompt = L10n.Watch.briefingPromptTemplate(combinedContent)
                let briefing = try await llmService.generate(prompt: prompt, systemPrompt: L10n.Watch.briefingSystemPrompt)
                
                // 3. 推送回手表
                sendBriefingToWatch(content: briefing)
                
            } catch {
                Logger.shared.error("Briefing_Generation_Failed: \(error)")
                sendBriefingToWatch(content: L10n.Watch.briefingFailed)
            }
        }
    }
    
    private func sendBriefingToWatch(content: String) {
        let session = WCSession.default
        guard session.activationState == .activated && session.isPaired && session.isWatchAppInstalled else {
            return
        }
        let userInfo = ["type": "briefing_response", "content": content] as [String: Any]
        session.transferUserInfo(userInfo)
    }
    
    private enum AudioChunkLimits {
        /// 单次手表音频传输允许的最大分片数上限（防御异常包导致内存/存储膨胀）
        static let maxChunkCount: Int = 1024
        /// 单次手表音频组装总字节上限（4 MB，防止塞爆 UserDefaults / KeyStore 触发系统崩溃）
        static let maxTotalAssemblyMB: Int = 4
        static let maxTotalAssemblyBytes: Int = maxTotalAssemblyMB * Int(SystemConstants.bytesPerMB)
        static let zeroCount: Int = 0
        static let fallbackAudioFilename = "watch_audio.m4a"
        static let totalCountSuffix = "__total"
        static let briefingLookbackSeconds: TimeInterval = 86_400
        static let briefingContentPreviewLength: Int = 100
        static let invalidFilenameChars = CharacterSet(
            charactersIn: SystemConstants.Character.slash
                + SystemConstants.Character.backslash
                + SystemConstants.Character.colon
        ).union(.newlines).union(.controlCharacters)
    }

    /// 清洗手表回传音频文件名，先剥离空字节/控制字符再取末级文件名，拦截路径穿越（`../`、`/`、`\`）与单点 `.`
    internal static func sanitizedAudioFilename(_ raw: String) -> String {
        let withoutControl = raw
            .components(separatedBy: CharacterSet.newlines.union(.controlCharacters))
            .joined(separator: SystemConstants.Character.underscore)
        let baseName = URL(fileURLWithPath: withoutControl).lastPathComponent
        let cleaned = baseName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: AudioChunkLimits.invalidFilenameChars)
            .joined(separator: SystemConstants.Character.underscore)
            .trimmingCharacters(in: CharacterSet(charactersIn: SystemConstants.Character.dot))
        return cleaned.isEmpty ? AudioChunkLimits.fallbackAudioFilename : cleaned
    }

    /// 处理接收到的音频分片并组装，支持乱序到达、total 一致性校验与空音频拦截 (TC-WAT-03)
    @MainActor
    func handleReceivedAudioChunk(transferId: String, index: Int, total: Int, filename: String, data: Data) {
        guard !transferId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              total > AudioChunkLimits.zeroCount,
              total <= AudioChunkLimits.maxChunkCount,
              index >= AudioChunkLimits.zeroCount,
              index < total else {
            Logger.shared.warning("iOSWatchSyncService: 无效音频分片参数 transferId=\(transferId) total=\(total) index=\(index)")
            return
        }
        let storageKey = "\(AppConstants.Keys.Storage.iOSAudioAssemblyPrefix)\(transferId)"
        let totalKey = storageKey + AudioChunkLimits.totalCountSuffix
        if let recordedTotal = keyStore?.object(forKey: totalKey) as? Int, recordedTotal != total {
            keyStore?.removeObject(forKey: storageKey)
            keyStore?.removeObject(forKey: totalKey)
            Logger.shared.warning("iOSWatchSyncService: Audio_total_mismatch transferId=\(transferId) expected=\(recordedTotal) got=\(total)")
            return
        }

        var assembly = keyStore?.object(forKey: storageKey) as? [String: Data] ?? [:]
        assembly["\(index)"] = data

        // 校验总组装字节预算，超限时立即拒绝并清理残留缓存，防止 UserDefaults 爆仓
        let totalBytes = assembly.values.reduce(AudioChunkLimits.zeroCount) { $0 + $1.count }
        guard totalBytes <= AudioChunkLimits.maxTotalAssemblyBytes else {
            keyStore?.removeObject(forKey: storageKey)
            keyStore?.removeObject(forKey: totalKey)
            Logger.shared.warning("iOSWatchSyncService: Audio_assembly_exceeds_budget transferId=\(transferId) bytes=\(totalBytes)")
            return
        }

        let safeFilename = Self.sanitizedAudioFilename(filename)
        if assembly.count >= total {
            var chunks: [Data] = []
            for i in AudioChunkLimits.zeroCount..<total {
                if let chunk = assembly["\(i)"] {
                    chunks.append(chunk)
                } else {
                    Logger.shared.warning("Audio_chunk_missing_at_index: \(i)")
                    keyStore?.set(assembly, forKey: storageKey)
                    keyStore?.set(total, forKey: totalKey)
                    return
                }
            }
            let mergedData = AudioSplitter.merge(chunks: chunks)

            keyStore?.removeObject(forKey: storageKey)
            keyStore?.removeObject(forKey: totalKey)

            guard !mergedData.isEmpty else {
                Logger.shared.warning("iOSWatchSyncService: Audio_merged_empty transferId=\(transferId)")
                return
            }

            self.lastReceivedText = "audio:\(safeFilename):\(mergedData.count)"
            NotificationCenter.default.post(name: .didReceiveWatchAudio, object: mergedData, userInfo: ["filename": safeFilename])
            Logger.shared.info("Audio_transfer_completed_and_merged_successfully: \(safeFilename)")
        } else {
            keyStore?.set(assembly, forKey: storageKey)
            keyStore?.set(total, forKey: totalKey)
        }
    }
    
    // MARK: - WCSessionDelegate
    
    /// session回调
    /// - Parameter session: session
    /// - Parameter error: error
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if error != nil {
            Logger.shared.error("WatchSync_Anomaly")
        }
    }
    
    /// sessionDidBecomeInactive回调
    /// - Parameter session: session
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// sessionDid停用回调
    /// - Parameter session: session
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    
    /// session回调
    /// - Parameter session: session
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let type = userInfo["type"] as? String {
            if type == "request_briefing" {
                Task { @MainActor in
                    self.generateAndSendBriefing()
                }
            } else if type == "new_page", let content = userInfo["content"] as? String {
                Task { @MainActor in
                    self.handleReceivedPageContent(content)
                }
            } else if type == "audio_chunk",
                      let transferId = userInfo["transferId"] as? String,
                      let index = userInfo["index"] as? Int,
                      let total = userInfo["total"] as? Int,
                      let filename = userInfo["filename"] as? String,
                      let chunkData = userInfo["data"] as? Data {
                Task { @MainActor in
                    self.handleReceivedAudioChunk(transferId: transferId, index: index, total: total, filename: filename, data: chunkData)
                }
            }
        } else if let content = userInfo["content"] as? String {
            Task { @MainActor in
                self.handleReceivedPageContent(content)
            }
        }
    }
}

extension iOSWatchSyncService: @unchecked Sendable {}
#endif

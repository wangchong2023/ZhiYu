//
//  CollaborationService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：实现 Collaboration 模块的核心业务逻辑服务。
//
import Foundation
import UFPCore
import Combine
import Dependencies

/// 协作服务代理协议
@MainActor
protocol CollaborationDelegate: AnyObject {
    var pages: [KnowledgePage] { get }

    /// 应用Remote更新
    /// - Parameter page: page
    func applyRemoteUpdate(_ page: KnowledgePage) async

    /// 插入RemotePage
    /// - Parameter page: page
    func insertRemotePage(_ page: KnowledgePage) async
}

// MARK: - Collaboration Service
/// 实时多用户协作服务（逻辑编排层）
@MainActor
final class CollaborationService: NSObject, ObservableObject {
    @Published var isAvailable: Bool = false
    @Published var isHosting: Bool = false
    @Published var isJoined: Bool = false
    @Published var connectedPeers: [CollabUser] = []
    @Published var role: CollabRole = .viewer
    @Published var roomName: String = ""
    @Published var recentEdits: [CollabEdit] = []
    @Published var statusMessage: String = ""
    @Published var discoveredRooms: [DiscoveredRoom] = []
    @Published var isSimulator: Bool = false
    @Published var connectionError: String?
    @Published var isConnecting: Bool = false
    @Published var lanHost: String?
    @Published var lanPort: UInt16?
    @Published var activeInvitePayload: CollaborationInvitePayload?

    /// 注入的协作提供商实现
    @Dependency(\.collaborationProvider) private var provider: any CollaborationProviderProtocol
    @Dependency(\.appEnvironment) private var appEnv: any AppEnvironmentProtocol
    /// Factory 风格：属性类型标注为可选（T?）， 自动使用 resolveOptional
    @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?

    /// 数据应用代理
    weak var delegate: CollaborationDelegate?

    private enum SyncConstants {
        static let maxRecentEdits: Int = 100
        static let initialSessionGeneration: UInt64 = 0
        static let generationStep: UInt64 = 1
    }

    /// 会话代际令牌：每次启停或切换会话递增，阻断 stop() 后陈旧异步任务回写本地数据或污染状态文案
    private var sessionGeneration: UInt64 = SyncConstants.initialSessionGeneration
    /// 串行化远端页面落盘任务链，防止高频到达的同 ID 页面同步触发重复插入或 LWW 乱序覆盖
    private var pendingRemoteSyncTask: Task<Void, Never>?

    private var userName: String {
        if let stored = keyStore?.string(forKey: AppConstants.Keys.Storage.userName)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !stored.isEmpty {
            return stored
        }
        return appEnv.deviceName
    }

    // MARK: - Init
    override init() {
        #if targetEnvironment(simulator)
        isSimulator = true
        #endif
        super.init()
        setupProvider()
        checkAvailability()
    }

    private func setupProvider() {
        provider.delegate = self
    }

    /// setDelegate
    /// - Parameter delegate: delegate
    func setDelegate(_ delegate: CollaborationDelegate) {
        self.delegate = delegate
    }

    // MARK: - Availability
    private func checkAvailability() {
        #if targetEnvironment(simulator)
        isAvailable = false
        statusMessage = L10n.Collaboration.Status.simulatorNotSupported
        #else
        isAvailable = true
        statusMessage = L10n.Collaboration.Status.ready
        #endif
    }

    // MARK: - API
    /// 启动Hosting
    /// - Parameter roomName: roomName
    func startHosting(roomName: String) {
        guard isAvailable else { return }
        let trimmedRoomName = roomName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRoomName.isEmpty else { return }
        sessionGeneration &+= SyncConstants.generationStep
        pendingRemoteSyncTask?.cancel()
        pendingRemoteSyncTask = nil
        self.roomName = trimmedRoomName
        self.role = .owner
        connectionError = nil
        provider.startHosting(roomName: trimmedRoomName, userName: userName)
        isHosting = true
        isJoined = true
        // host 启动后自身已"连接"到房间，不需要等待 peer 连入
        isConnecting = false
        rotateInviteCredentials(keepSessionKey: false)
    }

    /// 轮换配对码并立即下发底层传输层吊销旧码（已连接成员不受影响，新成员必须使用新配对码）
    func rotateInviteCredentials(keepSessionKey: Bool = true) {
        guard isHosting else { return }
        let currentKey = keepSessionKey ? activeInvitePayload?.sessionKeyMaterial : nil
        let payload = CollaborationInvitePayload(
            roomName: roomName.isEmpty ? L10n.Collaboration.defaultRoom : roomName,
            hostName: userName,
            transport: .lanQRCode,
            hostIP: lanHost,
            port: lanPort,
            sessionKeyMaterial: currentKey
        )
        activeInvitePayload = payload
        provider.updateInviteSecurity(
            code: payload.inviteCode,
            keyMaterial: payload.sessionKeyMaterial,
            expiresAt: payload.expiresAt
        )
    }

    /// 启动Browsing
    func startBrowsing() {
        guard isAvailable else { return }
        connectionError = nil
        isConnecting = true
        provider.startBrowsing(userName: userName)
    }

    /// 加入Room
    /// - Parameter room: room
    func joinRoom(_ room: DiscoveredRoom) {
        guard isAvailable else { return }
        sessionGeneration &+= SyncConstants.generationStep
        pendingRemoteSyncTask?.cancel()
        pendingRemoteSyncTask = nil
        self.role = .editor
        isConnecting = true
        provider.joinRoom(room)
    }

    /// 通过跨系统邀请链接（zhiyu://collab/join?...）直接发起局域网加密 WebSocket 连接
    @discardableResult
    func joinByInviteURI(_ uri: String) -> Bool {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payload = CollaborationInvitePayload.parse(uri: trimmed),
              let hostIP = payload.hostIP,
              let port = payload.port,
              !payload.sessionKeyMaterial.isEmpty else {
            connectionError = L10n.Collaboration.qr.invalidInviteLink
            return false
        }
        guard !payload.isExpired() else {
            connectionError = L10n.Collaboration.qr.inviteExpired
            return false
        }
        sessionGeneration &+= SyncConstants.generationStep
        pendingRemoteSyncTask?.cancel()
        pendingRemoteSyncTask = nil
        roomName = payload.roomName
        role = .editor
        connectionError = nil
        isConnecting = true
        provider.connectToLAN(
            host: hostIP,
            port: port,
            userName: userName,
            inviteCode: payload.inviteCode,
            keyMaterial: payload.sessionKeyMaterial
        )
        return true
    }

    /// 停止
    func stop() {
        sessionGeneration &+= SyncConstants.generationStep
        pendingRemoteSyncTask?.cancel()
        pendingRemoteSyncTask = nil
        provider.stop()
        isHosting = false
        isJoined = false
        isConnecting = false
        lanHost = nil
        lanPort = nil
        activeInvitePayload = nil
        connectedPeers.removeAll()
        discoveredRooms.removeAll()
        recentEdits.removeAll()
        connectionError = nil
        roomName = ""
        role = .viewer
    }

    // MARK: - Data Transmission

    /// setUserName
    /// - Parameter name: name
    func setUserName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            keyStore?.removeObject(forKey: AppConstants.Keys.Storage.userName)
        } else {
            keyStore?.set(trimmed, forKey: AppConstants.Keys.Storage.userName)
        }
    }

    private func appendEdit(_ edit: CollabEdit) {
        recentEdits.append(edit)
        // 超限时移除最早的记录，保持上限
        if recentEdits.count > SyncConstants.maxRecentEdits {
            recentEdits.removeFirst()
        }
    }
}

// MARK: - CollaborationProviderDelegate
extension CollaborationService: CollaborationProviderDelegate {

    /// providerDid更新Status
    /// - Parameter message: message
    func providerDidUpdateStatus(_ message: String) {
        self.statusMessage = message
    }
    
    /// providerDidDiscoverRoom
    /// - Parameter room: room
    func providerDidDiscoverRoom(_ room: DiscoveredRoom) {
        if !discoveredRooms.contains(where: { $0.id == room.id }) {
            discoveredRooms.append(room)
        }
    }
    
    /// providerDidLoseRoom
    /// - Parameter id: id
    func providerDidLoseRoom(id: String) {
        discoveredRooms.removeAll { $0.id == id }
    }
    
    /// providerDid连接Peer
    /// - Parameter user: user
    func providerDidConnectPeer(_ user: CollabUser) {
        isConnecting = false
        if !connectedPeers.contains(where: { $0.id == user.id }) {
            connectedPeers.append(user)
        }
        isJoined = true
    }
    
    /// providerDid断开Peer
    /// - Parameter id: id
    func providerDidDisconnectPeer(id: String) {
        connectedPeers.removeAll { $0.id == id }
        if connectedPeers.isEmpty && !isHosting {
            isJoined = false
        }
    }
    
    /// providerDid接收Data
    /// - Parameter data: data
    func providerDidReceiveData(_ data: Data, from userID: String) {
        // Try to decode as CollabEdit
        if let edit = try? JSONDecoder().decode(CollabEdit.self, from: data) {
            appendEdit(edit)
            return
        }
        
        // Try to decode as page sync
        if let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           payload[FeatureConstants.CollaborationKey.type] as? String == FeatureConstants.CollaborationKey.pageSync,
           let pageData = payload["page"] as? [String: Any] {
            applyRemotePage(pageData)
            return
        }
    }
    
    /// providerDidEncounterError
    /// - Parameter error: error
    func providerDidEncounterError(_ error: String) {
        self.connectionError = error
        self.isConnecting = false
    }

    /// 更新跨系统局域网 WebSocket 接入点
    func providerDidUpdateLANEndpoint(host: String?, port: UInt16?) {
        self.lanHost = host
        self.lanPort = port
        if isHosting, let current = activeInvitePayload {
            let updated = CollaborationInvitePayload(
                roomName: current.roomName,
                hostName: current.hostName,
                inviteCode: current.inviteCode,
                transport: current.transport,
                hostIP: host,
                port: port,
                sessionKeyMaterial: current.sessionKeyMaterial,
                expiresAt: current.expiresAt
            )
            activeInvitePayload = updated
        }
    }

    /// 连续鉴权失败触发熔断：立即轮换新配对码并吊销旧码
    func providerDidRequestInviteRotation() {
        rotateInviteCredentials(keepSessionKey: true)
    }
}

// MARK: - Remote Page Sync
extension CollaborationService {
    private func applyRemotePage(_ pageData: [String: Any]) {
        guard let idString = pageData["id"] as? String,
              let pageID = UUID(uuidString: idString),
              let title = pageData["title"] as? String,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let content = pageData["content"] as? String,
              let typeRaw = pageData["type"] as? String,
              let pageType = PageType(rawValue: typeRaw),
              let tags = pageData["tags"] as? [String],
              let statusRaw = pageData["status"] as? String,
              let status = PageStatus(rawValue: statusRaw),
              let updatedTs = pageData["updated"] as? TimeInterval,
              updatedTs.isFinite
        else { return }

        let remoteUpdated = Date(timeIntervalSince1970: updatedTs)
        let capturedGeneration = sessionGeneration
        let previousTask = pendingRemoteSyncTask

        pendingRemoteSyncTask = Task { @MainActor [weak self] in
            // 串行等待前序同步任务结束，避免同 ID 连续到达导致重复插入或 LWW 乱序覆盖
            await previousTask?.value
            guard let self,
                  !Task.isCancelled,
                  self.sessionGeneration == capturedGeneration,
                  let delegate = self.delegate else {
                return
            }

            if let existingPage = delegate.pages.first(where: { $0.id == pageID }) {
                // 使用 >= 而非 >，确保相同时间戳的远程更新也能应用（多端并发编辑场景）
                guard remoteUpdated >= existingPage.updatedAt else { return }
                var updated = existingPage
                updated.title = title
                updated.content = content
                updated.pageType = pageType
                updated.tags = tags
                updated.status = status
                updated.updatedAt = remoteUpdated
                await delegate.applyRemoteUpdate(updated)
            } else {
                let newPage = KnowledgePage(
                    id: pageID, title: title, pageType: pageType, content: content, aliases: [], tags: tags,
                    status: status, confidence: .medium, sources: [], relatedPageIDs: [], isPinned: false,
                    contentHash: nil, createdAt: remoteUpdated, updatedAt: remoteUpdated
                )
                await delegate.insertRemotePage(newPage)
            }

            guard !Task.isCancelled, self.sessionGeneration == capturedGeneration else { return }
            self.statusMessage = L10n.Collaboration.Status.pageReceived
        }
    }
}

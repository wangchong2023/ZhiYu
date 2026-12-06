//
//  CollaborationModels.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L2] 业务功能层
//  核心职责：多人协作：Network Framework 连接、实时同步。
//

import Foundation
import CryptoKit

// MARK: - Collaboration Models
struct CollabUser: Identifiable, Codable, Hashable {
    let id: String
    let displayName: String
    let deviceName: String
    let joinedAt: Date

    var displayLabel: String { "\(displayName) (\(deviceName))" }
}

struct CollabEdit: Identifiable, Codable {
    let id: String
    let userID: String
    let pageID: UUID
    let field: String
    let oldValue: String
    let newValue: String
    let timestamp: Date
}

enum CollabRole: String, Codable {
    case owner
    case editor
    case viewer

    var displayName: String {
        switch self {
        case .owner: return L10n.Collaboration.role.owner
        case .editor: return L10n.Collaboration.role.editor
        case .viewer: return L10n.Collaboration.role.viewer
        }
    }

    var icon: String {
        switch self {
        case .owner: return "crown.fill"
        case .editor: return "pencil.circle.fill"
        case .viewer: return "eye.fill"
        }
    }
}

// MARK: - Discovered Room Model
struct DiscoveredRoom: Identifiable, Hashable {
    let id: String
    let platformPeer: AnyHashable // 平台相关的 Peer 对象 (如 NWEndpoint)
    let roomName: String
    let owner: String

    /// 判等比较
    static func == (lhs: DiscoveredRoom, rhs: DiscoveredRoom) -> Bool {
        lhs.id == rhs.id
    }

    /// 计算哈希值
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

// MARK: - 跨操作系统协作邀请码与二维码协议骨架

/// 跨系统协作连接通道类型（屏蔽底层实现差异，后续可平滑挂载 Network.framework LAN WebSocket 传输）
enum CollaborationTransportKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case appleMultipeer
    case lanQRCode
    case offlinePackage

    var id: String { rawValue }
}

/// 跨系统邀请协议常量（零魔鬼数字）
enum CollaborationInviteProtocol {
    static let scheme = "zhiyu"
    static let host = "collab"
    static let joinPath = "/join"
    static let version = 1
    static let codeLength = 6
    static let alphabet: [Character] = {
        let excluded: Set<UInt32> = [UnicodeScalar("I").value, UnicodeScalar("O").value]
        let letterScalars = (UnicodeScalar("A").value...UnicodeScalar("Z").value)
            .filter { !excluded.contains($0) }
        let digitScalars = Array(UnicodeScalar("2").value...UnicodeScalar("9").value)
        return (letterScalars + digitScalars).compactMap(UnicodeScalar.init).map(Character.init)
    }()
    static let fnvOffsetBasis: UInt64 = 14_695_981_039_346_656_037
    static let fnvPrime: UInt64 = 1_099_511_628_211
    static let queryKeyCode = "code"
    static let queryKeyRoom = "room"
    static let queryKeyHost = "host"
    static let queryKeyIP = "ip"
    static let queryKeyPort = "port"
    static let queryKeySecret = "k"
    static let queryKeyExpiresAt = "exp"
    static let queryKeyTransport = "transport"
    static let queryKeyVersion = "v"
    static let wsScheme = "ws"
    /// 邀请凭证默认有效期（5 分钟 = 300 秒）
    static let inviteTTLSeconds: TimeInterval = 300
    /// WebSocket 握手鉴权超时时间（秒）
    static let handshakeTimeoutSeconds: UInt64 = 5
    /// 连续鉴权失败熔断阈值（达到后强制轮换新配对码）
    static let maxFailedAuthAttempts = 5
    /// 会话密钥随机字节数（256-bit）
    static let sessionKeyByteCount = 32
    /// 握手包类型标识
    static let handshakeType = "collab_auth_handshake"
    /// 加密帧类型标识
    static let encryptedEnvelopeType = "collab_e2ee_v1"
}

/// 跨操作系统扫码/配对码协作邀请载荷（支持 macOS / iOS / Windows / Android / 鸿蒙 / Web 统一解析）
struct CollaborationInvitePayload: Codable, Equatable, Sendable {
    let version: Int
    let roomName: String
    let hostName: String
    let inviteCode: String
    let transport: CollaborationTransportKind
    let hostIP: String?
    let port: UInt16?
    let sessionKeyMaterial: String
    let expiresAt: Date

    init(
        roomName: String,
        hostName: String,
        inviteCode: String? = nil,
        transport: CollaborationTransportKind = .lanQRCode,
        hostIP: String? = nil,
        port: UInt16? = nil,
        sessionKeyMaterial: String? = nil,
        expiresAt: Date? = nil,
        version: Int = CollaborationInviteProtocol.version
    ) {
        self.version = version
        self.roomName = roomName
        self.hostName = hostName
        self.inviteCode = inviteCode ?? Self.generateCode(seed: "\(roomName)-\(hostName)-\(UUID().uuidString)")
        self.transport = transport
        self.hostIP = hostIP
        self.port = port
        self.sessionKeyMaterial = sessionKeyMaterial ?? CollaborationCryptoBox.generateKeyMaterial()
        let rawExpiry = expiresAt ?? Date().addingTimeInterval(CollaborationInviteProtocol.inviteTTLSeconds)
        // 按整秒对齐，确保 URI 序列化往返 Equatable 精确一致
        self.expiresAt = Date(timeIntervalSince1970: floor(rawExpiry.timeIntervalSince1970))
    }

    /// 跨平台浏览器/客户端直连 WebSocket 地址（仅在房主局域网监听就绪时有值）
    var wsURL: String? {
        guard let hostIP, !hostIP.isEmpty, let port else { return nil }
        return "\(CollaborationInviteProtocol.wsScheme)://\(hostIP):\(port)"
    }

    /// 剩余有效秒数（用于 UI 倒计时与过期判定）
    func remainingSeconds(at now: Date = Date()) -> Int {
        max(0, Int(ceil(expiresAt.timeIntervalSince(now))))
    }

    /// 是否已过期
    func isExpired(at now: Date = Date()) -> Bool {
        now >= expiresAt
    }

    /// 序列化为跨端统一 URI（用于二维码渲染与剪贴板分享）
    var uri: String {
        var components = URLComponents()
        components.scheme = CollaborationInviteProtocol.scheme
        components.host = CollaborationInviteProtocol.host
        components.path = CollaborationInviteProtocol.joinPath
        var queryItems = [
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyCode, value: inviteCode),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyRoom, value: roomName),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyHost, value: hostName),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyTransport, value: transport.rawValue),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyVersion, value: "\(version)"),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeySecret, value: sessionKeyMaterial),
            URLQueryItem(name: CollaborationInviteProtocol.queryKeyExpiresAt, value: "\(Int(expiresAt.timeIntervalSince1970))")
        ]
        if let hostIP, !hostIP.isEmpty {
            queryItems.append(URLQueryItem(name: CollaborationInviteProtocol.queryKeyIP, value: hostIP))
        }
        if let port {
            queryItems.append(URLQueryItem(name: CollaborationInviteProtocol.queryKeyPort, value: "\(port)"))
        }
        components.queryItems = queryItems
        return components.string ?? ""
    }

    /// 基于 FNV-1a 确定性生成 6 位防混淆大写配对码（纯函数，支持单元测试）
    static func generateCode(seed: String) -> String {
        var hash = CollaborationInviteProtocol.fnvOffsetBasis
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* CollaborationInviteProtocol.fnvPrime
        }
        let alphabet = CollaborationInviteProtocol.alphabet
        let count = UInt64(alphabet.count)
        var chars: [Character] = []
        chars.reserveCapacity(CollaborationInviteProtocol.codeLength)
        for _ in 0..<CollaborationInviteProtocol.codeLength {
            let idx = Int(hash % count)
            chars.append(alphabet[idx])
            hash = (hash / count) ^ (hash &* CollaborationInviteProtocol.fnvPrime)
        }
        return String(chars)
    }

    /// 解析跨端扫码 URI 为强类型邀请载荷（纯函数，支持单元测试）
    static func parse(uri: String) -> CollaborationInvitePayload? {
        guard let components = URLComponents(string: uri),
              components.scheme == CollaborationInviteProtocol.scheme,
              components.host == CollaborationInviteProtocol.host,
              components.path == CollaborationInviteProtocol.joinPath,
              let items = components.queryItems else {
            return nil
        }
        let map = Dictionary(items.compactMap { item in
            item.value.map { (item.name, $0) }
        }, uniquingKeysWith: { _, latest in latest })

        guard let code = map[CollaborationInviteProtocol.queryKeyCode],
              code.count == CollaborationInviteProtocol.codeLength,
              let room = map[CollaborationInviteProtocol.queryKeyRoom],
              !room.isEmpty,
              let host = map[CollaborationInviteProtocol.queryKeyHost],
              !host.isEmpty else {
            return nil
        }

        let transportRaw = map[CollaborationInviteProtocol.queryKeyTransport] ?? CollaborationTransportKind.lanQRCode.rawValue
        let transport = CollaborationTransportKind(rawValue: transportRaw) ?? .lanQRCode
        let version = map[CollaborationInviteProtocol.queryKeyVersion].flatMap(Int.init) ?? CollaborationInviteProtocol.version
        let hostIP = map[CollaborationInviteProtocol.queryKeyIP].flatMap { $0.isEmpty ? nil : $0 }
        let port = map[CollaborationInviteProtocol.queryKeyPort].flatMap(UInt16.init)
        let keyMaterial = map[CollaborationInviteProtocol.queryKeySecret] ?? ""
        let expiresTimestamp = map[CollaborationInviteProtocol.queryKeyExpiresAt].flatMap(TimeInterval.init)
        let expiresAt = expiresTimestamp.map(Date.init(timeIntervalSince1970:))
            ?? Date().addingTimeInterval(CollaborationInviteProtocol.inviteTTLSeconds)
        return CollaborationInvitePayload(
            roomName: room,
            hostName: host,
            inviteCode: code,
            transport: transport,
            hostIP: hostIP,
            port: port,
            sessionKeyMaterial: keyMaterial,
            expiresAt: expiresAt,
            version: version
        )
    }
}

// MARK: - 端到端加密箱（CryptoKit AES-256-GCM）与首帧握手鉴权守卫

/// WebSocket 首帧认证握手包
struct CollaborationHandshakePacket: Codable, Equatable, Sendable {
    let type: String
    let inviteCode: String
    let userName: String
    let timestamp: TimeInterval

    init(inviteCode: String, userName: String, timestamp: TimeInterval = Date().timeIntervalSince1970) {
        self.type = CollaborationInviteProtocol.handshakeType
        self.inviteCode = inviteCode
        self.userName = userName
        self.timestamp = timestamp
    }
}

/// 端到端加密传输信封
struct CollaborationEncryptedEnvelope: Codable, Equatable, Sendable {
    let type: String
    let ciphertext: Data

    init(ciphertext: Data) {
        self.type = CollaborationInviteProtocol.encryptedEnvelopeType
        self.ciphertext = ciphertext
    }
}

/// 基于 Apple 原生 CryptoKit 的 AES-256-GCM 载荷加解密工具（纯函数，零第三方依赖）
enum CollaborationCryptoBox {
    /// 生成 256-bit 随机 Base64URL 会话密钥材料
    static func generateKeyMaterial() -> String {
        let key = SymmetricKey(size: .bits256)
        let rawData = key.withUnsafeBytes { Data($0) }
        return rawData.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// 将密钥材料派生为 256-bit 对称密钥（SHA-256）
    private static func deriveKey(from material: String) -> SymmetricKey {
        let digest = SHA256.hash(data: Data(material.utf8))
        return SymmetricKey(data: digest)
    }

    /// AES-256-GCM 加密明文载荷并封装为可传输 JSON 信封
    static func seal(_ plaintext: Data, usingKeyMaterial material: String) -> Data? {
        guard !material.isEmpty else { return nil }
        let key = deriveKey(from: material)
        guard let sealed = try? AES.GCM.seal(plaintext, using: key),
              let combined = sealed.combined else {
            return nil
        }
        return try? JSONEncoder().encode(CollaborationEncryptedEnvelope(ciphertext: combined))
    }

    /// 校验完整性并解密 AES-256-GCM 信封；密钥错误或密文被篡改返回 nil
    static func open(_ envelopeData: Data, usingKeyMaterial material: String) -> Data? {
        guard !material.isEmpty,
              let envelope = try? JSONDecoder().decode(CollaborationEncryptedEnvelope.self, from: envelopeData),
              envelope.type == CollaborationInviteProtocol.encryptedEnvelopeType else {
            return nil
        }
        let key = deriveKey(from: material)
        guard let box = try? AES.GCM.SealedBox(combined: envelope.ciphertext),
              let plaintext = try? AES.GCM.open(box, using: key) else {
            return nil
        }
        return plaintext
    }
}

/// 鉴权结果枚举
enum CollaborationAuthDecision: Equatable, Sendable {
    case accepted(userName: String)
    case rejectedExpired
    case rejectedInvalidCode
    case trippedCircuitBreaker
}

/// 服务端配对码握手鉴权守卫（含有效期校验 + 防爆破 5 次熔断，纯值类型便于单元测试）
struct CollaborationAuthGuard: Sendable {
    private(set) var activeCode: String
    private(set) var expiresAt: Date
    private(set) var failedAttempts: Int = 0

    init(activeCode: String, expiresAt: Date) {
        self.activeCode = activeCode
        self.expiresAt = expiresAt
    }

    /// 刷新/吊销旧配对码并清零失败计数
    mutating func rotate(newCode: String, expiresAt: Date) {
        self.activeCode = newCode
        self.expiresAt = expiresAt
        self.failedAttempts = 0
    }

    /// 校验客户端握手包：过期拒收、错码计数、达到熔断阈值强制触发换码
    mutating func evaluate(packet: CollaborationHandshakePacket, now: Date = Date()) -> CollaborationAuthDecision {
        guard packet.type == CollaborationInviteProtocol.handshakeType else {
            return recordFailure()
        }
        if now >= expiresAt {
            return .rejectedExpired
        }
        guard !activeCode.isEmpty, packet.inviteCode.uppercased() == activeCode.uppercased() else {
            return recordFailure()
        }
        failedAttempts = 0
        let safeUser = packet.userName.trimmingCharacters(in: .whitespacesAndNewlines)
        return .accepted(userName: safeUser.isEmpty ? PlatformConstants.NetworkCollaboration.unknownOwner : safeUser)
    }

    private mutating func recordFailure() -> CollaborationAuthDecision {
        failedAttempts += 1
        if failedAttempts >= CollaborationInviteProtocol.maxFailedAuthAttempts {
            return .trippedCircuitBreaker
        }
        return .rejectedInvalidCode
    }
}

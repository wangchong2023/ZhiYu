//
//  MultipeerCollaborationProvider+WebSocket.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：局域网 WebSocket (RFC 6455) 握手认证与加密载荷收发扩展。
//

import Foundation
import Network
import UFPCore

// MARK: - 局域网 WebSocket 连接处理

extension MultipeerCollaborationProvider {
    func handleWSListenerState(_ wsListener: NWListener, state: NWListener.State) {
        switch state {
        case .ready:
            guard let port = wsListener.port?.rawValue else { return }
            let host = LANAddressResolver.primaryLocalIPv4Address() ?? LANTransportConstants.fallbackLoopbackHost
            lanEndpoint = (host: host, port: port)
            delegate?.providerDidUpdateLANEndpoint(host: host, port: port)
        case .failed, .cancelled:
            lanEndpoint = nil
            delegate?.providerDidUpdateLANEndpoint(host: nil, port: nil)
        default:
            break
        }
    }

    func handleIncomingWSConnection(_ connection: NWConnection) {
        unauthenticatedWSConnections.append(connection)
        connection.stateUpdateHandler = { [weak self] state in
            runOnMainSync {
                self?.handleIncomingWSState(connection, state: state)
            }
        }
        connection.start(queue: .main)
    }

    func handleIncomingWSState(_ connection: NWConnection, state: NWConnection.State) {
        switch state {
        case .ready:
            awaitWSHandshake(on: connection)
        case .failed, .cancelled:
            unauthenticatedWSConnections.removeAll { $0 === connection }
            if let idx = wsConnections.firstIndex(where: { $0 === connection }) {
                wsConnections.remove(at: idx)
                delegate?.providerDidDisconnectPeer(id: LANTransportConstants.wsPeerPrefix)
            }
        default:
            break
        }
    }

    /// 隔离区首帧握手校验：必须在 5 秒内收到匹配当前配对码的握手帧，否则强制断开
    func awaitWSHandshake(on connection: NWConnection) {
        let timeoutNs = CollaborationInviteProtocol.handshakeTimeoutSeconds * 1_000_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutNs)
            guard let self, self.unauthenticatedWSConnections.contains(where: { $0 === connection }) else { return }
            self.unauthenticatedWSConnections.removeAll { $0 === connection }
            connection.cancel()
        }

        connection.receiveMessage { [weak self] data, _, _, error in
            runOnMainSync {
                guard let self else { return }
                self.unauthenticatedWSConnections.removeAll { $0 === connection }
                guard error == nil,
                      let data,
                      let packet = try? JSONDecoder().decode(CollaborationHandshakePacket.self, from: data) else {
                    connection.cancel()
                    return
                }
                switch self.authGuard.evaluate(packet: packet) {
                case .accepted(let remoteUser):
                    self.promoteAuthenticatedWSConnection(connection, userName: remoteUser)
                case .trippedCircuitBreaker:
                    connection.cancel()
                    self.delegate?.providerDidRequestInviteRotation()
                case .rejectedExpired, .rejectedInvalidCode:
                    connection.cancel()
                }
            }
        }
    }

    func promoteAuthenticatedWSConnection(_ connection: NWConnection, userName: String) {
        guard !wsConnections.contains(where: { $0 === connection }) else { return }
        wsConnections.append(connection)
        let peerID = "\(userName)|\(UUID().uuidString.prefix(PlatformConstants.NetworkCollaboration.peerIDSuffixLength))"
        let user = CollabUser(id: peerID, displayName: userName, deviceName: LANTransportConstants.wsPeerPrefix, joinedAt: Date())
        delegate?.providerDidConnectPeer(user)
        receiveWSMessage(from: connection, peerID: peerID)
    }

    func handleOutboundWSConnection(_ connection: NWConnection, peerID: String, handshake: CollaborationHandshakePacket) {
        connection.stateUpdateHandler = { [weak self] state in
            runOnMainSync {
                self?.handleOutboundWSState(connection, state: state, peerID: peerID, handshake: handshake)
            }
        }
        connection.start(queue: .main)
    }

    func handleOutboundWSState(
        _ connection: NWConnection,
        state: NWConnection.State,
        peerID: String,
        handshake: CollaborationHandshakePacket
    ) {
        switch state {
        case .ready:
            if pendingLANConnection === connection {
                pendingLANConnection = nil
            }
            guard !wsConnections.contains(where: { $0 === connection }) else { return }
            wsConnections.append(connection)
            if let handshakeData = try? JSONEncoder().encode(handshake) {
                let wsMetadata = NWProtocolWebSocket.Metadata(opcode: .text)
                let wsContext = NWConnection.ContentContext(identifier: LANTransportConstants.wsPeerPrefix, metadata: [wsMetadata])
                connection.send(content: handshakeData, contentContext: wsContext, isComplete: true, completion: .idempotent)
            }
            let user = CollabUser(id: peerID, displayName: Self.parseDisplayName(from: peerID), deviceName: LANTransportConstants.wsPeerPrefix, joinedAt: Date())
            delegate?.providerDidConnectPeer(user)
            receiveWSMessage(from: connection, peerID: peerID)
        case .failed, .cancelled:
            if pendingLANConnection === connection {
                pendingLANConnection = nil
            }
            if let idx = wsConnections.firstIndex(where: { $0 === connection }) {
                wsConnections.remove(at: idx)
                delegate?.providerDidDisconnectPeer(id: peerID)
            }
        default:
            break
        }
    }

    func receiveWSMessage(from connection: NWConnection, peerID: String) {
        connection.receiveMessage { [weak self] data, _, isComplete, error in
            runOnMainSync {
                guard let self else { return }
                if let data, !data.isEmpty {
                    // 仅接受通过 AES-256-GCM 完整性校验解密后的载荷，杜绝明文伪造注入
                    if let decrypted = CollaborationCryptoBox.open(data, usingKeyMaterial: self.activeKeyMaterial) {
                        self.delegate?.providerDidReceiveData(decrypted, from: peerID)
                    }
                }
                if error == nil && !isComplete {
                    self.receiveWSMessage(from: connection, peerID: peerID)
                }
            }
        }
    }
}

//
//  CollaborationComponents.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：多人协作：Multipeer 连接、实时同步。
//
import SwiftUI
import UFPDesignSystem
#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
#endif

// MARK: - Collab Info Row
/// 协作信息提示行（图标 + 文字），轻量级复用组件。
/// 协作信息提示行组件
/// 负责以紧凑的图标与文本形式展示协作相关的元数据信息
struct CollabInfoRow: View {
    let icon: String
    let text: String
    
    var body: some View {
        InfoIconRow(icon: icon, text: text)
    }
}

// MARK: - Discovered Room Row
/// 发现房间列表行。
/// 发现房间列表行组件
/// 负责展示局域网内扫描到的可用协作房间，支持展示房主信息及点击加入交互
struct DiscoveredRoomRow: View {
    let room: DiscoveredRoom
    let onJoin: () -> Void

    var body: some View {
        Button(action: onJoin) {
            HStack {
                Image(systemName: DesignTokens.Icons.collaboration)
                    .foregroundStyle(.appAccent)

                VStack(alignment: .leading) {
                    Text(room.roomName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.appText)
                    Text("\(L10n.Collaboration.hostedBy) \(room.owner)")
                        .font(.caption)
                        .foregroundStyle(.appSecondary)
                }

                Spacer()

                Image(systemName: DesignTokens.Icons.forwardCircle)
                    .foregroundStyle(.appAccent)
            }
            .collabCardStyle()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("collab-discovered-room-\(room.id)")
    }
}

// MARK: - Connected Peer Row
/// 已连接用户行。
/// 已连接用户行组件
/// 负责展示当前会话中已连接的其他成员身份信息、角色及加入时间
struct ConnectedPeerRow: View {
    let peer: CollabUser
    var showRole: Bool = false
    var roleDisplayName: String?

    var body: some View {
        HStack {
            Image(systemName: DesignTokens.Icons.person)
                .foregroundStyle(.appAccent)
            Text(peer.displayName)
                .font(.subheadline)
                .foregroundStyle(.appText)
            Spacer()
            if showRole, let roleName = roleDisplayName {
                Text(roleName)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            } else {
                Text(peer.joinedAt, style: .time)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
        }
        .collabCardStyle()
        .accessibilityIdentifier("collab-connected-peer-\(peer.id)")
    }
}

// MARK: - Recent Edit Row
/// 最近编辑记录行。
/// 最近编辑记录行组件
/// 负责实时展示会话中发生的原子编辑操作流，增强协同感与操作追溯
struct RecentEditRow: View {
    let edit: CollabEdit

    var body: some View {
        HStack {
            Image(systemName: DesignTokens.Icons.pencilCircle)
                .foregroundStyle(.appConcept)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) { // 2
                Text(edit.userID.components(separatedBy: "|").first ?? edit.userID)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.appText)
                Text("\(edit.field)  \(String(edit.newValue.prefix(DesignTokens.Metrics.maxCollabEditPreviewLength)))") // 50
                    .font(.caption2)
                    .foregroundStyle(.appSecondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(edit.timestamp, style: .time)
                .font(.caption2)
                .foregroundStyle(.appSecondary)
        }
        .collabCardStyle()
        .accessibilityIdentifier("collab-edit-row-\(edit.id)")
    }
}

// MARK: - Role Badge
/// 角色徽章（Owner/Editor/Viewer）。
/// 协作角色徽章组件
/// 负责根据用户的协作权限（房主/编辑/查看）展示视觉化的角色标识
struct CollabRoleBadge: View {
    let role: CollabRole
    
    private var color: Color {
        switch role {
        case .owner: return Color.theme.yellow
        case .editor: return .appAccent
        case .viewer: return .appSecondary
        }
    }
    
    var body: some View {
        Text(role.displayName)
            .font(.caption.weight(.medium))
            .padding(.horizontal, DesignTokens.Spacing.small) // 8
            .padding(.vertical, DesignTokens.Spacing.tiny) // 4
            .background(color.opacity(DesignTokens.Colors.Opacity.glassOpacity)) // 0.15
            .clipShape(Capsule())
            .foregroundStyle(color)
    }
}

/// 协作卡片样式修饰符，消除 CollaborationView 与 CollaborationComponents 的 cardStyle 参数重复
extension View {
    func collabCardStyle() -> some View {
        self
            .cardStyle(
                horizontalPadding: DesignTokens.Spacing.standardPadding,
                verticalPadding: DesignTokens.Spacing.standardPadding,
                backgroundOpacity: DesignTokens.Opacity.solid,
                cornerRadius: DesignTokens.Spacing.standardRadius
            )
    }
}

// MARK: - 跨系统二维码生成器与分享卡片（纯 CoreImage，零 UIKit/AppKit/#if os() 依赖）

/// 二维码渲染尺寸与纠错等级常量
private enum CollabQRConstants {
    static let qrSideLength: CGFloat = 148
    static let qrRenderScale: CGFloat = 1.0
    static let correctionLevel = "M"
    static let qrSymbolName = "qrcode"
    static let countdownIntervalSeconds: TimeInterval = 1.0
    static let secondsPerMinute = 60
    static let urgentThresholdSeconds = 30
}

/// 跨系统协作二维码视图（基于 CoreImage 原生滤镜，iOS / iPadOS / macOS 通用）
struct CollaborationQRCodeView: View {
    let content: String

    var body: some View {
        Group {
            if let cgImage = makeQRCodeImage(from: content) {
                Image(decorative: cgImage, scale: CollabQRConstants.qrRenderScale)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: CollabQRConstants.qrSymbolName)
                    .font(.largeTitle)
                    .foregroundStyle(.appSecondary)
            }
        }
        .frame(width: CollabQRConstants.qrSideLength, height: CollabQRConstants.qrSideLength)
        .padding(DesignTokens.Spacing.medium)
        .background(Color.theme.white)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.cardRadius, style: .continuous))
    }

    private func makeQRCodeImage(from text: String) -> CGImage? {
        #if canImport(CoreImage)
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = CollabQRConstants.correctionLevel
        guard let outputImage = filter.outputImage else { return nil }
        let context = CIContext()
        return context.createCGImage(outputImage, from: outputImage.extent)
        #else
        return nil
        #endif
    }
}

/// 跨操作系统扫码分享卡片：仅开启会话后激活二维码，带 5 分钟倒计时自动轮换与即时吊销旧码
struct CollaborationCrossOSInviteCard: View {
    let payload: CollaborationInvitePayload?
    let isHostingDisabled: Bool
    let onStartHosting: () -> Void
    let onCopyLink: () -> Void
    let onRegenerate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.standardPadding) {
            HStack {
                AppSectionHeader(
                    title: L10n.Collaboration.qr.title,
                    icon: CollabQRConstants.qrSymbolName,
                    iconColor: .appAccent
                )
                Spacer()
                Text(L10n.Collaboration.qr.crossOSChannel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .padding(.horizontal, DesignTokens.Spacing.small)
                    .padding(.vertical, DesignTokens.Spacing.atomic)
                    .background(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                    .clipShape(Capsule())
            }

            Divider().opacity(DesignTokens.Opacity.subtle)

            if let payload {
                activeQRContent(payload: payload)
            } else {
                inactiveLockedGuide
            }
        }
        .padding(DesignTokens.Spacing.standardPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .appContainer(
            background: Color.appCard.opacity(DesignTokens.Opacity.dim),
            cornerRadius: DesignTokens.Metrics.dashboardRadius,
            padding: false
        )
    }

    private var inactiveLockedGuide: some View {
        VStack(spacing: DesignTokens.Spacing.medium) {
            ZStack {
                Circle()
                    .fill(Color.appAccent.opacity(DesignTokens.Opacity.subtle))
                    .frame(width: DesignTokens.IconSize.xxlarge, height: DesignTokens.IconSize.xxlarge)
                Image(systemName: DesignTokens.Icons.lock)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.appAccent)
            }
            .padding(.top, DesignTokens.Spacing.small)

            Text(L10n.Collaboration.qr.startHostingToGenerate)
                .font(.subheadline)
                .foregroundStyle(.appSecondary)
                .multilineTextAlignment(.center)

            Button(action: onStartHosting) {
                Label(L10n.Collaboration.hostSession, systemImage: DesignTokens.Icons.broadcast)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.theme.white)
                    .padding(.horizontal, DesignTokens.Spacing.wide)
                    .padding(.vertical, DesignTokens.Spacing.small)
                    .background(Color.appAccent)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isHostingDisabled)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.medium)
    }

    private func activeQRContent(payload: CollaborationInvitePayload) -> some View {
        TimelineView(.periodic(from: .now, by: CollabQRConstants.countdownIntervalSeconds)) { context in
            let remaining = payload.remainingSeconds(at: context.date)
            HStack(alignment: .center, spacing: DesignTokens.Spacing.wide) {
                CollaborationQRCodeView(content: payload.uri)

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
                    Text(L10n.Collaboration.qr.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.appSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.atomic) {
                        HStack(spacing: DesignTokens.Spacing.small) {
                            Text(L10n.Collaboration.qr.inviteCode)
                                .font(.caption)
                                .foregroundStyle(.appSecondary)
                            countdownBadge(remainingSeconds: remaining)
                        }
                        Text(payload.inviteCode)
                            .font(.title2.weight(.bold).monospaced())
                            .foregroundStyle(.appText)
                            .textSelection(.enabled)
                        if let wsURL = payload.wsURL {
                            HStack(spacing: DesignTokens.Spacing.tiny) {
                                Circle()
                                    .fill(Color.theme.green)
                                    .frame(
                                        width: FeatureConstants.WorkspaceV2.statusBarDotSize,
                                        height: FeatureConstants.WorkspaceV2.statusBarDotSize
                                    )
                                Text(wsURL)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(Color.theme.green)
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                            }
                            .padding(.top, DesignTokens.Spacing.atomic)
                        }
                    }

                    inviteActionButtons
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: remaining) { _, newValue in
                if newValue == 0 {
                    onRegenerate()
                }
            }
        }
    }

    private var inviteActionButtons: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Button(action: onCopyLink) {
                Label(L10n.Collaboration.qr.copyLink, systemImage: DesignTokens.Icons.copy)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.theme.white)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.small)
                    .background(Color.appAccent)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            Button(action: onRegenerate) {
                Label(L10n.Collaboration.qr.regenerate, systemImage: DesignTokens.Icons.refresh)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.appText)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.small)
                    .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private func countdownBadge(remainingSeconds: Int) -> some View {
        let minutes = remainingSeconds / CollabQRConstants.secondsPerMinute
        let seconds = remainingSeconds % CollabQRConstants.secondsPerMinute
        let formatted = String(format: "%02d:%02d", minutes, seconds)
        let isUrgent = remainingSeconds <= CollabQRConstants.urgentThresholdSeconds
        let tint: Color = isUrgent ? Color.theme.orange : Color.theme.green
        return Label(formatted, systemImage: DesignTokens.Icons.clock)
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, DesignTokens.Spacing.small)
            .padding(.vertical, DesignTokens.Spacing.atomic)
            .background(tint.opacity(DesignTokens.Opacity.subtle))
            .clipShape(Capsule())
    }
}

/// 跨系统邀请链接直连卡片（支持 macOS / iPhone 粘贴局域网邀请 URI 直接建立 WebSocket 连接）
struct CollaborationJoinByInviteCard: View {
    @Binding var inviteLinkInput: String
    let isDisabled: Bool
    let onJoinByLink: () -> Void

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.small) {
            Image(systemName: DesignTokens.Icons.link)
                .font(.caption)
                .foregroundStyle(.appAccent)

            TextField(L10n.Collaboration.qr.joinByLinkPlaceholder, text: $inviteLinkInput)
                .textFieldStyle(.plain)
                .font(.caption.monospaced())
                .disabled(isDisabled)
                .onSubmit(onJoinByLink)

            Button(action: onJoinByLink) {
                Text(L10n.Collaboration.qr.joinByLinkAction)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.theme.white)
                    .padding(.horizontal, DesignTokens.Spacing.medium)
                    .padding(.vertical, DesignTokens.Spacing.tiny)
                    .background(Color.appAccent)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isDisabled || inviteLinkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        .background(Color.appBackground.opacity(DesignTokens.Opacity.medium))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Spacing.smallRadius, style: .continuous))
    }
}

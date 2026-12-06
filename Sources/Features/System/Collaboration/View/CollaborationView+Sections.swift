//
//  CollaborationView+Sections.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/12/04.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层
//  核心职责：提供 CollaborationViewContent 的房间列表、会话信息、成员状态与最近编辑流子视图。
//

import SwiftUI
import UFPCore
import UFPDesignSystem

extension CollaborationViewContent {
    // MARK: - Discovered Rooms
    var discoveredRoomsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            Text(L10n.Collaboration.nearbyRooms)
                .font(.headline)
                .foregroundStyle(.appText)

            if collabService.discoveredRooms.isEmpty {
                HStack {
                    ProgressView()
                    Text(L10n.Collaboration.searching)
                        .font(.subheadline)
                        .foregroundStyle(.appSecondary)
                }
                .collabCardStyle()
            } else {
                ForEach(collabService.discoveredRooms) { room in
                    DiscoveredRoomRow(room: room) {
                        collabService.joinRoom(room)
                    }
                }
            }
        }
    }

    // MARK: - Session Info
    var sessionSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            HStack {
                Image(systemName: DesignTokens.Icons.crown)
                    .foregroundStyle(Color.theme.yellow)
                Text(collabService.roomName)
                    .font(.headline)
                    .foregroundStyle(.appText)
                Spacer()
                CollabRoleBadge(role: collabService.role)
                    .accessibilityIdentifier("collab-role-badge")
            }
            .collabCardStyle()
            .accessibilityIdentifier("collab-session-info")

            leaveButton
        }
    }

    var leaveButton: some View {
        HStack {
            if idiom == .mac { Spacer() }
            AppAdaptiveActionButton(
                title: L10n.Collaboration.leaveSession,
                systemImage: DesignTokens.Icons.errorCircle,
                style: .destructive
            ) {
                collabService.stop()
            }
            .accessibilityIdentifier("collab-leave-button")
        }
    }

    // MARK: - Peers
    var peersSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            Text(L10n.Collaboration.connectedUsers)
                .font(.headline)
                .foregroundStyle(.appText)
                .accessibilityIdentifier("collab-peers-header")

            // Self
            HStack {
                Image(systemName: DesignTokens.Icons.personCheck)
                    .foregroundStyle(Color.theme.green)
                Text(userName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.appText)
                Spacer()
                Text(collabService.role.displayName)
                    .font(.caption)
                    .foregroundStyle(.appSecondary)
            }
            .collabCardStyle()
            .accessibilityIdentifier("collab-self-peer")

            ForEach(collabService.connectedPeers) { peer in
                ConnectedPeerRow(peer: peer, showRole: false)
                    .accessibilityIdentifier("collab-peer-\(peer.id)")
            }
        }
    }

    // MARK: - Recent Edits
    var editsSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.medium) {
            Text(L10n.Collaboration.recentEdits)
                .font(.headline)
                .foregroundStyle(.appText)
                .accessibilityIdentifier("collab-edits-header")

            if recentEditsSnapshot.isEmpty {
                Text(L10n.Collaboration.noEdits)
                    .font(.subheadline)
                    .foregroundStyle(.appSecondary)
                    .collabCardStyle()
                    .accessibilityIdentifier("collab-no-edits")
            } else {
                ForEach(recentEditsSnapshot) { edit in
                    RecentEditRow(edit: edit)
                        .accessibilityIdentifier("collab-edit-\(edit.id)")
                }
            }
        }
    }
}

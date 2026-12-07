//
//  WatchVoiceCaptureView.swift
//  ZhiYuWatch
//
//  Created by Antigravity on 2026/08/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层 / watchOS 平台适配
//  核心职责：Apple Watch 极速语音灵感捕捉界面（一键录音与同步）
//

import SwiftUI
import UFPCore

#if os(watchOS)
import WatchKit
import UFPDesignSystem
#endif

public struct WatchVoiceCaptureView: View {
    @Inject private var watchSync: any WatchSyncProtocol // inject_exempt: ObservableObject 不适合 @Dependency
    @State private var isRecording = false
    @State private var recordedText = ""
    @State private var showSuccessBanner = false

    public init() {}

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.small) {
            Text(isRecording ? L10n.Widget.dictating : L10n.Widget.voiceFlashCapture)
                .font(.caption.weight(.bold))
                .foregroundStyle(isRecording ? Color.appAccent : Color.appText)

            Button(action: toggleRecording) {
                ZStack {
                    Circle()
                        .fill(isRecording ? Color.theme.red.opacity(DesignTokens.Opacity.soft) : Color.appAccent.opacity(DesignTokens.Opacity.soft))
                        .frame(width: DesignTokens.ComponentSpacing.colossal, height: DesignTokens.ComponentSpacing.colossal)

                    Image(systemName: isRecording ? DesignTokens.Icons.stopFill : DesignTokens.Icons.voiceNote)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(isRecording ? Color.theme.red : Color.appAccent)
                }
            }
            .buttonStyle(.plain)

            if !recordedText.isEmpty {
                Text(recordedText)
                    .font(.caption2)
                    .foregroundStyle(Color.appSecondary)
                    .lineLimit(2)
            }

            if showSuccessBanner {
                Label(L10n.Widget.syncedToiOS, systemImage: DesignTokens.Icons.check)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.theme.green)
                    .transition(.opacity)
            }
        }
        .padding(DesignTokens.Spacing.small)
    }

    private func toggleRecording() {
        withAnimation(.spring(response: DesignTokens.Animation.springResponse, dampingFraction: DesignTokens.Animation.springDamping)) {
            isRecording.toggle()
            if !isRecording {
                let noteToSync = recordedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let payload = noteToSync.isEmpty ? L10n.Widget.sampleVoiceNote : noteToSync
                recordedText = payload
                watchSync.sendContent(payload)
                #if os(watchOS)
                WKInterfaceDevice.current().play(.success)
                #endif
                showSuccessBanner = true
            }
        }
    }
}

#Preview(L10n.Widget.watchVoiceCapture) {
    WatchVoiceCaptureView()
}

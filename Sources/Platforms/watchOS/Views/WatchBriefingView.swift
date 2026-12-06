//
//  WatchBriefingView.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/06/02.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：构建 watchOS 端的每日知识语音简报播客界面。
//
#if os(watchOS)
import SwiftUI
import UFPCore
import AVFoundation
import UFPDesignSystem

/// 手表端语音简报收听界面
@MainActor
struct WatchBriefingView: View {
    @Environment(\.dismiss) private var dismiss
    @Inject private var watchSync: any WatchSyncProtocol // inject_exempt: ObservableObject 不适合 @Dependency
    
    @State private var isPlaying = false
    @State private var synthesizer = AVSpeechSynthesizer()
    @State private var delegate = SpeechDelegate()
    
    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.SystemSpacing.medium) {
                if watchSync.isBriefingLoading {
                    ProgressView(L10n.Watch.briefingSynthesizing)
                        .foregroundStyle(Color.theme.purple)
                } else if let briefing = watchSync.latestBriefing {
                    ScrollView {
                        Text(briefing)
                            .font(.body)
                            .padding()
                    }
                } else {
                    VStack(spacing: DesignTokens.SystemSpacing.element) {
                        Image(systemName: "headphones")
                            .font(.largeTitle)
                            .foregroundStyle(Color.theme.purple)
                        Text(L10n.Watch.briefingGetToday)
                            .font(.headline)
                        Button(L10n.Watch.briefingGenerateNow) {
                            watchSync.requestDailyBriefing()
                        }
                        .tint(Color.theme.purple)
                    }
                }
            }
            .navigationTitle(L10n.Watch.briefingAudioBriefing)
            .toolbar {
                if let briefing = watchSync.latestBriefing {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button(action: { togglePlayback(briefing: briefing) }) {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        }
                        .tint(Color.theme.purple)

                        Spacer()

                        Button(action: {
                            synthesizer.stopSpeaking(at: .immediate)
                            isPlaying = false
                        }) {
                            Image(systemName: "stop.fill")
                        }
                        .tint(Color.theme.red)
                    }
                }
            }
            .containerBackground(Color.theme.purple.gradient, for: .tabView)
        }
        .onAppear {
            setupAudioSession()
            synthesizer.delegate = delegate
            delegate.onFinish = {
                isPlaying = false
            }
        }
        .onDisappear {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func togglePlayback(briefing: String) {
        if isPlaying {
            synthesizer.pauseSpeaking(at: .word)
            isPlaying = false
        } else {
            if synthesizer.isPaused {
                synthesizer.continueSpeaking()
            } else {
                startSpeaking(text: briefing)
            }
            isPlaying = true
        }
    }
    
    private func setupAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            Logger.shared.error("AVAudioSession_Setup_Error", error: error)
        }
    }
    
    private func startSpeaking(text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = 0.5
        utterance.pitchMultiplier = 1.0
        synthesizer.speak(utterance)
    }
}

final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    var onFinish: (() -> Void)?
    
    /// speechSynthesizer回调
    /// /// - Parameter synthesizer: synthesizer
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            onFinish?()
        }
    }
}
#endif

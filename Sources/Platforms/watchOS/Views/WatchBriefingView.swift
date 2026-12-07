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
    
    private enum SpeechSpeed: Float, CaseIterable {
        case normal = 0.5
        case fast = 0.58
        case faster = 0.65

        var label: String {
            switch self {
            case .normal: return "1.0x"
            case .fast: return "1.25x"
            case .faster: return "1.5x"
            }
        }

        mutating func advance() {
            let all = Self.allCases
            if let idx = all.firstIndex(of: self) {
                self = all[(idx + 1) % all.count]
            }
        }
    }

    @State private var isPlaying = false
    @State private var speechSpeed: SpeechSpeed = .normal
    @State private var synthesizer = AVSpeechSynthesizer()
    @State private var delegate = SpeechDelegate()
    
    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.SystemSpacing.medium) {
                if watchSync.isBriefingLoading {
                    ProgressView(L10n.Watch.briefingSynthesizing)
                        .foregroundStyle(Color.appAccent)
                } else if let briefing = watchSync.latestBriefing {
                    ScrollView {
                        Text(briefing)
                            .font(.body)
                            .foregroundStyle(Color.appText)
                            .padding()
                    }
                } else {
                    VStack(spacing: DesignTokens.SystemSpacing.element) {
                        Image(systemName: "headphones")
                            .font(.largeTitle)
                            .foregroundStyle(Color.appAccent)
                        Text(L10n.Watch.briefingGetToday)
                            .font(.headline)
                        Button(L10n.Watch.briefingGenerateNow) {
                            watchSync.requestDailyBriefing()
                        }
                        .tint(Color.appAccent)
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
                        .tint(Color.appAccent)

                        Button(speechSpeed.label) {
                            speechSpeed.advance()
                        }
                        .font(.caption2.monospacedDigit())

                        Button(action: { watchSync.requestDailyBriefing() }) {
                            Image(systemName: DesignTokens.Icons.refresh)
                        }
                        .disabled(watchSync.isBriefingLoading)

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
            .containerBackground(Color.theme.black.gradient, for: .tabView)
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
        utterance.rate = speechSpeed.rawValue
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

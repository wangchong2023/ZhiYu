//
//  iOSSpeechService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 iOSSpeech 模块的核心业务逻辑服务。
//             Speech 框架相关方法拆分至 iOSSpeechService+Speech.swift 以降低宏密度。
//
#if !os(watchOS)
import Foundation
import UFPCore
#if canImport(Speech)
import Speech
#endif
import AVFoundation
import Combine
import Observation
import Dependencies

/// iOS 语音处理实现
@Observable
final class iOSSpeechService: NSObject, SpeechServiceProtocol {
    var isRecording = false
    var isTranscribing = false
    var transcribedText = ""
    var audioLevel: Float = 0
    var audioLevelHistory: [Float] = Array(repeating: 0, count: 20)
    var statusMessage: String = ""
    var supportedLanguages: [(code: String, name: String)] = []
    var selectedLanguage: String = "zh-CN"
    var hasPermission: Bool = false
    var recordings: [VoiceRecording] = []

#if canImport(Speech)
    internal var speechRecognizer: SFSpeechRecognizer?
    // iOS 27.0 installAudioTap 的 tapProvider 是 @Sendable 闭包，在后台音频线程执行。
    // SFSpeechAudioBufferRecognitionRequest.append 本身线程安全（Apple 文档）。
    // @Observable 的可变属性不能用 nonisolated，用 @ObservationIgnored + nonisolated(unsafe)。
    // @ObservationIgnored 排除观察追踪，nonisolated(unsafe) 允许跨 actor 访问。
    @ObservationIgnored
    nonisolated(unsafe) internal var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    internal var recognitionTask: SFSpeechRecognitionTask?
#endif
    internal var audioEngine: AVAudioEngine?
    internal var audioRecorder: AVAudioRecorder?
    internal var lastRecordingDuration: TimeInterval = 0
    /// 录音会话代际令牌：每次启停录音递增，阻断停录后延迟到达的识别回调污染状态文案
    internal var recordingGeneration: UInt64 = SpeechServiceConstants.initialGeneration
    var currentAudioFileURL: URL? {
        audioRecorder?.url
    }

    internal enum SpeechServiceConstants {
        static let initialGeneration: UInt64 = 0
        static let generationStep: UInt64 = 1
        static let audioHistoryCount: Int = 20
        static let recorderSampleRate: Int = 44_100
        static let recorderChannels: Int = 1
        static let fileNameDateFormat: String = "yyyyMMdd_HHmmss"
        static let uniqueSuffixLength: Int = 6
        static let recordingFilePrefix: String = "voice_"
        static let recordingFileExtension: String = ".m4a"
        static let audioBusIndex: AVAudioNodeBus = 0
    }

    override init() {
        super.init()
        loadSupportedLanguages()
        refreshPermissionStatus()
        loadRecordings()
    }

    // MARK: - 非 Speech 相关方法

    func startAudioRecorder() {
        let fm = FileManager.default
        let recordsDir = ApplicationStorageLocation.dataDirectory(
            named: StorageConstants.Subdirectory.importRecords,
            fileManager: fm
        )
        let ts = DateFormatterFactory.shared.string(from: Date(), format: SpeechServiceConstants.fileNameDateFormat)
        let uniqueSuffix = String(UUID().uuidString.prefix(SpeechServiceConstants.uniqueSuffixLength))
        let fileName = "\(SpeechServiceConstants.recordingFilePrefix)\(ts)_\(uniqueSuffix)\(SpeechServiceConstants.recordingFileExtension)"
        let fileURL = recordsDir.appendingPathComponent(fileName)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: SpeechServiceConstants.recorderSampleRate,
            AVNumberOfChannelsKey: SpeechServiceConstants.recorderChannels,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        audioRecorder = try? AVAudioRecorder(url: fileURL, settings: settings)
        audioRecorder?.record()
    }

    private enum AudioLevelConstants {
        static let rmsFloor: Float = 1e-8
        static let decibelScale: Float = 20
        static let decibelOffset: Float = 50
        static let minNormalizedLevel: Float = 0
        static let maxNormalizedLevel: Float = 1
    }

    // iOS 27.0 installAudioTap 的 tapProvider 是 @Sendable 闭包，需 nonisolated 访问。
    // 内部已用 DispatchQueue.main.async 包裹 @MainActor 属性访问。
    nonisolated func calculateAudioLevel(from buffer: AVAudioPCMBuffer) {
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0, let channelData = buffer.floatChannelData?[0] else {
            return
        }
        let channelDataArray = Array(UnsafeBufferPointer(start: channelData, count: frameLength))
        let meanSquare = channelDataArray.reduce(Float(0)) { $0 + $1 * $1 } / Float(frameLength)
        let rms = sqrt(max(meanSquare, AudioLevelConstants.minNormalizedLevel))
        let avgPower = AudioLevelConstants.decibelScale * log10(max(rms, AudioLevelConstants.rmsFloor))
        let rawLevel = (avgPower + AudioLevelConstants.decibelOffset) / AudioLevelConstants.decibelOffset
        let normalizedLevel = rawLevel.isFinite
            ? max(AudioLevelConstants.minNormalizedLevel, min(AudioLevelConstants.maxNormalizedLevel, rawLevel))
            : AudioLevelConstants.minNormalizedLevel

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.audioLevel = normalizedLevel
            if !self.audioLevelHistory.isEmpty {
                self.audioLevelHistory.removeFirst()
            }
            self.audioLevelHistory.append(normalizedLevel)
        }
    }

    @discardableResult
    func startAudioEngine(_ audioEngine: AVAudioEngine) -> Bool {
        audioEngine.prepare()
        do {
            try audioEngine.start()
            isRecording = true
            statusMessage = L10n.Voice.Speech.Status.recording
            return true
        } catch {
            audioEngine.inputNode.removeTap(onBus: SpeechServiceConstants.audioBusIndex)
            isRecording = false
            statusMessage = L10n.Voice.Speech.Status.audioError
            return false
        }
    }

    /// 停止Recording
    func stopRecording() {
        recordingGeneration &+= SpeechServiceConstants.generationStep
        audioEngine?.inputNode.removeTap(onBus: SpeechServiceConstants.audioBusIndex)
        audioEngine?.stop()
        audioEngine = nil
#if canImport(Speech)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
#endif
        lastRecordingDuration = audioRecorder?.currentTime ?? 0
        audioRecorder?.stop()
        audioRecorder = nil
        isRecording = false
        audioLevel = AudioLevelConstants.minNormalizedLevel
        audioLevelHistory = Array(repeating: AudioLevelConstants.minNormalizedLevel, count: SpeechServiceConstants.audioHistoryCount)
        statusMessage = transcribedText.isEmpty ? L10n.Voice.Speech.Status.ready : L10n.Voice.Speech.Status.complete
    }

    /// 保存Recording
    /// - Parameter title: title
    /// - Returns: 返回值
    func saveRecording(title: String) -> VoiceRecording {
        let recording = VoiceRecording(id: UUID(), title: title, text: transcribedText, language: selectedLanguage, duration: lastRecordingDuration, createdAt: Date())
        recordings.insert(recording, at: 0)
        saveRecordingsToDisk()
        return recording
    }

    /// 删除Recording
    /// - Parameter recording: recording
    func deleteRecording(_ recording: VoiceRecording) {
        recordings.removeAll { $0.id == recording.id }
        saveRecordingsToDisk()
    }

    /// 清除Transcription
    func clearTranscription() {
        transcribedText = ""
        statusMessage = L10n.Voice.Speech.Status.ready
    }

    // MARK: - 持久化

    private let recordingsKey = AppConstants.Keys.Storage.voiceRecordings
    @ObservationIgnored @Dependency(\.keyStore) private var keyStore: (any KeyStoreProtocol)?
    private func loadRecordings() {
        guard let keyStore = keyStore else { return }
        if let data = keyStore.data(forKey: recordingsKey), let decoded = try? JSONDecoder().decode([VoiceRecording].self, from: data) { recordings = decoded }
    }
    private func saveRecordingsToDisk() {
        guard let keyStore = keyStore else { return }
        if let data = try? JSONEncoder().encode(recordings) { keyStore.set(data, forKey: recordingsKey) }
    }

    /// 根据系统首选语言自动推导录音识别语言标识
    static func detectPreferredSpeechLanguage(from supported: [(code: String, name: String)] = []) -> String {
        let preferred = Locale.preferredLanguages.first ?? "en-US"
        if preferred.hasPrefix("zh-Hans") || preferred.hasPrefix("zh-CN") {
            return "zh-CN"
        }
        if preferred.hasPrefix("zh-Hant") || preferred.hasPrefix("zh-TW") {
            return "zh-TW"
        }
        if let match = supported.first(where: { preferred.hasPrefix($0.code) }) {
            return match.code
        }
        return "en-US"
    }

    // MARK: - no-op 回退（非 Speech 平台）

#if !canImport(Speech)
    func refreshPermissionStatus() {}
    func checkPermission() {}
    func loadSupportedLanguages() {
        selectedLanguage = Self.detectPreferredSpeechLanguage()
    }
    func startRecording() {
        statusMessage = L10n.Voice.Speech.Status.denied
    }
    func transcribeFile(url: URL) async throws -> String {
        return ""
    }
#endif
}
#endif

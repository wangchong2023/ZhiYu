//
//  iOSSpeechService+Speech.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：iOSSpeechService 的 Speech 框架相关扩展，降低主文件宏密度。
//

#if canImport(Speech)
@preconcurrency import Speech
import AVFoundation
import Foundation
import os
import UFPCore

/// 线程安全包装器，用于在 @Sendable 闭包中持有非 Sendable 的 iOSSpeechService 引用
private final class SpeechServiceBox: @unchecked Sendable {
    let value: iOSSpeechService
    init(_ value: iOSSpeechService) { self.value = value }
}

extension iOSSpeechService {

    /// 检查Permission
    /// - Note: 必须为 `nonisolated`。`iOSSpeechService` 是 `@Observable` 类（Swift 6.4 默认 `@MainActor` 隔离），
    ///   若本方法继承 `@MainActor`，则 `SFSpeechRecognizer.requestAuthorization` 的 `@Sendable` handler 闭包
    ///   也会继承 `@MainActor` 隔离；而该 handler 在后台线程执行，Swift 6.4 运行时会在闭包入口插入
    ///   `_swift_task_checkIsolatedSwift` 隔离检查，后台线程不在 MainActor → `dispatch_assert_queue_fail` 崩溃。
    ///   `nonisolated` 使 handler 闭包不继承隔离，内部通过 `Task { @MainActor in }` 显式调度到 MainActor。
    nonisolated func checkPermission() {
        let box = SpeechServiceBox(self)
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                box.value.updatePermissionStatus(status)
            }
        }
    }

    /// 初始化仅查询既有授权，不在服务注册阶段弹出系统权限窗口。
    func refreshPermissionStatus() {
        updatePermissionStatus(SFSpeechRecognizer.authorizationStatus())
    }

    private func updatePermissionStatus(_ status: SFSpeechRecognizerAuthorizationStatus) {
        hasPermission = status == .authorized
        switch status {
        case .authorized:
            statusMessage = L10n.Voice.Speech.Status.ready
        case .denied:
            statusMessage = L10n.Voice.Speech.Status.denied
        case .restricted:
            statusMessage = L10n.Voice.Speech.Status.restricted
        case .notDetermined:
            statusMessage = L10n.Voice.Speech.Status.notDetermined
        @unknown default:
            statusMessage = L10n.Voice.Speech.Status.unknown
        }
    }

    internal func loadSupportedLanguages() {
        let locales: [(String, String)] = [
            ("zh-CN", L10n.Voice.Speech.Lang.zhHans),
            ("zh-TW", L10n.Voice.Speech.Lang.zhHant),
            ("en-US", L10n.Voice.Speech.Lang.enUS),
            ("en-GB", L10n.Voice.Speech.Lang.enGB),
            ("ja-JP", L10n.Voice.Speech.Lang.jaJP),
            ("ko-KR", L10n.Voice.Speech.Lang.koKR),
            ("fr-FR", L10n.Voice.Speech.Lang.frFR),
            ("de-DE", L10n.Voice.Speech.Lang.deDE),
            ("es-ES", L10n.Voice.Speech.Lang.esES),
            ("pt-BR", L10n.Voice.Speech.Lang.ptBR)
        ]

        supportedLanguages = locales.filter { locale in
            SFSpeechRecognizer(locale: Locale(identifier: locale.0)) != nil
        }

        selectedLanguage = Self.detectPreferredSpeechLanguage(from: supportedLanguages)
    }

    /// 启动Recording（重入时先安全停止前序会话，音频引擎启动失败时不派发孤儿识别任务与录音器）
    func startRecording() {
        guard hasPermission else {
            statusMessage = L10n.Voice.Speech.Status.denied
            return
        }

        if isRecording || audioEngine != nil || audioRecorder != nil {
            stopRecording()
        }

        let locale = Locale(identifier: selectedLanguage)
        guard let recognizer = SFSpeechRecognizer(locale: locale) else {
            statusMessage = L10n.Voice.Speech.Status.localeNotSupported
            return
        }

        recordingGeneration &+= SpeechServiceConstants.generationStep
        speechRecognizer = recognizer
        let audioEngine = AVAudioEngine()
        self.audioEngine = audioEngine

        #if targetEnvironment(simulator)
        statusMessage = L10n.Voice.Speech.Status.simulatorNotSupported
        #else
        setupRecognitionRequest()
        guard recognitionRequest != nil else { return }

        setupAudioTap(inputNode: audioEngine.inputNode)
        guard startAudioEngine(audioEngine) else {
            recognitionRequest = nil
            self.audioEngine = nil
            return
        }
        startRecognitionTask(recognizer: recognizer)
        #endif

        // 并行录制原始音频到文件
        startAudioRecorder()
    }

    func setupRecognitionRequest() {
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        guard let request = recognitionRequest else { return }
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = false
    }

    internal func setupAudioTap(inputNode: AVAudioInputNode) {
        // iOS 27.0 废弃 installTap(onBus:bufferSize:format:block:)，改为 installAudioTap(throwing 版本)
        // 新 API 回调返回 AVReadOnlyAudioPCMBuffer，需用 AVAudioPCMBuffer(copying:) 转换给 SFSpeech
        do {
            try inputNode.installAudioTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] readOnlyBuffer, _ in
                let buffer = AVAudioPCMBuffer(copying: readOnlyBuffer)
                self?.recognitionRequest?.append(buffer)
                self?.calculateAudioLevel(from: buffer)
            }
        } catch {
            Logger.shared.warning("SpeechService_AudioTapInstallFailed: \(error.localizedDescription)")
        }
    }

    /// 启动识别任务
    /// - Note: 必须为 `nonisolated`，原因同 `checkPermission()`。`recognitionTask` 的 handler 在后台线程执行，
    ///   若本方法继承 `@MainActor`，handler 闭包入口的隔离检查会触发 `dispatch_assert_queue_fail` 崩溃。
    ///   `SFSpeechRecognitionResult` 不是 `Sendable`，不能跨 actor 传递；在 handler 内同步提取
    ///   `Sendable` 数据（`String`/`Bool`/`Error`），再传到 `Task { @MainActor in }`。
    nonisolated func startRecognitionTask(recognizer: SFSpeechRecognizer) {
        let box = SpeechServiceBox(self)
        let (request, capturedGeneration) = runOnMainSync {
            (box.value.recognitionRequest, box.value.recordingGeneration)
        }
        guard let request = request else { return }
        let task = recognizer.recognitionTask(with: request) { result, error in
            // 在后台线程同步提取 Sendable 数据，避免跨 actor 传递非 Sendable 的 result/error
            let transcribedText: String? = result?.bestTranscription.formattedString
            let isFinal: Bool = result?.isFinal ?? false
            let errorMessage: String? = error?.localizedDescription
            Task { @MainActor in
                let service = box.value
                guard service.recordingGeneration == capturedGeneration else { return }
                if let text = transcribedText {
                    service.transcribedText = text
                    if isFinal { service.stopRecording() }
                }
                if let message = errorMessage, service.recordingGeneration == capturedGeneration {
                    service.statusMessage = "\(L10n.Voice.Speech.Status.error): \(message)"
                    service.stopRecording()
                }
            }
        }
        runOnMainSync {
            if box.value.recordingGeneration == capturedGeneration {
                box.value.recognitionTask = task
            } else {
                task.cancel()
            }
        }
    }

    /// transcribeFile
    /// - Parameter url: url
    /// - Returns: 字符串
    func transcribeFile(url: URL) async throws -> String {
        isTranscribing = true
        defer { isTranscribing = false }
        let locale = Locale(identifier: selectedLanguage)
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { throw SpeechError.localeNotSupported }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        return try await withCheckedThrowingContinuation { continuation in
            // 原子一次性标志位：防御 Speech 框架在 isFinal 后再次回调尾随错误引发的 Continuation 双重 resume 崩溃
            let resumedLock = OSAllocatedUnfairLock(initialState: false)
            recognizer.recognitionTask(with: request) { result, error in
                let shouldResume = { () -> Bool in
                    resumedLock.withLock { resumed in
                        guard !resumed else { return false }
                        resumed = true
                        return true
                    }
                }
                if let error = error {
                    if shouldResume() {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                if let result = result, result.isFinal {
                    if shouldResume() {
                        continuation.resume(returning: result.bestTranscription.formattedString)
                    }
                }
            }
        }
    }
}
#endif

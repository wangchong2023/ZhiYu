//
//  iOSOCRService.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 平台适配层
//  核心职责：实现 iOSOCR 模块的核心业务逻辑服务。
//
#if canImport(Vision)
import Foundation
import os
import Vision

/// iOS/macOS OCR 处理实现
final class iOSOCRService: OCRServiceProtocol {

    private enum OCRConstants {
        static let recognitionLanguages: [String] = ["zh-Hans", "zh-Hant", "en-US", "ja", "ko"]
        static let maxTopCandidates: Int = 1
        static let minValidDimension: Int = 1
        static let lineSeparator: String = "\n"
    }

    /// 识别Text（支持结构化并发取消传播、零尺寸图像校验与后台队列执行防主线程 ANR 阻塞）
    /// - Returns: 字符串
    func recognizeText(from image: AppImage) async throws -> String {
        try Task.checkCancellation()
        guard let cgImage = image.appCGImage,
              cgImage.width >= OCRConstants.minValidDimension,
              cgImage.height >= OCRConstants.minValidDimension else {
            throw OCRError.invalidImage
        }

        return try await withCheckedThrowingContinuation { continuation in
            // 原子一次性守卫：防御 Vision completionHandler 与 handler.perform catch 双路径同时 resume 导致崩溃
            let resumedLock = OSAllocatedUnfairLock(initialState: false)
            let tryClaimResume: @Sendable () -> Bool = {
                resumedLock.withLock { resumed in
                    guard !resumed else { return false }
                    resumed = true
                    return true
                }
            }

            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { request, error in
                    if let error = error {
                        if tryClaimResume() { continuation.resume(throwing: error) }
                        return
                    }

                    guard let observations = request.results as? [VNRecognizedTextObservation] else {
                        if tryClaimResume() { continuation.resume(throwing: OCRError.noResults) }
                        return
                    }

                    let text = observations.compactMap { observation in
                        observation.topCandidates(OCRConstants.maxTopCandidates).first?.string
                    }.joined(separator: OCRConstants.lineSeparator)

                    if tryClaimResume() { continuation.resume(returning: text) }
                }

                // Support Chinese + English + Japanese + Korean
                request.recognitionLanguages = OCRConstants.recognitionLanguages
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    if tryClaimResume() { continuation.resume(throwing: error) }
                }
            }
        }
    }
}

// MARK: - OCR Error
enum OCRError: LocalizedError {
    case invalidImage
    case noResults
    case cameraUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage: return L10n.Ingest.OCR.Error.invalidImage
        case .noResults: return L10n.Ingest.OCR.Error.noResults
        case .cameraUnavailable: return L10n.Ingest.OCR.Error.cameraUnavailable
        }
    }
}
#endif

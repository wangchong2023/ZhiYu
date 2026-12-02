//
//  IOSWatchSyncAudioChunkTests.swift
//  ZhiYuTests
//
//  系统层级：[Platforms] 平台同步测试
//  核心职责：验证 iOSWatchSyncService 接收音频切片时针对总数为零、负数或索引越界等异常数据包的容错处理。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

#if os(iOS) && !os(watchOS)
@MainActor
final class IOSWatchSyncAudioChunkTests: XCTestCase {

    /// 验证 total=0 时不触发空合并并安全返回
    func testHandleReceivedAudioChunk_totalZero_returnsSafely() {
        let service = iOSWatchSyncService()
        service.handleReceivedAudioChunk(
            transferId: "test-zero",
            index: 0,
            total: 0,
            filename: "test.wav",
            data: Data([0x01])
        )
        XCTAssertNotEqual(service.lastReceivedText, "audio:test.wav:1", "total=0 时不应触发合并")
    }

    /// 验证 total 负数时不崩溃且安全返回
    func testHandleReceivedAudioChunk_totalNegative_returnsSafely() {
        let service = iOSWatchSyncService()
        service.handleReceivedAudioChunk(
            transferId: "test-negative",
            index: 0,
            total: -1,
            filename: "test.wav",
            data: Data([0x01])
        )
        XCTAssertNotEqual(service.lastReceivedText, "audio:test.wav:1", "total=-1 时不应触发合并")
    }

    /// 验证 index 越界时安全返回
    func testHandleReceivedAudioChunk_indexOutOfRange_returnsSafely() {
        let service = iOSWatchSyncService()
        service.handleReceivedAudioChunk(
            transferId: "test-out-of-range",
            index: 5,
            total: 3,
            filename: "test.wav",
            data: Data([0x01])
        )
        XCTAssertNotEqual(service.lastReceivedText, "audio:test.wav:1", "index 越界时不应触发合并")
    }

    /// 验证空 transferId 与超大 total（超过 1024 分片上限）被安全拒绝
    func testHandleReceivedAudioChunk_emptyTransferIdOrExcessiveTotal_returnsSafely() {
        let service = iOSWatchSyncService()
        service.handleReceivedAudioChunk(
            transferId: "   ",
            index: 0,
            total: 1,
            filename: "blank.wav",
            data: Data([0x01])
        )
        XCTAssertEqual(service.lastReceivedText, "", "空白 transferId 必须被拒绝")

        service.handleReceivedAudioChunk(
            transferId: "excessive-total",
            index: 0,
            total: 100_000,
            filename: "huge.wav",
            data: Data([0x01])
        )
        XCTAssertEqual(service.lastReceivedText, "", "超过最大分片数上限的 total 必须被拒绝")
    }

    /// 验证 WidgetRepository.fetchRecentPages 传入负数 limit 时安全返回空数组而不崩溃
    func testWidgetRepository_fetchRecentPagesWithNegativeLimit_returnsEmpty() async {
        let pages = await WidgetRepository.fetchRecentPages(limit: -5)
        XCTAssertTrue(pages.isEmpty, "负数 limit 必须安全返回空数组而非触发 prefix 崩溃")
    }

    // MARK: - 缺陷 #254 回归：音频文件名路径穿越清洗与 4MB 总字节预算拦截

    func testSanitizedAudioFilename_stripsTraversalAndControlChars() {
        XCTAssertEqual(iOSWatchSyncService.sanitizedAudioFilename("../../evil\0.m4a"), "evil_.m4a")
        XCTAssertEqual(iOSWatchSyncService.sanitizedAudioFilename("..."), "watch_audio.m4a")
        XCTAssertEqual(iOSWatchSyncService.sanitizedAudioFilename("voice_note.m4a"), "voice_note.m4a")
    }

    func testHandleReceivedAudioChunk_exceedingByteBudget_rejectedWithoutMerge() {
        let service = iOSWatchSyncService()
        let oversizedChunk = Data(repeating: 0xAA, count: 5 * 1024 * 1024)
        service.handleReceivedAudioChunk(
            transferId: "oversized-budget",
            index: 0,
            total: 1,
            filename: "../bomb.m4a",
            data: oversizedChunk
        )
        XCTAssertEqual(service.lastReceivedText, "", "超出 4MB 组装预算的分片必须被拒绝不得合并")
    }

    // MARK: - 缺陷 #293 回归：分片 total 一致性校验与空合并音频拦截

    /// 同一 transferId 后续分片声明不一致的 total 时，必须拒绝提前截断拼接并清理缓存
    func testHandleReceivedAudioChunk_mismatchedTotal_abortsWithoutPrematureMerge() {
        let service = iOSWatchSyncService()
        let transferId = "mismatch-total-\(UUID().uuidString)"
        service.handleReceivedAudioChunk(
            transferId: transferId,
            index: 0,
            total: 3,
            filename: "note.m4a",
            data: Data([0x01, 0x02])
        )
        service.handleReceivedAudioChunk(
            transferId: transferId,
            index: 1,
            total: 3,
            filename: "note.m4a",
            data: Data([0x03, 0x04])
        )
        // 恶意或异常包将 total 篡改为 2，企图触发提前截断合并
        service.handleReceivedAudioChunk(
            transferId: transferId,
            index: 1,
            total: 2,
            filename: "note.m4a",
            data: Data([0x05])
        )

        XCTAssertEqual(service.lastReceivedText, "", "total 不一致的分片必须被拒绝，不得提前截断合并")
    }

    /// 合并后为空字节的音频载荷不得触发通知广播或更新 lastReceivedText
    func testHandleReceivedAudioChunk_emptyMergedPayload_rejectedWithoutBroadcast() {
        final class NotificationFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var _received = false
            var received: Bool {
                get { lock.withLock { _received } }
                set { lock.withLock { _received = newValue } }
            }
        }

        let service = iOSWatchSyncService()
        let flag = NotificationFlag()
        let token = NotificationCenter.default.addObserver(
            forName: .didReceiveWatchAudio,
            object: nil,
            queue: .main
        ) { _ in
            flag.received = true
        }
        defer { NotificationCenter.default.removeObserver(token) }

        service.handleReceivedAudioChunk(
            transferId: "empty-audio-\(UUID().uuidString)",
            index: 0,
            total: 1,
            filename: "empty.m4a",
            data: Data()
        )

        XCTAssertEqual(service.lastReceivedText, "", "空音频载荷不得更新 lastReceivedText")
        XCTAssertFalse(flag.received, "空音频载荷不得广播 didReceiveWatchAudio 通知")
    }
}
#endif

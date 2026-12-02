//
//  StoreKitServiceTests.swift
//  ZhiYuTests
//
//  Created by Antigravity on 2026/08/09.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L3] 表现层测试
//  核心职责：验证 StoreKitService 的生命周期管理与状态属性逻辑。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class StoreKitServiceTests: XCTestCase {

    /// 被测服务（使用单例，因 init 为 private）
    private var service: StoreKitService { StoreKitService.shared }

    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
    }

    override func tearDown() async throws {
        // 停止监听避免影响后续测试
        service.stopListening()
        service.isRestoring = false
        service.restoreMessage = nil
        try? await Task.sleep(nanoseconds: 50_000_000)
        DatabaseManager.shared.reset()
        ServiceContainer.shared.reset()
        try await super.tearDown()
    }

    // MARK: - 初始状态

    /// 验证 isRestoring 初始为 false
    func testIsRestoringInitialFalse() {
        XCTAssertFalse(service.isRestoring, "isRestoring 初始应为 false")
    }

    /// 验证 restoreMessage 初始为 nil
    func testRestoreMessageInitialNil() {
        XCTAssertNil(service.restoreMessage, "restoreMessage 初始应为 nil")
    }

    // MARK: - startListening / stopListening

    /// 验证 startListening 不崩溃且可重复调用
    func testStartListeningIdempotent() {
        service.startListening()
        service.startListening()
        // 重复调用不应崩溃（取消上一个 Task 重新注册）
        XCTAssertNotNil(service)
    }

    /// 验证 stopListening 不崩溃
    func testStopListeningNoCrash() {
        service.startListening()
        service.stopListening()
        // 再次 stop 也不应崩溃
        service.stopListening()
        XCTAssertNotNil(service)
    }

    // MARK: - restorePurchases
    // 注：restorePurchases 调用 StoreKit.AppStore.sync()，在模拟器无沙盒账号时会挂起超时。
    // 此测试在 CI 模拟器环境不可靠，跳过。真实环境验证依赖沙盒账号配置。

    // MARK: - PaymentRetryQueue 边界防护（缺陷 #178）

    func testPaymentRetryQueueGuardsNegativeAttemptAndBlankEnqueue() async {
        let queue = PaymentRetryQueue.shared
        await queue.cancelAllPending()

        // 1. 负数 attemptCount 不得触发数组负索引越界崩溃，钳位至首档退避
        let negDelay = await queue.backoffDelay(for: -5)
        let firstDelay = await queue.backoffDelay(for: 0)
        XCTAssertEqual(negDelay, firstDelay, "负数 attemptCount 应安全钳位至 0 档退避")

        // 2. 空交易 ID / 空商品 ID / 空凭证必须被拒绝入队
        await queue.enqueue(productId: "pro.monthly", receiptData: "receipt", transactionId: "   ")
        await queue.enqueue(productId: "", receiptData: "receipt", transactionId: "tx-1")
        await queue.enqueue(productId: "pro.monthly", receiptData: " ", transactionId: "tx-2")
        let count = await queue.pendingCount
        XCTAssertEqual(count, 0, "空交易或空凭证记录不得入队")

        await queue.cancelAllPending()
    }

    /// 验证重复 transactionId 的持久化 JSON 解码不崩溃，且保留更高 attemptCount（缺陷 #257）
    func testPaymentRetryQueueDecodePersistedDeduplicatesDuplicateTransactionIDs() throws {
        let json = """
        [
          {"productId":"pro.monthly","receiptData":"r1","transactionId":"tx-dup","orderNo":null,"attemptCount":1,"lastAttemptAt":null},
          {"productId":"pro.monthly","receiptData":"r2","transactionId":"tx-dup","orderNo":"ord-2","attemptCount":3,"lastAttemptAt":null},
          {"productId":"pro.yearly","receiptData":"r3","transactionId":"tx-unique","orderNo":null,"attemptCount":0,"lastAttemptAt":null}
        ]
        """
        let decoded = PaymentRetryQueue.decodePersistedItems(from: Data(json.utf8))
        XCTAssertEqual(decoded.count, 2, "重复 transactionId 应安全合并而非触发 Dictionary 崩溃")
        XCTAssertEqual(decoded["tx-dup"]?.attemptCount, 3, "重复条目合并应保留较大的 attemptCount 进度")
        XCTAssertEqual(decoded["tx-unique"]?.attemptCount, 0)
    }

    /// 验证重复入队同一交易 ID 不会产生重复项且幂等保留状态（缺陷 #257）
    func testPaymentRetryQueueReEnqueueIsIdempotent() async {
        let queue = PaymentRetryQueue.shared
        await queue.cancelAllPending()

        await queue.enqueue(productId: "pro.monthly", receiptData: "receipt-v1", transactionId: "tx-idem", orderNo: "ord-1")
        await queue.enqueue(productId: "pro.monthly", receiptData: "receipt-v2", transactionId: "tx-idem", orderNo: nil)

        let count = await queue.pendingCount
        let attempts = await queue.attemptCount(for: "tx-idem")
        XCTAssertEqual(count, 1, "同一交易重复入队应幂等去重")
        XCTAssertEqual(attempts, 0)

        await queue.cancelAllPending()
    }

    // MARK: - AuthSession.logout 清空支付重试队列（缺陷 #183）

    func testAuthSessionLogoutClearsPaymentRetryQueue() async {
        let queue = PaymentRetryQueue.shared
        await queue.cancelAllPending()
        await queue.enqueue(productId: "pro.monthly", receiptData: "base64_receipt", transactionId: "tx_logout_guard")
        let beforeCount = await queue.pendingCount
        XCTAssertEqual(beforeCount, 1)

        AuthSession.shared.logout()
        try? await Task.sleep(for: .milliseconds(80))

        let afterCount = await queue.pendingCount
        XCTAssertEqual(afterCount, 0, "登出时必须清空待重试支付队列，防止跨账号错绑订阅权益")
    }

    // MARK: - ModelReceiptStore 路径穿越防护（缺陷 #181）

    func testModelReceiptStoreBlocksPathTraversalModelIDs() {
        let store = ModelReceiptStore.shared
        let maliciousIDs = ["", " ", ".", "..", "../secret", "dir/sub", "dir\\sub", "bad\nid"]
        for badID in maliciousIDs {
            XCTAssertNil(store.safeReceiptURL(for: badID), "非法 modelId 应被拦截: \(badID)")
        }
        XCTAssertNotNil(store.safeReceiptURL(for: "gemma-4-e2b-it"))
    }

    // MARK: - StoreKitService 交易分类与恢复购买防重入（缺陷 #258）

    /// 验证未知商品即便已吊销或已过期也绝不判定为降级，防止无关内购误剥夺 Pro 权益
    func testClassifyTransaction_UnknownProductNeverTriggersDowngrade() {
        let now = Date()
        let past = now.addingTimeInterval(-3600)
        let future = now.addingTimeInterval(3600)

        XCTAssertEqual(
            StoreKitService.classifyTransaction(
                productId: "com.other.legacy.item",
                revocationDate: past,
                expirationDate: past,
                now: now
            ),
            .unknownProduct,
            "未知商品的吊销/过期交易必须返回 .unknownProduct，不得触发 Pro 降级"
        )

        let proId = AppConstants.Subscription.monthlyProductId
        XCTAssertEqual(
            StoreKitService.classifyTransaction(productId: proId, revocationDate: past, expirationDate: future, now: now),
            .revoked
        )
        XCTAssertEqual(
            StoreKitService.classifyTransaction(productId: proId, revocationDate: nil, expirationDate: past, now: now),
            .expired
        )
        XCTAssertEqual(
            StoreKitService.classifyTransaction(productId: proId, revocationDate: nil, expirationDate: future, now: now),
            .validPro
        )
    }

    /// 验证 restorePurchases 在进行中时防重入，立即返回 false 且不破坏进行态
    func testRestorePurchases_ReentryGuardReturnsFalseWhileRestoring() async {
        service.isRestoring = true
        let result = await service.restorePurchases()
        XCTAssertFalse(result, "恢复购买进行中再次调用必须被防重入拦截")
        XCTAssertTrue(service.isRestoring, "被拦截的重入调用不得误重置 isRestoring 状态")
    }

    // MARK: - 缺陷 #375 回归：PaymentRetryQueue.decodePersistedItems 过滤空白脏数据与已达上限条目

    func testPaymentRetryQueueDecodePersistedItems_filtersBlankAndExhaustedEntries() throws {
        let items: [PaymentRetryQueue.PendingVerify] = [
            .init(productId: "pro.monthly", receiptData: "rcpt1", transactionId: "tx_valid", orderNo: nil, attemptCount: 1, lastAttemptAt: nil),
            .init(productId: "pro.monthly", receiptData: "rcpt1", transactionId: "tx_valid", orderNo: nil, attemptCount: 3, lastAttemptAt: nil),
            .init(productId: "pro.monthly", receiptData: "rcpt2", transactionId: "tx_exhausted", orderNo: nil, attemptCount: 5, lastAttemptAt: nil),
            .init(productId: "   ", receiptData: "rcpt3", transactionId: "tx_blank_product", orderNo: nil, attemptCount: 0, lastAttemptAt: nil)
        ]
        let data = try JSONEncoder().encode(items)
        let decoded = PaymentRetryQueue.decodePersistedItems(from: data)

        XCTAssertEqual(decoded.count, 1, "已达最大重试次数与空白脏条目必须被过滤，同 ID 合并")
        XCTAssertEqual(decoded["tx_valid"]?.attemptCount, 3, "同交易重复记录应保留更高 attemptCount")
    }
}

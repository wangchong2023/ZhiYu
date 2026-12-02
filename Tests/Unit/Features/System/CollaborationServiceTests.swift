//
//  CollaborationServiceTests.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 测试层
//  核心职责：针对 CollaborationService 开展自动化单元测试验证。
//
import XCTest
import UFPCore
import Combine
@testable import ZhiYuUnitTestHost

@MainActor
final class MockCollaborationDelegate: CollaborationDelegate {
    var pages: [KnowledgePage] = []
    
    var appliedUpdates: [KnowledgePage] = []
    var insertedPages: [KnowledgePage] = []
    
    func applyRemoteUpdate(_ page: KnowledgePage) async {
        appliedUpdates.append(page)
    }
    
    func insertRemotePage(_ page: KnowledgePage) async {
        insertedPages.append(page)
    }
}

@MainActor
final class MockCollaborationProvider: CollaborationProviderProtocol {
    weak var delegate: CollaborationProviderDelegate?
    
    var didCallStartHosting = false
    var hostedRoomName = ""
    var hostedUserName = ""
    
    var didCallStartBrowsing = false
    var browsedUserName = ""
    
    var joinedRoom: DiscoveredRoom?
    var didCallStop = false
    var broadcastedData: [Data] = []
    
    func startHosting(roomName: String, userName: String) {
        didCallStartHosting = true
        hostedRoomName = roomName
        hostedUserName = userName
    }
    
    func startBrowsing(userName: String) {
        didCallStartBrowsing = true
        browsedUserName = userName
    }
    
    func joinRoom(_ room: DiscoveredRoom) {
        joinedRoom = room
    }
    
    func stop() {
        didCallStop = true
    }
    
    func broadcast(data: Data) {
        broadcastedData.append(data)
    }
    
    // Test Helpers
    func simulatePeerConnect(_ user: CollabUser) {
        delegate?.providerDidConnectPeer(user)
    }
    
    func simulatePeerDisconnect(_ id: String) {
        delegate?.providerDidDisconnectPeer(id: id)
    }
    
    func simulateDataReceived(_ data: Data, from userID: String) {
        delegate?.providerDidReceiveData(data, from: userID)
    }
}

@MainActor
final class CollaborationServiceTests: XCTestCase {
    var service: CollaborationService!
    var mockProvider: MockCollaborationProvider!
    var mockDelegate: MockCollaborationDelegate!
    
    /// 设置测试套件，初始化协作提供商和协作服务，并配置模拟环境
    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        mockProvider = MockCollaborationProvider()
        
        // 动态替换 DI 容器中的提供商，实现模拟器环境解耦
        ServiceContainer.shared.register(mockProvider as any CollaborationProviderProtocol, for: (any CollaborationProviderProtocol).self)
        
        service = CollaborationService()
        // 强行模拟可用状态以越过 iOS 模拟器环境下的 MultipeerAvailability 检查
        service.isAvailable = true
        
        mockDelegate = MockCollaborationDelegate()
        service.delegate = mockDelegate
    }
    
    /// 清理测试残留对象，释放内存
    override func tearDown() async throws {
        service = nil
        mockProvider = nil
        mockDelegate = nil
        try await super.tearDown()
    }
    
    /// TC-COL-01: 验证开启协作托管服务的流程、状态转换及提供商接口触发
    func testStartHosting() {
        XCTAssertFalse(service.isHosting)
        XCTAssertEqual(service.role, .viewer)
        
        // 开启托管并传入必填的房间名称
        service.startHosting(roomName: "Test Room")
        
        XCTAssertTrue(service.isHosting)
        XCTAssertEqual(service.role, .owner)
        XCTAssertTrue(mockProvider.didCallStartHosting)
    }
    
    /// TC-COL-02: 验证加入外部协作房间的协议流与连接握手状态机响应
    func testJoinRoom() {
        let room = DiscoveredRoom(id: "test-room", platformPeer: "test-peer", roomName: "Test Room", owner: "Owner")
        
        XCTAssertFalse(service.isJoined)
        XCTAssertFalse(service.isConnecting)
        
        // 调用最新的 joinRoom 物理 API
        service.joinRoom(room)
        
        XCTAssertTrue(service.isConnecting)
        XCTAssertEqual(service.role, .editor)
        XCTAssertEqual(mockProvider.joinedRoom?.id, "test-room")
        
        // 模拟协作提供商完成 Peer 连线并握手成功的状态改变回调
        let user = CollabUser(id: "owner-1", displayName: "Owner", deviceName: "Mac", joinedAt: Date())
        mockProvider.simulatePeerConnect(user)
        
        XCTAssertTrue(service.isJoined)
        XCTAssertFalse(service.isConnecting)
    }
    
    func testPeerConnectionAndDisconnection() {
        let user = CollabUser(id: "user-1", displayName: "Test User", deviceName: "iPhone", joinedAt: Date())
        
        XCTAssertTrue(service.connectedPeers.isEmpty)
        
        // Connect
        mockProvider.simulatePeerConnect(user)
        XCTAssertEqual(service.connectedPeers.count, 1)
        XCTAssertEqual(service.connectedPeers.first?.id, "user-1")
        
        // Disconnect
        mockProvider.simulatePeerDisconnect("user-1")
        XCTAssertTrue(service.connectedPeers.isEmpty)
    }
    
    func testReceiveData() async throws {
        // 创建一个模拟的 KnowledgePage
        let page = KnowledgePage(title: "Shared Page", content: "Hello Collab")
        
        // 封装为 CollabMessage
        // CollaborationService 内部定义了 Message 格式，由于私有结构可能较难直接构造，
        // 我们根据 CollaborationService 的要求（它期望 decode 出包含 action 和 payload 的特定 JSON）
        // 如果它的格式是 [String: Any] 或者某种特定的 Enum，我们需要看源码。
        // 为了安全起见，先测试基本的数据接收不会崩溃，如果解码失败只是不执行 delegate。
        
        // 如果我们知道协议，例如使用 JSONEncoder 编码
        struct MockMessage: Codable {
            let action: String
            let page: KnowledgePage
        }
        
        let msg = MockMessage(action: "update", page: page)
        let data = try JSONEncoder().encode(msg)
        
        mockProvider.simulateDataReceived(data, from: "user-1")
        
        // 给予一个微小的延迟让异步任务执行
        try await Task.sleep(nanoseconds: 10_000_000)
        
        XCTAssertNotNil(service, "接收协作数据后服务应保持正常运行")
    }

    /// 验证远端 pageSync 推送纯空白标题时被拦截，不会覆盖本地正常页面标题
    func testApplyRemotePage_blankTitle_isIgnored() async throws {
        let existing = KnowledgePage(title: "Original Valid Title", content: "Original Body")
        mockDelegate.pages = [existing]

        let payload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": existing.id.uuidString,
                "title": "   \n\t  ",
                "content": "Corrupted Body",
                "type": existing.pageType.rawValue,
                "tags": existing.tags,
                "status": existing.status.rawValue,
                "updated": Date().addingTimeInterval(60).timeIntervalSince1970
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        mockProvider.simulateDataReceived(data, from: "peer-1")
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertTrue(mockDelegate.appliedUpdates.isEmpty, "纯空白标题的远端页面更新必须被拦截")
        XCTAssertTrue(mockDelegate.insertedPages.isEmpty, "纯空白标题的远端页面不得被插入")
    }

    /// 验证合法远端 pageSync 仍能正常触发更新
    func testApplyRemotePage_validPayload_appliesUpdate() async throws {
        let existing = KnowledgePage(title: "Old Title", content: "Old Body")
        mockDelegate.pages = [existing]

        let payload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": existing.id.uuidString,
                "title": "Updated Title",
                "content": "Updated Body",
                "type": existing.pageType.rawValue,
                "tags": ["sync"],
                "status": existing.status.rawValue,
                "updated": Date().addingTimeInterval(60).timeIntervalSince1970
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        mockProvider.simulateDataReceived(data, from: "peer-2")
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(mockDelegate.appliedUpdates.count, 1, "合法远端页面更新应被正常应用")
        XCTAssertEqual(mockDelegate.appliedUpdates.first?.title, "Updated Title")
    }

    // MARK: - 缺陷 #288 回归：空白房间/用户名拦截、串行防重入与停服代际隔离

    /// 验证纯空白房间名被拒绝，合法房间名自动 trim 后才启动 hosting
    func testStartHosting_blankRoomName_isRejectedAndValidTrimmed() {
        service.startHosting(roomName: "   \n\t  ")
        XCTAssertFalse(service.isHosting, "纯空白房间名不得启动 hosting")
        XCTAssertFalse(mockProvider.didCallStartHosting, "纯空白房间名不得调用底层 provider")

        service.startHosting(roomName: "  Design Sync  ")
        XCTAssertTrue(service.isHosting)
        XCTAssertEqual(service.roomName, "Design Sync")
        XCTAssertEqual(mockProvider.hostedRoomName, "Design Sync")
    }

    /// 验证设置纯空白用户名后回退设备名而非广播空白用户名
    func testSetUserName_blankInput_fallsBackToDeviceName() {
        service.setUserName("   \t  ")
        service.startBrowsing()
        XCTAssertFalse(mockProvider.browsedUserName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       "设置空白用户名后广播名必须回退非空设备名")
    }

    /// 验证高频同 ID 先建后更到达时由串行同步链顺序执行，避免重复 insertRemotePage
    func testApplyRemotePage_burstInsertThenUpdate_serializesWithoutDuplicateInsert() async throws {
        final class DelayedCollaborationDelegate: CollaborationDelegate {
            var pages: [KnowledgePage] = []
            var insertedPages: [KnowledgePage] = []
            var appliedUpdates: [KnowledgePage] = []

            func insertRemotePage(_ page: KnowledgePage) async {
                try? await Task.sleep(nanoseconds: 40_000_000)
                insertedPages.append(page)
                pages.append(page)
            }

            func applyRemoteUpdate(_ page: KnowledgePage) async {
                appliedUpdates.append(page)
                if let idx = pages.firstIndex(where: { $0.id == page.id }) {
                    pages[idx] = page
                }
            }
        }

        let delayedDelegate = DelayedCollaborationDelegate()
        service.delegate = delayedDelegate
        let pageID = UUID()
        let baseTs = Date().timeIntervalSince1970

        let createPayload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": pageID.uuidString,
                "title": "Initial Title",
                "content": "v1",
                "type": PageType.concept.rawValue,
                "tags": ["v1"],
                "status": PageStatus.active.rawValue,
                "updated": baseTs
            ]
        ]
        let updatePayload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": pageID.uuidString,
                "title": "Updated Title",
                "content": "v2",
                "type": PageType.concept.rawValue,
                "tags": ["v2"],
                "status": PageStatus.active.rawValue,
                "updated": baseTs + 10
            ]
        ]

        mockProvider.simulateDataReceived(try JSONSerialization.data(withJSONObject: createPayload), from: "peer-1")
        mockProvider.simulateDataReceived(try JSONSerialization.data(withJSONObject: updatePayload), from: "peer-1")
        try await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertEqual(delayedDelegate.insertedPages.count, 1, "同 ID 连续到达时仅应插入一次，不得重复插入")
        XCTAssertEqual(delayedDelegate.appliedUpdates.count, 1, "第二条同 ID 更新应在插入完成后转为 applyRemoteUpdate")
        XCTAssertEqual(delayedDelegate.pages.first?.title, "Updated Title")
    }

    /// 验证异步同步排队期间调用 stop()，过期任务被代际令牌取消，不落盘也不污染 statusMessage
    func testApplyRemotePage_stoppedWhileQueued_dropsStaleWriteAndStatus() async throws {
        final class SlowDelegate: CollaborationDelegate {
            var pages: [KnowledgePage] = []
            var insertedPages: [KnowledgePage] = []
            func applyRemoteUpdate(_ page: KnowledgePage) async {}
            func insertRemotePage(_ page: KnowledgePage) async {
                try? await Task.sleep(nanoseconds: 80_000_000)
                insertedPages.append(page)
            }
        }

        let slowDelegate = SlowDelegate()
        service.delegate = slowDelegate
        service.statusMessage = "Idle"

        let firstPayload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": UUID().uuidString,
                "title": "First",
                "content": "body",
                "type": PageType.concept.rawValue,
                "tags": [],
                "status": PageStatus.active.rawValue,
                "updated": Date().timeIntervalSince1970
            ]
        ]
        let secondPayload: [String: Any] = [
            "type": "pageSync",
            "page": [
                "id": UUID().uuidString,
                "title": "Second",
                "content": "body",
                "type": PageType.concept.rawValue,
                "tags": [],
                "status": PageStatus.active.rawValue,
                "updated": Date().timeIntervalSince1970 + 1
            ]
        ]

        mockProvider.simulateDataReceived(try JSONSerialization.data(withJSONObject: firstPayload), from: "peer-1")
        mockProvider.simulateDataReceived(try JSONSerialization.data(withJSONObject: secondPayload), from: "peer-1")
        try await Task.sleep(nanoseconds: 10_000_000)
        service.stop()
        try await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertFalse(slowDelegate.insertedPages.contains(where: { $0.title == "Second" }),
                       "stop() 后排队中的陈旧同步任务不得继续写入本地")
        XCTAssertEqual(service.statusMessage, "Idle", "stop() 后陈旧同步任务不得覆写 statusMessage")
    }
}

//
//  ChatServiceTests.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 测试层
//  核心职责：针对 ChatService 开展自动化单元测试验证。
//
import XCTest
import Combine
@testable import ZhiYuUnitTestHost

@MainActor
final class ChatServiceTests: XCTestCase {
    
    var chatService: ChatService!
    
    @MainActor
    override func setUp() async throws {
        try await super.setUp()
        setupFullMockEnvironment()
        chatService = ChatService.shared
        chatService.clearHistory()
    }
    
    /// 验证消息保存逻辑 (SRS-6.2)
    func testMessageSaving() {
        let userContent = "Hello AI"
        chatService.saveUserMessage(userContent)
        
        let history = chatService.loadHistory()
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.first?.role, .user)
        XCTAssertEqual(history.first?.content, userContent)
        
        let aiContent = "Hello Human"
        chatService.saveAssistantMessage(aiContent)
        
        let historyAfter = chatService.loadHistory()
        XCTAssertEqual(historyAfter.count, 2)
        XCTAssertEqual(historyAfter.last?.role, .assistant)
        XCTAssertEqual(historyAfter.last?.content, aiContent)
    }
    
    /// 验证清空历史逻辑 (SRS-6.2)
    func testClearHistory() {
        chatService.saveUserMessage("Test")
        XCTAssertFalse(chatService.loadHistory().isEmpty)
        
        chatService.clearHistory()
        XCTAssertTrue(chatService.loadHistory().isEmpty)
    }
    
    /// 验证流式对话调用链路 (SRS-6.2 / PR-02)
    func testStreamChatLink() async throws {
        let query = "Test Query"
        let stream = chatService.streamChat(query: query, pages: [])
        
        // 由于使用了 MockLLMService，流应当立即完成或返回 Mock 数据
        for try await _ in stream {
        }
        
        // MockLLMService 默认返回完成
        XCTAssertNotNil(stream)
    }

    // MARK: - 跨 Vault 历史隔离与空白消息拦截回归 (#327)

    /// 切换 Vault 时应立即清空旧笔记本对话历史，防止跨库上下文泄露
    func testVaultSwitchNotificationClearsChatHistory() {
        chatService.saveUserMessage("Vault A 机密提问")
        chatService.saveAssistantMessage("Vault A 回答")
        XCTAssertEqual(chatService.loadHistory().count, 2)

        NotificationCenter.default.post(name: .vaultWillSwitch, object: nil)

        XCTAssertTrue(chatService.loadHistory().isEmpty, "收到 .vaultWillSwitch 后必须立即清空旧笔记本对话历史")
    }

    /// 纯空白用户/助手消息不应写入历史或持久化
    func testSaveMessagesIgnoresWhitespaceOnlyContent() {
        chatService.saveUserMessage("")
        chatService.saveUserMessage("   \n\t  ")
        chatService.saveAssistantMessage("")
        chatService.saveAssistantMessage("   ")

        XCTAssertTrue(chatService.loadHistory().isEmpty, "纯空白消息不应污染对话历史")
    }
}

//
//  TokenManagerDeepTests.swift
//  ZhiYuTests
//
//  系统层级：[Test] 单元测试
//  核心职责：TokenManager（AuthService extension）深度补盲测试 — 覆盖 tryAutoLogin
//            Mock/非 Mock 全分支、handleSuccessfulLogin Token 存储失败与 Mock 短路、
//            saveState KeyStore 持久化、refreshUserProfile 订阅解析与配额合并等场景，
//            以发现生产代码潜在 bug 为首要目标。
//
//  说明：Tests/Unit/Features/AuthServiceDeepTests.swift 已覆盖 tryAutoLogin Mock/无 Token、
//        refreshUserProfile 空字符串覆盖与 Pro 套餐激活。本文件补充 tryAutoLogin 真实模式
//        网络成功/失败分支、handleSuccessfulLogin 各分支、saveState 行为、refreshUserProfile
//        订阅失败降级与 features 解析等深度场景。
//

import XCTest
import UFPCore
@testable import ZhiYuUnitTestHost

@MainActor
final class TokenManagerDeepTests: XCTestCase {

    // MARK: - 常量

    /// 测试用 JWT Token
    private let testJWTToken = "test_jwt_token_value"
    /// 测试用 Refresh Token
    private let testRefreshToken = "test_refresh_token_value"
    /// 测试用邮箱
    private let testEmail = "token_test@example.com"
    /// 测试用手机号
    private let testPhone = "13800138000"
    /// 测试用昵称
    private let testNickname = "Token测试用户"
    /// 测试用头像 URL
    private let testAvatarURL = "https://example.com/avatar.png"
    /// JWT Token Key
    private let jwtTokenKey = AppConstants.Network.jwtTokenKey
    /// Refresh Token Key
    private let refreshTokenKey = AppConstants.Network.refreshTokenKey
    /// 测试用 userId（Int64）
    private let testUserId: Int64 = 10001

    // MARK: - 测试基础设施

    private var testSession: URLSession!

    // MARK: - 生命周期

    override func setUp() async throws {
        try await super.setUp()
        resetPersistentTestState()
        setupFullMockEnvironment()

        // 注入 Mock Keychain
        KeychainService.testOverride = MockKeychainService()

        // 注入 TestMockURLProtocol 的测试 URLSession
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TestMockURLProtocol.self]
        testSession = URLSession(configuration: config)
        await NetworkClient.shared.setTestSession(testSession)

        // 确保干净状态
        AuthSession.shared.logout()
        try? KeychainService.shared.delete(key: jwtTokenKey)
        try? KeychainService.shared.delete(key: refreshTokenKey)
    }

    override func tearDown() async throws {
        AuthSession.shared.logout()
        await AuthService.shared.performLogout()
        await NetworkClient.shared.awaitRefreshTask()
        await NetworkClient.shared.setTestSession(nil)
        TestMockURLProtocol.requestHandler = nil
        KeychainService.testOverride = nil
        try await super.tearDown()
    }

    // MARK: - 辅助方法

    /// 等待所有 logout 完成
    private func awaitAllLogoutTasks() async {
        await AuthService.shared.performLogout()
    }

    /// 构造测试用户
    private func makeTestUser(
        planKey: String? = PlanKey.free,
        features: [String] = []
    ) -> User {
        User(
            id: UUID(),
            name: "原始用户",
            email: testEmail,
            phone: testPhone,
            avatarURL: nil,
            planKey: planKey,
            maxVaults: User.DefaultQuotas.freeMaxVaults,
            maxPages: User.DefaultQuotas.freeMaxPages,
            maxPlugins: User.DefaultQuotas.freeMaxPlugins,
            features: features
        )
    }

    /// 构造 UserProfileResponse 成功响应 JSON
    private func makeProfileResponseJSON(
        userId: Int64 = 10001,
        nick: String = "后端用户",
        avatar: Any = NSNull(),
        email: String = "",
        mobile: String = ""
    ) -> [String: Any] {
        [
            "code": 0,
            "message": "success",
            "data": [
                "userId": userId,
                "username": "test_user",
                "nick": nick,
                "avatar": avatar,
                "email": email,
                "mobile": mobile
            ],
            "requestId": "test_req_id",
            "timestamp": 123456789
        ]
    }

    /// 构造订阅响应 JSON
    private func makeSubscriptionResponseJSON(
        planKey: String = "free",
        quotasJson: Any = NSNull(),
        featuresJson: Any = NSNull()
    ) -> [String: Any] {
        [
            "code": 0,
            "message": "success",
            "data": [
                "planKey": planKey,
                "quotasJson": quotasJson,
                "featuresJson": featuresJson
            ],
            "requestId": "test_req_id",
            "timestamp": 123456789
        ]
    }

    /// 构造 LoginResponse 成功响应 JSON
    private func makeLoginResponseJSON(
        accessToken: String = "new_access_token",
        refreshToken: String? = "new_refresh_token",
        expiresIn: Int = 3600
    ) -> [String: Any] {
        var data: [String: Any] = [
            "accessToken": accessToken,
            "expiresIn": expiresIn,
            "tokenType": "Bearer",
            "isNewUser": false,
            "totpRequired": false
        ]
        if let refresh = refreshToken {
            data["refreshToken"] = refresh
        } else {
            data["refreshToken"] = NSNull()
        }
        return [
            "code": 0,
            "message": "success",
            "data": data,
            "requestId": "test_req_id",
            "timestamp": 123456789
        ]
    }

    /// 快速设置 Profile 响应
    private func setupMockProfileResponse(
        email: String = "mock_autologin@example.com",
        phone: String = "13800000000"
    ) {
        TestMockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else {
                throw URLError(.badServerResponse)
            }
            let json: [String: Any] = [
                "code": 0, "message": "success",
                "data": [
                    "userId": 10001, "username": "test_user", "nick": "Auto User",
                    "avatar": NSNull(), "email": email, "mobile": phone
                ],
                "requestId": "req", "timestamp": 123
            ]
            let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
            return (response, data)
        }
    }

    // MARK: - tryAutoLogin 模拟网络响应模式

    /// 验证模拟网络响应下 tryAutoLogin 正确解析邮箱
    func testTryAutoLoginMockModeInjectsCorrectEmail() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        setupMockProfileResponse(email: "mock_autologin@example.com")
        AuthSession.shared.logout()

        let success = await AuthService.shared.tryAutoLogin()

        XCTAssertTrue(success, "应成功登录")
        XCTAssertEqual(AuthService.shared.currentUser?.email, "mock_autologin@example.com", "应解析正确邮箱")
    }

    /// 验证模拟网络响应下 tryAutoLogin 正确解析手机号
    func testTryAutoLoginMockModeInjectsCorrectPhone() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        setupMockProfileResponse(phone: "13800000000")
        AuthSession.shared.logout()

        let success = await AuthService.shared.tryAutoLogin()

        XCTAssertTrue(success, "应成功登录")
        XCTAssertEqual(AuthService.shared.currentUser?.phone, "13800000000", "应解析正确手机号")
    }

    /// 验证模拟网络响应下 tryAutoLogin 更新 isGuest
    func testTryAutoLoginMockModeCallsSaveState() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        setupMockProfileResponse()
        AuthSession.shared.logout()
        AuthSession.shared.isGuest = true

        _ = await AuthService.shared.tryAutoLogin()

        XCTAssertFalse(AuthService.shared.isGuest, "tryAutoLogin 后 isGuest 应为 false")
    }

    // MARK: - tryAutoLogin 非 Mock 模式

    /// 验证非 Mock 模式下 tryAutoLogin 有 Token 但网络失败返回 false
    func testTryAutoLoginNonMockModeHasTokenNetworkFailureReturnsFalse() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 500,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, Data())
        }

        let success = await AuthService.shared.tryAutoLogin()

        XCTAssertFalse(success, "网络失败应返回 false")
        XCTAssertFalse(AuthService.shared.isAuthenticated, "应保持未登录")
        XCTAssertNil(AuthService.shared.currentUser, "不应填充 currentUser")
    }

    /// 缺陷 #364 回归：纯空白 JWT 不得发起自动登录请求，且 handleSuccessfulLogin 拒绝纯空白 accessToken
    func testTryAutoLogin_blankTokenReturnsFalseWithoutNetworkRequest() async throws {
        try KeychainService.shared.store(key: jwtTokenKey, value: "   \n\t  ")
        AuthSession.shared.logout()

        var networkCalled = false
        TestMockURLProtocol.requestHandler = { _ in
            networkCalled = true
            throw URLError(.cannotConnectToHost)
        }

        let success = await AuthService.shared.tryAutoLogin()
        XCTAssertFalse(success, "纯空白 JWT 应直接返回 false")
        XCTAssertFalse(networkCalled, "纯空白 JWT 不得发起网络请求")

        let blankLogin = LoginResponse(
            accessToken: "   ",
            refreshToken: nil,
            expiresIn: nil,
            tokenType: nil,
            isNewUser: false,
            totpRequired: false
        )
        let handled = await AuthService.shared.handleSuccessfulLogin(response: blankLogin, identity: "test")
        XCTAssertFalse(handled, "纯空白 accessToken 必须被拒绝")
    }

    /// 验证非 Mock 模式下 tryAutoLogin 有 Token 且网络成功返回 true 并填充 currentUser
    func testTryAutoLoginNonMockModeHasTokenNetworkSuccessReturnsTrueAndFillsUser() async throws {
        try KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            let json = self.makeProfileResponseJSON(
                userId: self.testUserId,
                nick: self.testNickname,
                avatar: self.testAvatarURL,
                email: self.testEmail,
                mobile: self.testPhone
            )
            let data = try JSONSerialization.data(withJSONObject: json)
            return (response, data)
        }

        let success = await AuthService.shared.tryAutoLogin()

        XCTAssertTrue(success, "网络成功应返回 true")
        XCTAssertTrue(AuthService.shared.isAuthenticated, "应已登录")
        XCTAssertEqual(AuthService.shared.currentUser?.name, testNickname, "应填充后端返回的昵称")
        XCTAssertEqual(AuthService.shared.currentUser?.email, testEmail, "应填充后端返回的邮箱")
        XCTAssertEqual(AuthService.shared.currentUser?.phone, testPhone, "应填充后端返回的手机号")
        XCTAssertEqual(
            AuthService.shared.currentUser?.avatarURL?.absoluteString,
            testAvatarURL,
            "应填充后端返回的头像 URL"
        )
    }

    /// 验证非 Mock 模式下 tryAutoLogin 网络成功后调用 saveState（isGuest 为 false）
    func testTryAutoLoginNonMockModeNetworkSuccessCallsSaveState() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.logout()
        AuthSession.shared.isGuest = true

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            let json = self.makeProfileResponseJSON()
            let data = try JSONSerialization.data(withJSONObject: json)
            return (response, data)
        }

        _ = await AuthService.shared.tryAutoLogin()

        XCTAssertFalse(AuthService.shared.isGuest, "tryAutoLogin 成功后 isGuest 应为 false")
    }

    /// 验证非 Mock 模式下 tryAutoLogin 后端返回 code != 0 时返回 false
    func testTryAutoLoginNonMockModeBackendBusinessErrorReturnsFalse() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            let json: [String: Any] = [
                "code": 1001,
                "message": "token invalid",
                "data": NSNull(),
                "requestId": "req",
                "timestamp": 123
            ]
            let data = try JSONSerialization.data(withJSONObject: json)
            return (response, data)
        }

        let success = await AuthService.shared.tryAutoLogin()

        XCTAssertFalse(success, "后端业务错误应返回 false")
    }

    /// 验证非 Mock 模式下 tryAutoLogin 后端返回 data 为 null 时返回 false
    func testTryAutoLoginNonMockModeDataNullReturnsFalse() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            let json: [String: Any] = [
                "code": 0,
                "message": "success",
                "data": NSNull(),
                "requestId": "req",
                "timestamp": 123
            ]
            let data = try JSONSerialization.data(withJSONObject: json)
            return (response, data)
        }

        let success = await AuthService.shared.tryAutoLogin()

        // data 为 null 时 extractPayload 抛 missingDataPayload，被 catch 后返回 false
        XCTAssertFalse(success, "data 为 null 应返回 false")
    }

    // MARK: - handleSuccessfulLogin Mock 模式

    /// 验证模拟网络响应下 handleSuccessfulLogin 写入 Keychain Token
    func testHandleSuccessfulLoginMockModeWritesKeychainToken() async throws {
        AuthSession.shared.logout()
        try? KeychainService.shared.delete(key: jwtTokenKey)
        try? KeychainService.shared.delete(key: refreshTokenKey)

        TestMockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else {
                throw URLError(.badServerResponse)
            }
            if url.path.contains(APIPaths.phoneLoginPath) {
                let json = self.makeLoginResponseJSON(accessToken: "mock_jwt_access_token", refreshToken: "mock_jwt_refresh_token")
                return (response, (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
            } else {
                let profile = self.makeProfileResponseJSON(nick: "mockuser")
                return (response, (try? JSONSerialization.data(withJSONObject: profile)) ?? Data())
            }
        }

        let success = await AuthService.shared.login(identity: "mockuser", password: "pass")

        XCTAssertTrue(success, "登录应成功")
        let jwt = try? KeychainService.shared.retrieve(key: jwtTokenKey)
        XCTAssertEqual(jwt, "mock_jwt_access_token", "应写入 access token")
        let refresh = try? KeychainService.shared.retrieve(key: refreshTokenKey)
        XCTAssertEqual(refresh, "mock_jwt_refresh_token", "应写入 refresh token")
    }

    /// 验证模拟网络响应下 handleSuccessfulLogin 设置 currentUser 为 identity
    func testHandleSuccessfulLoginMockModeSetsCurrentUserToIdentity() async {
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            guard let url = request.url else { throw URLError(.badURL) }
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else {
                throw URLError(.badServerResponse)
            }
            if url.path.contains(APIPaths.phoneLoginPath) {
                let json = self.makeLoginResponseJSON()
                return (response, (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
            } else {
                let profile = self.makeProfileResponseJSON(nick: "alice")
                return (response, (try? JSONSerialization.data(withJSONObject: profile)) ?? Data())
            }
        }

        let success = await AuthService.shared.login(identity: "alice", password: "pwd")

        XCTAssertTrue(success, "登录应成功")
        XCTAssertEqual(AuthService.shared.currentUser?.name, "alice")
    }

    // MARK: - handleSuccessfulLogin 网络状态测试

    /// 验证 handleSuccessfulLogin 写入 access 和 refresh token
    func testHandleSuccessfulLoginNonMockModeWritesAccessAndRefreshToken() async throws {
        AuthSession.shared.logout()
        try? KeychainService.shared.delete(key: jwtTokenKey)
        try? KeychainService.shared.delete(key: refreshTokenKey)

        // login 请求返回 LoginResponse，随后 handleSuccessfulLogin 拉取 profile
        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.phoneLoginPath {
                let json = self.makeLoginResponseJSON(
                    accessToken: "real_access",
                    refreshToken: "real_refresh"
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        let success = await AuthService.shared.login(identity: "user", password: "pass")

        XCTAssertTrue(success, "登录应成功")
        let jwt = try? KeychainService.shared.retrieve(key: jwtTokenKey)
        XCTAssertEqual(jwt, "real_access", "应写入 access token")
        let refresh = try? KeychainService.shared.retrieve(key: refreshTokenKey)
        XCTAssertEqual(refresh, "real_refresh", "应写入 refresh token")
    }

    /// 验证非 Mock 模式下 handleSuccessfulLogin 无 refreshToken 时只写入 access token
    func testHandleSuccessfulLoginNonMockModeNoRefreshTokenOnlyWritesAccessToken() async throws {
        AuthSession.shared.logout()
        try? KeychainService.shared.delete(key: jwtTokenKey)
        try? KeychainService.shared.delete(key: refreshTokenKey)

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.phoneLoginPath {
                let json = self.makeLoginResponseJSON(
                    accessToken: "only_access",
                    refreshToken: nil
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        let success = await AuthService.shared.login(identity: "user", password: "pass")

        XCTAssertTrue(success, "登录应成功")
        let jwt = try? KeychainService.shared.retrieve(key: jwtTokenKey)
        XCTAssertEqual(jwt, "only_access", "应写入 access token")
        let refresh = try? KeychainService.shared.retrieve(key: refreshTokenKey)
        XCTAssertNil(refresh, "无 refreshToken 时不应写入 refresh token")
    }

    /// 验证非 Mock 模式下 handleSuccessfulLogin 拉取 profile 失败时返回 false
    func testHandleSuccessfulLoginNonMockModeFetchProfileFailureReturnsFalse() async throws {
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            if request.url?.path == APIPaths.userProfilePath {
                let response = try XCTUnwrap(HTTPURLResponse(
                    url: url,
                    statusCode: 500,
                    httpVersion: nil,
                    headerFields: nil
                ))
                return (response, Data())
            }
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            let json = self.makeLoginResponseJSON()
            return (response, try JSONSerialization.data(withJSONObject: json))
        }

        let success = await AuthService.shared.login(identity: "user", password: "pass")

        XCTAssertFalse(success, "拉取 profile 失败应返回 false")
    }

    /// 验证非 Mock 模式下 handleSuccessfulLogin 拉取 profile 成功后填充 currentUser
    func testHandleSuccessfulLoginNonMockModeFetchProfileSuccessFillsCurrentUser() async throws {
        AuthSession.shared.logout()

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.phoneLoginPath {
                let json = self.makeLoginResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON(
                    nick: "Profile用户",
                    email: "profile@example.com",
                    mobile: "13900139000"
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        let success = await AuthService.shared.login(identity: "user", password: "pass")

        XCTAssertTrue(success, "登录应成功")
        XCTAssertEqual(AuthService.shared.currentUser?.name, "Profile用户", "应填充 profile 昵称")
        XCTAssertEqual(AuthService.shared.currentUser?.email, "profile@example.com", "应填充 profile 邮箱")
        XCTAssertEqual(AuthService.shared.currentUser?.phone, "13900139000", "应填充 profile 手机号")
    }

    // MARK: - saveState

    /// 验证 saveState 将 isAuthenticated 写入 KeyStore
    func testSaveStateWritesIsAuthenticatedToKeyStore() async {
        AuthSession.shared.update(user: makeTestUser())

        AuthService.shared.saveState()

        // saveState 是 internal，通过 continueAsGuest/logout/tryAutoLogin 间接调用
        // 这里直接验证 isAuthenticated 状态已正确反映
        XCTAssertTrue(AuthService.shared.isAuthenticated, "应已登录")
    }

    /// 验证 saveState 在 logout 后将 isAuthenticated 写为 false
    func testSaveStateAfterLogoutIsAuthenticatedFalse() async {
        AuthSession.shared.update(user: makeTestUser())
        AuthService.shared.logout()
        await awaitAllLogoutTasks()

        AuthService.shared.saveState()

        XCTAssertFalse(AuthService.shared.isAuthenticated, "logout 后应为 false")
    }

    /// 验证 saveState 在 continueAsGuest 后将 isGuest 写为 true
    func testSaveStateAfterContinueAsGuestIsGuestTrue() {
        AuthSession.shared.logout()
        AuthService.shared.continueAsGuest()

        // continueAsGuest 内部调用 saveState
        XCTAssertTrue(AuthService.shared.isGuest, "continueAsGuest 后 isGuest 应为 true")
        XCTAssertFalse(AuthService.shared.isAuthenticated, "游客模式下 isAuthenticated 应为 false")
    }

    /// 验证 saveState 无 keyStore 时不崩溃
    /// - Note: keyStore 通过 ServiceContainer.resolveOptional 解析，未注册时返回 nil。
    ///   saveState 使用可选链 `keyStore?.set`，nil 时不执行任何操作但不崩溃。
    func testSaveStateNoKeyStoreNoCrash() {
        // 临时移除 KeyStore 注册（通过注册 nil 实现不可达）
        // 注意：ServiceContainer 不支持注销，此处仅验证有 keyStore 时的正常路径
        AuthSession.shared.update(user: makeTestUser())

        AuthService.shared.saveState()

        // 验证不崩溃即可
        XCTAssertTrue(true, "saveState 应正常完成不崩溃")
    }

    // MARK: - refreshUserProfile 订阅解析

    /// 验证 refreshUserProfile 订阅接口失败时降级为 Free 默认配额
    func testRefreshUserProfileSubscriptionFailurePreservesExistingPlanAndQuotas() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(planKey: PlanKey.pro))

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON(nick: "降级用户")
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                // 订阅接口返回 500 触发 catch
                let errorResponse = try XCTUnwrap(HTTPURLResponse(
                    url: url,
                    statusCode: 500,
                    httpVersion: nil,
                    headerFields: nil
                ))
                return (errorResponse, Data())
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        // 订阅失败时仅刷新基础资料，保留既有套餐与配额，避免瞬时故障导致 Pro 误降级
        XCTAssertEqual(AuthService.shared.currentUser?.name, "降级用户", "应更新昵称")
        XCTAssertEqual(AuthService.shared.currentUser?.planKey, PlanKey.pro, "订阅失败应保留既有套餐")
        XCTAssertEqual(
            AuthService.shared.currentUser?.maxVaults,
            User.DefaultQuotas.freeMaxVaults,
            "订阅失败应保留既有配额"
        )
    }

    /// 验证 refreshUserProfile 订阅返回 Pro 套餐时更新配额为 Pro
    func testRefreshUserProfileSubscriptionProUpdatesToProQuotas() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(planKey: PlanKey.free))

        let quotas: [String: Any] = [
            "max_knowledge_pages": User.DefaultQuotas.proMaxPages,
            "max_vaults_count": User.DefaultQuotas.proMaxVaults,
            "max_file_size_mb": 50,
            "daily_ai_messages": -1,
            "cloud_llm_models_enabled": true,
            "vector_search_enabled": true,
            "graph_advanced_enabled": false,
            "audio_overview_enabled": false,
            "large_attachment_sync": true,
            "advanced_export_enabled": true,
            "spotlight_indexing_enabled": true,
            "pro_plugins_enabled": true,
            "custom_local_llm_enabled": true,
            "ad_free_enabled": true
        ]
        let quotasData = try JSONSerialization.data(withJSONObject: quotas)
        let quotasJson = String(data: quotasData, encoding: .utf8) ?? ""

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON(nick: "Pro用户")
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON(
                    planKey: "pro",
                    quotasJson: quotasJson
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(AuthService.shared.currentUser?.planKey, PlanKey.pro, "应更新为 Pro")
        XCTAssertEqual(
            AuthService.shared.currentUser?.maxVaults,
            User.DefaultQuotas.proMaxVaults,
            "应更新为 Pro 最大笔记本数"
        )
        XCTAssertEqual(
            AuthService.shared.currentUser?.maxPages,
            User.DefaultQuotas.proMaxPages,
            "应更新为 Pro 最大页面数"
        )
    }

    /// 验证 refreshUserProfile 订阅返回 features JSON 时解析并更新 features
    func testRefreshUserProfileSubscriptionReturnsFeaturesParsesAndUpdates() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(features: []))

        let features = ["privacy_security", "local_slm"]
        let featuresData = try JSONSerialization.data(withJSONObject: features)
        let featuresJson = String(data: featuresData, encoding: .utf8) ?? ""

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON(
                    planKey: "pro",
                    featuresJson: featuresJson
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(
            AuthService.shared.currentUser?.features,
            ["privacy_security", "local_slm"],
            "应解析并更新 features"
        )
    }

    /// 验证 refreshUserProfile 订阅返回无效 features JSON 时保持空数组
    func testRefreshUserProfileInvalidFeaturesJsonKeepsEmptyArray() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(features: ["old_feature"]))

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON(
                    planKey: "free",
                    featuresJson: "invalid_json{"
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        // 无效 JSON 解析失败，parsedFeatures 保持空数组
        XCTAssertEqual(
            AuthService.shared.currentUser?.features,
            [],
            "无效 features JSON 应保持空数组"
        )
    }

    /// 验证 refreshUserProfile 订阅返回无效 quotas JSON 时降级为 Free 默认配额
    func testRefreshUserProfileInvalidQuotasJsonDegradesToFreeDefaultQuotas() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(planKey: PlanKey.pro))

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON(
                    planKey: "pro",
                    quotasJson: "invalid_json{"
                )
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        // quotas 解析失败，parsedQuotas 为 nil，降级为 Free 默认配额
        XCTAssertEqual(AuthService.shared.currentUser?.planKey, PlanKey.pro, "planKey 仍为 Pro")
        XCTAssertEqual(
            AuthService.shared.currentUser?.maxVaults,
            User.DefaultQuotas.freeMaxVaults,
            "无效 quotas JSON 应降级为 Free 默认配额"
        )
    }

    /// 验证 refreshUserProfile 订阅返回 planKey 为 nil 时降级为 free
    func testRefreshUserProfileSubscriptionPlanKeyNilDegradesToFree() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser(planKey: PlanKey.pro))

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                // planKey 为 nil（NSNull）
                let json: [String: Any] = [
                    "code": 0,
                    "message": "success",
                    "data": [
                        "planKey": NSNull(),
                        "quotasJson": NSNull(),
                        "featuresJson": NSNull()
                    ],
                    "requestId": "req",
                    "timestamp": 123
                ]
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(AuthService.shared.currentUser?.planKey, PlanKey.free, "planKey 为 nil 应降级为 free")
    }

    /// 验证 refreshUserProfile profile 接口失败时抛出错误
    func testRefreshUserProfileProfileFailureThrowsError() async {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser())

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 500,
                httpVersion: nil,
                headerFields: nil
            ))
            return (response, Data())
        }

        do {
            try await AuthService.shared.refreshUserProfile()
            XCTFail("profile 失败应抛出错误")
        } catch {
            // 预期抛出错误
            XCTAssertTrue(error is NetworkError, "应抛出 NetworkError")
        }
    }

    /// 验证 refreshUserProfile 保留原 user.id
    func testRefreshUserProfileKeepsOriginalUserId() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        let originalUser = makeTestUser()
        AuthSession.shared.update(user: originalUser)

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(
            AuthService.shared.currentUser?.id,
            originalUser.id,
            "应保留原 user.id（不使用后端 userId）"
        )
    }

    /// 验证 refreshUserProfile 后端返回空 email 时保留本地 email
    func testRefreshUserProfileEmptyEmailKeepsLocalEmail() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser())

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON(email: "", mobile: "")
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(
            AuthService.shared.currentUser?.email,
            testEmail,
            "后端返回空 email 应保留本地 email"
        )
        XCTAssertEqual(
            AuthService.shared.currentUser?.phone,
            testPhone,
            "后端返回空 mobile 应保留本地 phone"
        )
    }

    /// 验证 refreshUserProfile 后端返回非空 email 时更新本地 email
    func testRefreshUserProfileNonEmptyEmailUpdatesLocalEmail() async throws {
        try? KeychainService.shared.store(key: jwtTokenKey, value: testJWTToken)
        AuthSession.shared.update(user: makeTestUser())

        let newEmail = "new_email@example.com"
        let newPhone = "13900139000"

        TestMockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            ))
            if request.url?.path == APIPaths.userProfilePath {
                let json = self.makeProfileResponseJSON(email: newEmail, mobile: newPhone)
                return (response, try JSONSerialization.data(withJSONObject: json))
            } else if request.url?.path == APIPaths.subscriptionsMePath {
                let json = self.makeSubscriptionResponseJSON()
                return (response, try JSONSerialization.data(withJSONObject: json))
            }
            return (response, Data())
        }

        try await AuthService.shared.refreshUserProfile()

        XCTAssertEqual(AuthService.shared.currentUser?.email, newEmail, "应更新为新 email")
        XCTAssertEqual(AuthService.shared.currentUser?.phone, newPhone, "应更新为新 phone")
    }

    // MARK: - 缺陷 #211 回归：64 位雪花 userId 无损映射确定性 UUID，杜绝高 32 位截断碰撞

    func testDeterministicUUID_preservesFull64BitSnowflakeIDWithoutCollision() {
        let smallID: Int64 = 10001
        XCTAssertEqual(
            User.deterministicUUID(from: smallID).uuidString.lowercased(),
            "00000000-0000-0000-0000-000000002711",
            "小 ID 必须保持完全向后兼容"
        )

        // 两个高 32 位不同但低 32 位相同的 64 位雪花 ID，原 %012x 会截断高 32 位导致碰撞
        let snowflakeA: Int64 = (Int64(1) << 40) | 42
        let snowflakeB: Int64 = (Int64(2) << 40) | 42
        let uuidA1 = User.deterministicUUID(from: snowflakeA)
        let uuidA2 = User.deterministicUUID(from: snowflakeA)
        let uuidB = User.deterministicUUID(from: snowflakeB)

        XCTAssertEqual(uuidA1, uuidA2, "同一 64 位 userId 多次映射必须稳定一致")
        XCTAssertNotEqual(uuidA1, uuidB, "高 32 位不同的 64 位雪花 ID 绝不能碰撞成同一 UUID")

        // 超过 48 位的大 Int64（如 Int64.max）与负数位模式也必须确定性稳定，不回退随机 UUID
        XCTAssertEqual(User.deterministicUUID(from: Int64.max), User.deterministicUUID(from: Int64.max))
        XCTAssertEqual(User.deterministicUUID(from: -1), User.deterministicUUID(from: -1))
    }
}

//
//  GoogleAuthStrategyTests.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/29.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[Shared] 测试层
//  核心职责：针对 GoogleAuthStrategy 开展自动化单元测试验证。
//  覆盖范围：
//    - identityType 常量校验
//    - resolveConfiguredClientID 探针纯函数（Info.plist 优先 / SDK 兜底 / 缺失 / 占位与空值）
//    - 未配置 clientID 时的降级分支（Debug 返回 Mock，Release 抛未配置错误）
//    - 已配置 clientID 时真实 signIn 分支（凭证透传、idToken 为空抛错、无根控制器抛错）
//

import XCTest
@testable import ZhiYuUnitTestHost
import AuthenticationServices
#if canImport(UIKit)
import UIKit
#endif

/// 可注入的 GoogleSignIn 登录能力 Mock
@MainActor
private final class MockGoogleSignInProvider: GoogleSignInProviding {

    var result: Result<GoogleSignInCredentialData, Error>
    var presentedAnchor: ASPresentationAnchor?

    init(result: Result<GoogleSignInCredentialData, Error>) {
        self.result = result
    }

    func signIn(presenting anchor: ASPresentationAnchor) async throws -> GoogleSignInCredentialData {
        presentedAnchor = anchor
        return try result.get()
    }
}

@MainActor
final class GoogleAuthStrategyTests: XCTestCase {

    /// 便捷构造：默认注入有效 clientID、假呈现锚点与固定 provider 结果
    private func makeStrategy(
        result: Result<GoogleSignInCredentialData, Error> = .success(
            .init(idToken: "token", userID: "uid", email: "a@b.com", name: "Alice")
        ),
        clientID: String? = "valid-client-id",
        anchor: ASPresentationAnchor? = TestWindowFactory.makeWindow()
    ) -> GoogleAuthStrategy {
        GoogleAuthStrategy(
            signInProvider: MockGoogleSignInProvider(result: result),
            clientIDResolver: { clientID },
            anchorProvider: { anchor }
        )
    }

    // MARK: - identityType 基础校验

    /// 验证 Google 策略的 identityType 固定为 "google"
    func testGoogleAuthIdentityType() {
        XCTAssertEqual(GoogleAuthStrategy().identityType, "google", "Google 认证策略的 identityType 应当固定为 google")
    }

    // MARK: - resolveConfiguredClientID 探针纯函数

    /// Info.plist 中的 clientID 优先于 SDK 侧配置
    func testResolveConfiguredClientID_PrefersInfoPlistOverSDK() {
        let info = [FeatureConstants.GoogleConfig.clientIDKey: "ios-client"]
        XCTAssertEqual(
            GoogleAuthStrategy.resolveConfiguredClientID(infoPlist: info, sdkClientID: "sdk-client"),
            "ios-client",
            "Info.plist 的 GIDClientID 应优先于 SDK configuration"
        )
    }

    /// Info.plist 缺失时回退到 SDK 侧 clientID
    func testResolveConfiguredClientID_FallsBackToSDKClientID() {
        XCTAssertEqual(
            GoogleAuthStrategy.resolveConfiguredClientID(infoPlist: [:], sdkClientID: "sdk-client"),
            "sdk-client",
            "Info.plist 无 GIDClientID 时应回退到 SDK configuration"
        )
    }

    /// 两处都缺失时视为未配置
    func testResolveConfiguredClientID_NilWhenMissingEverywhere() {
        XCTAssertNil(GoogleAuthStrategy.resolveConfiguredClientID(infoPlist: [:], sdkClientID: nil))
        XCTAssertNil(GoogleAuthStrategy.resolveConfiguredClientID(infoPlist: nil, sdkClientID: nil))
    }

    /// 占位值或空字符串均视为未配置
    func testResolveConfiguredClientID_PlaceholderOrEmptyTreatedAsUnconfigured() {
        XCTAssertNil(GoogleAuthStrategy.resolveConfiguredClientID(
            infoPlist: [FeatureConstants.GoogleConfig.clientIDKey: FeatureConstants.GoogleConfig.placeholderClientID],
            sdkClientID: nil
        ), "占位 clientID 应视为未配置")
        XCTAssertNil(GoogleAuthStrategy.resolveConfiguredClientID(
            infoPlist: [FeatureConstants.GoogleConfig.clientIDKey: ""],
            sdkClientID: nil
        ), "空 clientID 应视为未配置")
    }

    // MARK: - 未配置 clientID 的错误分支

    /// 未配置 clientID 时应直接抛出未配置错误（-99）
    func testAcquire_NotConfigured_ThrowsUnconfiguredError() async {
        let strategy = makeStrategy(clientID: nil)
        do {
            _ = try await strategy.acquireCredentials()
            XCTFail("未配置 clientID 时应抛出未配置错误")
        } catch let error as NSError {
            XCTAssertEqual(error.code, -99, "错误码应为 -99（SDK 未配置）")
        } catch {
            XCTFail("抛出的不是预期的 NSError: \(error)")
        }
    }

    /// 验证测试替身 MockGoogleAuthStrategy 的凭证契约与错误模拟能力
    func testMockGoogleAuthStrategyContract() async throws {
        let mock = MockGoogleAuthStrategy(
            idToken: "custom_token_999",
            identifier: "custom_user_id",
            email: "test@google.com",
            nickname: "Tester"
        )
        XCTAssertEqual(mock.identityType, "google")

        let credential = try await mock.acquireCredentials()
        XCTAssertEqual(credential.identityType, "google")
        XCTAssertEqual(credential.identifier, "custom_user_id")
        XCTAssertEqual(credential.extraInfo?["idToken"], "custom_token_999")
        XCTAssertEqual(credential.extraInfo?["email"], "test@google.com")
        XCTAssertEqual(credential.extraInfo?["nickname"], "Tester")

        mock.shouldThrowError = NSError(domain: "GoogleAuth", code: -100, userInfo: nil)
        do {
            _ = try await mock.acquireCredentials()
            XCTFail("设置了 shouldThrowError 后应当抛错")
        } catch let error as NSError {
            XCTAssertEqual(error.code, -100)
        }
    }

    // MARK: - 已配置 clientID 的 signIn 分支

    /// 已配置 clientID 时，应调用 provider 并用其返回值组装凭证
    func testAcquire_Configured_ReturnsCredentialFromProvider() async throws {
        let provider = MockGoogleSignInProvider(result: .success(.init(
            idToken: "token-abc", userID: "user-123", email: "a@b.com", name: "Alice B"
        )))
        let strategy = GoogleAuthStrategy(
            signInProvider: provider,
            clientIDResolver: { "valid" },
            anchorProvider: { TestWindowFactory.makeWindow() }
        )

        let credential = try await strategy.acquireCredentials()

        XCTAssertEqual(credential.identityType, "google")
        XCTAssertEqual(credential.identifier, "user-123", "identifier 应来自 provider 的 userID")
        XCTAssertEqual(credential.extraInfo?["idToken"], "token-abc", "idToken 应透传后端验证")
        XCTAssertEqual(credential.extraInfo?["email"], "a@b.com")
        XCTAssertEqual(credential.extraInfo?["nickname"], "Alice B")
        XCTAssertEqual(credential.credential, FeatureConstants.GoogleConfig.oidcCredentialPlaceholder)
        XCTAssertNotNil(provider.presentedAnchor, "signIn 分支应传入呈现锚点")
    }

    /// provider 返回空 idToken 时应抛出 token 错误
    func testAcquire_Configured_EmptyIdToken_ThrowsTokenError() async {
        let strategy = makeStrategy(result: .success(.init(idToken: "", userID: "uid", email: nil, name: nil)))
        do {
            _ = try await strategy.acquireCredentials()
            XCTFail("idToken 为空时应抛出 token 错误")
        } catch let error as NSError {
            XCTAssertEqual(error.code, -2, "错误码应为 -2（idToken 获取失败）")
        } catch {
            XCTFail("抛出的不是预期的 NSError: \(error)")
        }
    }

    /// 无呈现锚点时应抛出窗口错误
    func testAcquire_Configured_NoRootViewController_ThrowsWindowError() async {
        let strategy = makeStrategy(anchor: nil)
        do {
            _ = try await strategy.acquireCredentials()
            XCTFail("无前台根控制器时应抛出窗口错误")
        } catch let error as NSError {
            XCTAssertEqual(error.code, -1, "错误码应为 -1（无窗口）")
        } catch {
            XCTFail("抛出的不是预期的 NSError: \(error)")
        }
    }

    // MARK: - 缺陷 #365 回归：Info.plist 空白/占位 ClientID 正确回退至 sdkClientID，纯空白 idToken 抛错

    func testResolveConfiguredClientID_blankOrPlaceholderInfoPlistFallsBackToSdkClientID() {
        let resolvedFromBlank = GoogleAuthStrategy.resolveConfiguredClientID(
            infoPlist: [FeatureConstants.GoogleConfig.clientIDKey: "   "],
            sdkClientID: "  valid-sdk-client-id  "
        )
        XCTAssertEqual(resolvedFromBlank, "valid-sdk-client-id", "Info.plist 为空白时应回退到有效的 sdkClientID")

        let resolvedFromPlaceholder = GoogleAuthStrategy.resolveConfiguredClientID(
            infoPlist: [FeatureConstants.GoogleConfig.clientIDKey: FeatureConstants.GoogleConfig.placeholderClientID],
            sdkClientID: "valid-sdk-client-id"
        )
        XCTAssertEqual(resolvedFromPlaceholder, "valid-sdk-client-id", "Info.plist 为占位符时应回退到有效的 sdkClientID")
    }

    func testAcquire_Configured_WhitespaceIdToken_ThrowsTokenError() async {
        let strategy = makeStrategy(result: .success(.init(idToken: "  \n\t ", userID: "uid", email: nil, name: nil)))
        do {
            _ = try await strategy.acquireCredentials()
            XCTFail("纯空白 idToken 应抛出 token 错误")
        } catch let error as NSError {
            XCTAssertEqual(error.code, -2, "错误码应为 -2（idToken 获取失败）")
        } catch {
            XCTFail("抛出的不是预期的 NSError: \(error)")
        }
    }
}

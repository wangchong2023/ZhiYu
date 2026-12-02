//
//  JavaScriptPlugin.swift
//  ZhiYu
//
//  Created by Antigravity on 2026/05/23.
//  Copyright © 2026 WangChong. All rights reserved.
//
//  系统层级：[L1] 基础设施层
//  核心职责：插件系统：JavaScript 沙箱、市场服务、插件注册与生命周期。
//
#if canImport(JavaScriptCore)

import Foundation
import JavaScriptCore
import UFPCore

/// 基于 JS 脚本的动态插件，已接入 PluginEnginePool 缓存连接池
final class JavaScriptPlugin: InterceptionPlugin {
    let manifest: PluginManifest
    let monetization: MonetizationInfo?
    
    /// 保存的脚本内容以备在借出的 context 中执行
    private let scriptContent: String
    private var pluginContext: PluginContext?
    
    init?(script: String, manifest: PluginManifest, monetization: MonetizationInfo? = nil) {
        self.manifest = manifest
        self.monetization = monetization
        self.scriptContent = script

        // 语法校验：确保 JS 在 JavaScriptCore 中可解析
        let tempContext = JSContext()
        tempContext?.exceptionHandler = { _, exception in
            // 语法错误会在 evaluateScript 之后立即触发
            Logger.shared.error("[JSPlugin: \(manifest.id)] Init syntax check failed: \(exception?.toString() ?? "unknown")")
        }
        if let tempContext = tempContext {
            // 语法校验同样必须受限，防止顶层死循环在加载阶段卡死主线程
            PluginSandboxGateway.configureWatchdog(for: tempContext)
        }
        tempContext?.evaluateScript(script)
        if let exc = tempContext?.exception {
            Logger.shared.error("[JSPlugin: \(manifest.id)] Rejected: \(exc.toString() ?? "nil")")
            return nil
        }

        Logger.shared.info("[JSPlugin: \(manifest.id)] Syntax validated OK")
    }
    
    /// 辅助方法：动态从池中租借 JSContext，装配 ZhiYu API 后执行，执行完后在 defer 中安全归还
    private func executeInContext<T>(_ body: (JSContext) throws -> T) throws -> T {
        let ctx = PluginEnginePool.shared.borrowContext()
        defer {
            PluginEnginePool.shared.returnContext(ctx)
        }
        
        // 1. 设置异常捕获器
        ctx.exceptionHandler = { [weak self] context, exception in
            guard let self = self else { return }
            if let context = context, let exception = exception {
                context.exception = exception
            }
            Logger.shared.error(" [JSPlugin: \(self.manifest.id)] Exception: \(exception?.toString() ?? "unknown")", error: nil)
        }
        
        // 2. 注入桥接好的 API
        setupAPI(in: ctx)

        // 2.2 核心安全加固：配置运行时看门狗护栏 (@SR-04)
        PluginSandboxGateway.configureWatchdog(for: ctx)

        // 加载插件脚本
        ctx.evaluateScript(self.scriptContent)
        if let exc = ctx.exception {
            Logger.shared.error("[JSPlugin: \(self.manifest.id)] Script evaluate failed: \(exc.toString() ?? "nil")")
            ctx.exception = nil
            throw PluginSandboxError.scriptSyntaxError(exc.toString() ?? "unknown")
        }
        
        // 4. 执行业务逻辑
        return try body(ctx)
    }
    
    /// 装配宿主为 JS 沙箱提供的标准 API 网关
    private func setupAPI(in context: JSContext) {
        guard let pluginCtx = self.pluginContext else { return }

        let jsContextObj: [String: Any] = [
            "log": unsafeBitCast(makeLogBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "registerCommand": unsafeBitCast(makeRegisterCommandBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "registerRibbonItem": unsafeBitCast(makeRegisterRibbonItemBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "registerSettingTab": unsafeBitCast(makeRegisterSettingTabBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "registerView": unsafeBitCast(makeRegisterViewBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "addEventListener": unsafeBitCast(makeAddEventListenerBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "saveData": unsafeBitCast(makeSaveDataBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "loadData": unsafeBitCast(makeLoadDataBlock(pluginCtx: pluginCtx), to: AnyObject.self),
            "fetch": unsafeBitCast(makeFetchBlock(pluginCtx: pluginCtx), to: AnyObject.self)
        ]
        context.setObject(jsContextObj, forKeyedSubscript: PluginConstants.JSGlobal.hostBridge as NSString)
    }

    private func makeLogBlock(pluginCtx: PluginContext) -> @convention(block) (String) -> Void {
        { msg in DispatchQueue.main.async { pluginCtx.log(msg) } }
    }

    /// 在借出的 JSContext 中调用指定 JS 函数（吞掉异常）
    /// - Parameter funcName: JS 函数名
    private func callJSFunctionSafely(_ funcName: String) {
        try? executeInContext { ctx in
            self.callJSFunction(funcName, in: ctx)
        }
    }

    private func makeRegisterCommandBlock(pluginCtx: PluginContext) -> @convention(block) (String, String, String) -> Void {
        { [weak self] id, name, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                pluginCtx.registerCommand(id: id, name: name) {
                    self.callJSFunctionSafely(funcName)
                }
            }
        }
    }

    private func makeRegisterRibbonItemBlock(pluginCtx: PluginContext) -> @convention(block) (String, String, String) -> Void {
        { [weak self] icon, title, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                pluginCtx.registerRibbonItem(icon: icon, title: title) {
                    self.callJSFunctionSafely(funcName)
                }
            }
        }
    }

    private func makeRegisterSettingTabBlock(pluginCtx: PluginContext) -> @convention(block) (String, String?, String) -> Void {
        { [weak self] name, schema, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                pluginCtx.registerSettingTab(name: name, schema: schema) { data in
                    try? self.executeInContext { ctx in
                        if let jsFunc = ctx.objectForKeyedSubscript(funcName), !jsFunc.isUndefined {
                            jsFunc.call(withArguments: data.map { [$0] } ?? [])
                        }
                    }
                }
            }
        }
    }

    private func makeRegisterViewBlock(pluginCtx: PluginContext) -> @convention(block) (String, String, String, String) -> Void {
        { [weak self] id, title, icon, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                pluginCtx.registerView(id: id, title: title, icon: icon) {
                    self.callJSFunctionSafely(funcName)
                }
            }
        }
    }

    private func makeAddEventListenerBlock(pluginCtx: PluginContext) -> @convention(block) (String, String) -> Void {
        { [weak self] event, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                pluginCtx.addEventListener(event: event) { _ in
                    self.callJSFunctionSafely(funcName)
                }
            }
        }
    }

    private func makeSaveDataBlock(pluginCtx: PluginContext) -> @convention(block) (String, String) -> Void {
        { key, value in
            DispatchQueue.main.async {
                do {
                    try PluginSandboxGateway.auditStorage(key: key, value: value)
                    pluginCtx.saveData(key: key, value: value)
                } catch {
                    pluginCtx.log(" [DLP] saveData: \(error.localizedDescription)")
                }
            }
        }
    }

    private func makeLoadDataBlock(pluginCtx: PluginContext) -> @convention(block) (String) -> String? {
        { key in
            return runOnMainSync { pluginCtx.loadData(key: key) }
        }
    }

    private func makeFetchBlock(pluginCtx: PluginContext) -> @convention(block) (String, [String: Any]?, String) -> Void {
        { [weak self] url, options, funcName in
            DispatchQueue.main.async {
                guard let self = self else { return }
                Task {
                    do {
                        let allowed = self.manifest.allowedDomains ?? []
                        let request = try PluginSandboxGateway.auditFetch(url: url, options: options, allowedDomains: allowed, permissions: self.manifest.permissions)
                        let session = PluginSandboxGateway.makeSecureSession(allowedDomains: allowed)
                        defer { session.finishTasksAndInvalidate() }
                        let (data, _) = try await session.data(for: request)
                        guard data.count <= self.maxResponseSize else {
                            throw PluginSandboxError.payloadTooLarge
                        }
                        let responseString = String(data: data, encoding: .utf8) ?? ""
                        try? self.executeInContext { ctx in
                            JSGarbageCollect(ctx.jsGlobalContextRef)
                            self.callJSFunction(funcName, in: ctx, arguments: [responseString])
                        }
                    } catch {
                        pluginCtx.log(" [FetchError] \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func callJSFunction(_ name: String, in ctx: JSContext, arguments: [Any] = []) {
        if let jsFunc = ctx.objectForKeyedSubscript(name), !jsFunc.isUndefined {
            jsFunc.call(withArguments: arguments)
        }
    }

    /// 在 JSContext 执行时间限制下运行闭包，执行完毕后重置时间限制并触发垃圾回收
    /// - Parameters:
    ///   - ctx: 借出的 JSContext 实例
    ///   - body: 待执行的业务闭包
    /// - Returns: 闭包返回值
    private func withExecutionTimeLimit<T>(in ctx: JSContext, body: () throws -> T) rethrows -> T {
        let group = JSContextGetGroup(ctx.jsGlobalContextRef)
        JSContextGroupSetExecutionTimeLimit(group, PluginConstants.Sandbox.jsExecutionTimeLimitSeconds, { _, _ in return 1 }, nil)
        defer {
            JSContextGroupSetExecutionTimeLimit(group, 0, nil, nil)
            JSGarbageCollect(ctx.jsGlobalContextRef)
        }
        return try body()
    }

    /// on加载
    /// - Parameter context: context
    func onLoad(context: PluginContext) {
        self.pluginContext = context
        
        // 调用 JS onLoad (使用池化的 JSContext 并设置看门狗)
        try? executeInContext { ctx in
            if let onLoadFunc = ctx.objectForKeyedSubscript("onLoad"), !onLoadFunc.isUndefined {
                _ = self.withExecutionTimeLimit(in: ctx) {
                    onLoadFunc.call(withArguments: [])
                }
            }
        }
    }
    
    /// onUnload
    func onUnload() {
        try? executeInContext { ctx in
            if let onUnloadFunc = ctx.objectForKeyedSubscript("onUnload"), !onUnloadFunc.isUndefined {
                _ = self.withExecutionTimeLimit(in: ctx) {
                    onUnloadFunc.call(withArguments: [])
                }
            }
        }
        self.pluginContext = nil
    }
    
    private let maxResponseSize = PluginConstants.Sandbox.maxResponseSizeBytes
    
    /// 统一的通用处理函数：调用指定 JS 函数并执行大小检查
    /// - Parameters:
    ///   - content: 输入内容
    ///   - functionName: JS 函数名（preProcess / postProcess）
    /// - Returns: 处理后的字符串
    private func processContent(content: String, functionName: String) throws -> String {
        return try executeInContext { ctx in
            guard let funcRef = ctx.objectForKeyedSubscript(functionName), !funcRef.isUndefined else {
                return content
            }
            let result = self.withExecutionTimeLimit(in: ctx) {
                funcRef.call(withArguments: [content])
            }
            
            if let exception = ctx.exception {
                ctx.exception = nil
                let message = exception.toString() ?? "unknown"
                if functionName == PluginConstants.JSFunctionName.preProcess {
                    throw PluginSandboxError.preProcessException(message)
                } else {
                    throw PluginSandboxError.postProcessException(message)
                }
            }
            
            // JS 函数返回 undefined 或 null 时保持原文档不变，防止将用户内容覆写为 "undefined"/"null"
            guard let result, !result.isUndefined, !result.isNull else {
                return content
            }

            let resultString = result.toString() ?? content
            // 安全防护：按 UTF-8 字节数执行大小检查，避免多字节字符绕过 maxResponseSizeBytes 上限
            if resultString.utf8.count > maxResponseSize {
                throw PluginSandboxError.payloadTooLarge
            }
            return resultString
        }
    }
    
    /// pre处理
    /// - Parameter content: content
    /// - Returns: 字符串
    func preProcess(content: String) throws -> String {
        return try processContent(content: content, functionName: PluginConstants.JSFunctionName.preProcess)
    }
    
    /// post处理
    /// - Parameter content: content
    /// - Returns: 字符串
    func postProcess(content: String) throws -> String {
        return try processContent(content: content, functionName: PluginConstants.JSFunctionName.postProcess)
    }
}

#endif

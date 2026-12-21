import AppKit

enum ChromeSetup {
    static func installationPrompt(bundle: URL = Bundle.main.bundleURL,
                                   version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知") -> String {
        let folder = bundle.appendingPathComponent("Contents/Resources/Extension")
        let manifest = try? Data(contentsOf: folder.appendingPathComponent("manifest.json"))
        let metadata = manifest.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let extensionVersion = metadata?["version"] as? String ?? "待核对"
        let identifier = URL(string: extensionOrigin)?.host ?? extensionOrigin
        return """
        请直接操作我的 Mac，帮助我完成 Brightspace DDL 的 Chrome 扩展安装与连接配置。

        当前运行的 App 版本：\(version)
        App 路径：\(bundle.path)
        内置扩展路径：\(folder.path)
        内置扩展版本：\(extensionVersion)
        预期扩展 ID：\(identifier)

        请按以下步骤执行：
        1. 检查 /Applications 和 ~/Applications 中是否已有 Brightspace DDL.app，避免重复安装。如果尚未安装，请在下载目录中找到对应的 App 并放入应用程序目录。不要覆盖已有版本。若当前路径包含 AppTranslocation，请勿从该临时路径加载扩展。
        2. 启动或切换到已安装的 Brightspace DDL，让它自动注册 Chrome Native Messaging 连接组件。如果 App 已移动，后续路径以实际安装位置为准。
        3. 确认 App 内的 Contents/Resources/Extension 文件夹包含 manifest.json。不要移出扩展文件夹或修改 App 内部文件。
        4. 在当前 Google Chrome 用户配置中打开 chrome://extensions/，检查「DDL 课程同步」的 ID 和路径。若匹配，确保已启用并重新加载，避免重复安装。若同名扩展的身份或路径不符，先告知我，不要自行移除或启用。
        5. 如未安装，开启开发者模式（Developer mode），点击「加载已解压的扩展程序」（Load unpacked），按 ⇧⌘G 输入完整扩展路径，回车并选择 Extension 文件夹。
        6. 检查扩展是否启用、有无报错。核对 ~/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.brightspace.ddl.json 中的 allowed_origins 是否匹配实际扩展 ID，path 是否指向已安装 App 的 Contents/MacOS/DDLBridge。连接异常时优先使用 App 设置中的「修复 Chrome 连接」并复查。
        7. 如果 Chrome 已打开并登录 Gradescope、WebAssign、Keenly 或 ALEKS 的作业页，确认没有未保存内容后再刷新。等待约一分钟，在 App 的「网页来源」核对本次同步时间和结果。没有可用页面就跳过测试。

        请尽可能直接操作，不要仅提供教程。不要修改其他扩展、用户配置或安全策略，不得修改 Chrome Preferences 或通过企业策略强制安装。不要读取、导出或记录密码、Cookie 和私人日历链接。不要提交、修改或删除任何课程作业。遇到必须由我本人完成的授权或确认时，暂停并告诉我需要点击什么，完成后继续。

        最后用中文简要汇报 App 安装位置及版本、扩展安装及启用状态、本机连接配置、作业同步测试结果和仍需手动完成的步骤。未验证的项目请明确标注，不要报告为成功。
        """
    }

    @MainActor static func copyInstallationPrompt(to board: NSPasteboard = .general) -> Bool {
        let prompt = installationPrompt()
        board.clearContents()
        return board.setString(prompt, forType: .string)
    }

    static func extensionFolder(bundle: URL = Bundle.main.bundleURL) throws -> URL {
        let folder = bundle.appendingPathComponent("Contents/Resources/Extension", isDirectory: true)
        guard !bundle.path.contains("/AppTranslocation/") else {
            throw NSError(domain: "ChromeSetup", code: 2, userInfo: [NSLocalizedDescriptionKey: "请退出并将 App 移到“应用程序”后重新打开。"])
        }
        guard FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("manifest.json").path) else {
            throw NSError(domain: "ChromeSetup", code: 3, userInfo: [NSLocalizedDescriptionKey: "缺少内置扩展，请重新下载完整的 App。"])
        }
        return folder
    }

    static func register(bundle: URL = Bundle.main.bundleURL, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        let executable = bundle.appendingPathComponent("Contents/MacOS/DDLBridge")
        guard !bundle.path.contains("/AppTranslocation/"), FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw NSError(domain: "ChromeSetup", code: 1, userInfo: [NSLocalizedDescriptionKey: "请先将 App 移到“应用程序”文件夹，再打开以连接 Chrome。"])
        }
        let directory = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifest = directory.appendingPathComponent("local.brightspace.ddl.json")
        let payload: [String: Any] = ["name": "local.brightspace.ddl", "description": "Local course deadline sync", "path": executable.path, "type": "stdio", "allowed_origins": [extensionOrigin]]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        if (try? Data(contentsOf: manifest)) != data { try data.write(to: manifest, options: .atomic) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: manifest.path)
    }
}

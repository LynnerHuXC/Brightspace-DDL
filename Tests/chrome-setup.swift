import AppKit

@main struct ChromeSetupChecks {
    @MainActor static func main() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        if board.setString("probe", forType: .string) {
            precondition(ChromeSetup.copyInstallationPrompt(to: board))
            precondition(board.string(forType: .string) == ChromeSetup.installationPrompt())
            print("Clipboard round trip passed")
        } else {
            print("SKIP: macOS pasteboard service unavailable")
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let home = root.appendingPathComponent("User Home")
        for name in ["Applications/DDL.app", "Moved Apps/DDL.app"] {
            let bundle = root.appendingPathComponent(name)
            let executable = bundle.appendingPathComponent("Contents/MacOS/DDLBridge")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("test".utf8).write(to: executable)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            precondition((try? ChromeSetup.extensionFolder(bundle: bundle)) == nil)
            let folder = bundle.appendingPathComponent("Contents/Resources/Extension", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(#"{"version":"1.2.0"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
            let prompt = ChromeSetup.installationPrompt(bundle: bundle, version: "1.7")
            for value in [folder.path, "App 版本：1.7", "扩展版本：1.2.0", URL(string: extensionOrigin)!.host!, "chrome://extensions/", "修复 Chrome 连接"] {
                precondition(prompt.contains(value))
            }
            let located = try ChromeSetup.extensionFolder(bundle: bundle)
            precondition(located == folder)
            try ChromeSetup.register(bundle: bundle, home: home)
            let path = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts/local.brightspace.ddl.json")
            let value = try JSONSerialization.jsonObject(with: Data(contentsOf: path)) as! [String: Any]
            precondition(value["path"] as? String == executable.path)
            precondition(value["allowed_origins"] as? [String] == [extensionOrigin])
            let mode = try fm.attributesOfItem(atPath: path.path)[.posixPermissions] as! NSNumber
            precondition(mode.intValue == 0o600)
        }
        do {
            try ChromeSetup.register(bundle: root.appendingPathComponent("Missing.app"), home: home)
            fatalError("Missing bridge must fail")
        } catch { }
        print("Prompt and Chrome registration checks passed: custom path, moved app, origin, permissions, missing bridge")
    }
}

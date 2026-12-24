import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Use the property wrapper on command-line SDKs that omit the new State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct BrightspaceMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var item: NSStatusItem!
    private var popover: NSPopover!
    private var store: DeadlineStore!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        store = DeadlineStore()
        popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 470, height: 650)
        popover.contentViewController = NSHostingController(rootView: Dashboard(store: store))
        popover.appearance = NSAppearance(named: .darkAqua)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "calendar.badge.clock", accessibilityDescription: "Brightspace DDL")
        item.button?.imagePosition = .imageLeading
        item.button?.title = " DDL"
        item.button?.toolTip = "Brightspace DDL — 查看作业截止日期"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        store.onOpen = { [weak self] in self?.show() }
        store.onUpdate = { [weak self] in
            guard let self else { return }
            let count = upcoming(self.store.events, now: Date()).count
            self.item.button?.title = " DDL \(count)"
        }
        store.start()
        if !UserDefaults.standard.bool(forKey: "hasLaunched") || CommandLine.arguments.contains("--import-config") { show() }
        UserDefaults.standard.set(true, forKey: "hasLaunched")
    }
    @objc func toggle() { if popover.isShown { popover.performClose(nil) } else { show() } }
    func show() {
        guard let button = item?.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
}

struct FrostedPanel: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private enum PanelAppearance: String {
    case frosted, liquidGlass, solid

    var resolved: Self {
        if #available(macOS 26.0, *) { return self }
        return self == .liquidGlass ? .frosted : self
    }
}

struct Dashboard: View {
    @ObservedObject var store: DeadlineStore
    @AppStorage("panelAppearance") private var panelAppearance: PanelAppearance = .frosted
    @AppStorage("panelTransparency") private var transparency = 72.0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewState private var settings: Bool?
    @ViewState private var feed = ""
    @ViewState private var promptCopied: Bool?
    @ViewState private var copyAttempt = 0
    private let purple = Color(red: 0.70, green: 0.85, blue: 0.98)

    private var showsSettings: Bool {
        settings ?? (!store.configured && store.fetchedAt == nil && store.externalSources.isEmpty)
    }

    private var effectiveAppearance: PanelAppearance {
        reduceTransparency ? .solid : panelAppearance.resolved
    }

    private var backgroundTransparency: Double {
        transparency.isFinite ? min(100, max(0, transparency)) : 72
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if showsSettings { settingsView }
                    else { deadlinesView }
                    if let error = store.externalError { Text(error).font(.caption).foregroundStyle(.orange) }
                    if let error = store.errorMessage { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout) }
                    if let message = store.notificationMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.syncing ? "正在同步…" : store.localSnapshot ? "本地日历快照 · 不会自动更新" : store.configured ? "每小时自动同步" : "尚未连接日历").font(.caption)
                    Text(store.fetchedAt.map { "\(store.localSnapshot ? "导入" : "上次同步")：\(NYTime.display($0))" } ?? "尚未成功同步").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("刷新") { Task { await store.sync() } }.disabled(store.syncing)
                Button("退出") { NSApp.terminate(nil) }
            }.padding(20)
        }.frame(minWidth: 420, minHeight: 420)
            .background { panelBackground }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .preferredColorScheme(.dark)
            .tint(purple)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.clock").font(.title2).foregroundStyle(purple)
                .frame(width: 44, height: 44).background(.white.opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("DDL").font(.title2.bold())
                Text("纽约时间 · 每天 17:00 提醒").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { settings = !showsSettings } label: {
                Image(systemName: showsSettings ? "list.bullet" : "gearshape")
            }
            .help(showsSettings ? "返回截止日期" : "设置")
            .accessibilityLabel(showsSettings ? "返回截止日期" : "设置")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background {
            if #available(macOS 26.0, *), effectiveAppearance == .liquidGlass {
                Color.clear.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 12).padding(.top, 24).padding(.bottom, 12)
    }

    @ViewBuilder private var panelBackground: some View {
        if effectiveAppearance == .solid {
            Color(nsColor: .windowBackgroundColor)
        } else {
            Color(red: 0.30, green: 0.40, blue: 0.48)
                .opacity(1 - backgroundTransparency / 100)
                .overlay {
                    if effectiveAppearance == .liquidGlass {
                        LinearGradient(colors: [purple.opacity(0.14), .clear],
                                       startPoint: .topLeading, endPoint: .trailing)
                    }
                }
                .background { FrostedPanel() }
        }
    }

    @ViewBuilder private var deadlinesView: some View {
        let items = upcoming(store.events, now: store.clock)
        let urgent = items.filter { $0.hasExactDeadline && $0.deadline.timeIntervalSince(store.clock) <= 86400 }.count
        HStack(alignment: .firstTextBaseline) {
            Text("未来 7 天").font(.headline)
            Spacer()
            Text("\(items.count) 项截止日期").font(.subheadline).foregroundStyle(.secondary)
        }
        if store.externalSources.isEmpty { installButton }
        sourceStatus
        if store.localSnapshot {
            Text("这是手动导入的 .ics 快照。要自动获取新增作业和改期，请在设置中添加订阅链接。")
                .font(.caption).foregroundStyle(.orange)
        }
        if !store.notificationsAllowed {
            HStack {
                Label("开启通知以接收每日提醒", systemImage: "bell.badge")
                Spacer()
                Button("开启通知") { Task { await store.enableNotifications() } }
            }.font(.caption).padding(12).background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
        if urgent > 0 { Label("\(urgent) 项将在 24 小时内截止", systemImage: "clock.fill").font(.subheadline.bold()).foregroundStyle(.orange) }
        if items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "calendar").font(.largeTitle).foregroundStyle(purple)
                Text(store.fetchedAt == nil ? "正在获取你的日历" : "未来 7 天暂无日历收录的 DDL").font(.headline)
            }.frame(maxWidth: .infinity).padding(.vertical, 24)
        }
        ForEach(items) { event in eventRow(event) }
        if !store.recentChanges.isEmpty {
            Text("本次运行发现的更新").font(.headline)
            ForEach(store.recentChanges, id: \.current.id) { change in
                VStack(alignment: .leading, spacing: 4) {
                    Text(change.current.title).font(.subheadline.bold())
                    Text(change.previousDate.map { "\(NYTime.display($0)) → \(change.current.dateLabel)" } ?? "新增 · \(change.current.dateLabel)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        let submitted = store.events.filter { $0.submitted == true && $0.deadline >= store.clock }
        if !submitted.isEmpty {
            DisclosureGroup("已提交 / 已完成（不提醒）") { ForEach(submitted) { event in eventRow(event) } }
        }
        let others = store.events.filter { !$0.isDue && $0.deadline >= store.clock }.prefix(8)
        if !others.isEmpty {
            DisclosureGroup("其他日历事件（含考试）") { ForEach(Array(others)) { event in eventRow(event) } }
        }
        Text("仅包含已同步的平台项目，可能遗漏公告或教学大纲。Brightspace 和 WebAssign 不推断提交状态；网页中消失的旧项目保留待核实。")
            .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
    }

    private var sourceStatus: some View {
        DisclosureGroup("网页来源 · \(store.externalSources.count) 个连接") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Chrome 支持 Gradescope 作业页、WebAssign Home / My Assignments、Keenly Tasks 和 ALEKS Assignments。ALEKS 读取当前页面，作业有变动时请刷新网页。App 每分钟读取本机同步结果。")
                    .font(.caption).foregroundStyle(.secondary)
                if store.externalSources.isEmpty { Text("尚未连接：请加载配套 Chrome 扩展后刷新课程页面。").font(.caption).foregroundStyle(.orange) }
                ForEach(store.externalSources) { source in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(source.displayName) · \(source.course)").font(.caption.bold())
                        Text("\(source.events.count) 项 · 上次同步 \(NYTime.display(source.fetchedAt))").font(.caption)
                        if store.clock.timeIntervalSince(source.fetchedAt) > 7200 { Text("数据可能过期，请打开课程页面检查登录。").font(.caption).foregroundStyle(.orange) }
                        if let warning = source.warning { Text(warning).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }.padding(.vertical, 8)
        }
    }

    private func eventRow(_ event: CalendarEvent) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("\(event.sourceName) · \(event.course)").font(.caption).foregroundStyle(purple)
            Text(event.title.replacingOccurrences(of: " - Due", with: "")).font(.headline).fixedSize(horizontal: false, vertical: true)
            HStack {
                Label(event.dateLabel, systemImage: "clock").font(.caption)
                Spacer()
                if let url = event.url { Link("打开作业 ↗", destination: url).font(.caption) }
            }.foregroundStyle(.secondary)
            if event.submitted == true { Text("已提交 / 已完成 · 不再提醒").font(.caption).foregroundStyle(.green) }
            if let seen = event.observedAt, store.clock.timeIntervalSince(seen) > 7200 {
                Text("此项目上次确认：\(NYTime.display(seen))；请核实网站最新状态。").font(.caption).foregroundStyle(.orange)
            }
            if event.isDue && !event.allDay && event.submitted != true {
                let hours = max(0, Int(event.date.timeIntervalSince(store.clock) / 3600))
                Text(hours < 1 ? "不足 1 小时" : hours < 24 ? "还剩约 \(hours) 小时" : "还剩约 \(hours / 24) 天 \(hours % 24) 小时")
                    .font(.caption.bold()).foregroundStyle(hours < 24 ? Color.orange : Color.secondary)
            }
        }.padding(.vertical, 12).padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
    }

    private var installButton: some View {
        Button("安装 Chrome 扩展…") { ChromeInstaller.shared.show() }
            .buttonStyle(.borderedProminent)
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 16) {
            appearanceSettings
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Label("AI 辅助安装", systemImage: "sparkles").font(.headline)
                Text("把指令粘贴给能操作 Mac 的 AI 助手，让它安装 Chrome 扩展并检查连接。指令包含本机安装路径。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button {
                        promptCopied = ChromeSetup.copyInstallationPrompt()
                        copyAttempt += 1
                    } label: {
                        Label("复制安装指令", systemImage: "doc.on.doc")
                    }
                    if let copied = promptCopied {
                        Text(copied ? "已复制" : "复制失败，请重试")
                            .font(.caption).foregroundStyle(copied ? Color.green : Color.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(purple.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            .task(id: copyAttempt) {
                guard promptCopied != nil else { return }
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { return }
                promptCopied = nil
            }
            Text("同步其他课程平台").font(.headline)
            Text("Gradescope、WebAssign、Keenly 和 ALEKS 需要 Chrome 扩展。只用 Brightspace 可跳过，直接在下方连接日历。").font(.callout)
            HStack {
                installButton
                Button("修复 Chrome 连接") { store.setupChrome() }
            }
            Text(store.chromeSetupMessage).font(.caption).foregroundStyle(.secondary)
            Divider()
            sourceStatus
            Text("提醒设置").font(.headline)
            Text("每天纽约时间 17:00，汇总未来 7 天 DDL。电脑唤醒后会补同步，并补发当天错过的汇总。")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("登录 Mac 时自动启动", isOn: Binding(get: { store.loginEnabled }, set: { store.setLogin($0) }))
            HStack {
                Button(store.notificationsAllowed ? "发送测试通知" : "开启并测试通知") { Task { await store.testNotification() } }
                Text(store.notificationsAllowed ? "通知权限已开启" : "通知权限未开启").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Text(store.configured ? "更新日历订阅" : "连接 NYU Brightspace").font(.headline)
            Text("自动同步：在 Brightspace → Calendar → Subscribe 中复制显示的完整链接（不是点击 Download）。链接以 .ics?token=… 结尾，仅保存在本机钥匙串。").font(.caption).foregroundStyle(.secondary)
            SecureField("粘贴私人日历订阅链接", text: $feed)
                .textFieldStyle(.roundedBorder).accessibilityLabel("日历订阅链接")
            HStack {
                Button("保存并同步") { save(feed) }.disabled(feed.isEmpty)
                Button("导入 .ics 文件…") { importConfig() }.disabled(store.syncing)
            }
            Text("下载的 .ics 文件也可以导入查看和提醒，但只是快照，不会自动更新。").font(.caption).foregroundStyle(.secondary)
            if store.configured { Label("已连接 NYU 日历", systemImage: "checkmark.shield").foregroundStyle(.green).font(.caption) }
            Divider()
            Text("关闭窗口后仍在菜单栏运行；点击“退出”会停止同步和提醒。休眠、关机和专注模式可能延迟通知。").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var appearanceSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("外观", systemImage: "paintpalette").font(.headline)
            Picker("风格", selection: Binding(
                get: { panelAppearance.resolved },
                set: { panelAppearance = $0 }
            )) {
                Text("毛玻璃").tag(PanelAppearance.frosted)
                if #available(macOS 26.0, *) {
                    Text("Liquid Glass").tag(PanelAppearance.liquidGlass)
                }
                Text("纯色").tag(PanelAppearance.solid)
            }
            .pickerStyle(.segmented)

            HStack {
                Text("背景透明度")
                    .accessibilityHidden(true)
                Slider(value: Binding(
                    get: { backgroundTransparency },
                    set: { transparency = $0 }
                ), in: 0...100, step: 1) {
                    Text("背景透明度")
                }
                .labelsHidden()
                .accessibilityValue(Text("\(Int(backgroundTransparency))%"))
                Text("\(Int(backgroundTransparency))%")
                    .monospacedDigit().foregroundStyle(.secondary)
                    .frame(minWidth: 42, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .disabled(effectiveAppearance == .solid)

            if reduceTransparency {
                Text("macOS 已开启「减少透明度」，当前使用纯色背景。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func save(_ value: String) {
        do {
            try store.configure(value); feed = ""; settings = false
            Task { await store.enableNotifications(); await store.sync() }
        } catch { store.errorMessage = error.localizedDescription }
    }
    private func importConfig() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data, .json]
        panel.message = "选择 Brightspace 下载的 .ics 日历文件。文件导入是一次性快照，自动更新需填写订阅链接。"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                switch try CalendarImport.read(Data(contentsOf: url), fileExtension: url.pathExtension) {
                case .subscription(let value): save(value)
                case .snapshot(let events):
                    try store.importSnapshot(events); settings = false
                    Task { await store.enableNotifications(); await store.sync() }
                }
            } catch { store.errorMessage = "导入失败：\(error.localizedDescription)" }
        }
    }
}

// Keep the instructions visible when Chrome takes focus and the menu closes.
@MainActor
private final class ChromeInstaller {
    static let shared = ChromeInstaller()
    private let panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "DDL 课程同步 · Chrome 扩展安装助手"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }()

    func show() {
        do {
            let folder = try ChromeSetup.extensionFolder()
            try ChromeSetup.register()
            let host = NSHostingController(rootView: ChromeGuide(folder: folder))
            panel.contentViewController = host
            panel.setContentSize(host.view.fittingSize)
            panel.center()
            panel.makeKeyAndOrderFront(nil)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private struct ChromeGuide: View {
    let folder: URL
    @ViewState private var feedback = ""
    private let address = "chrome://extensions"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1   打开 Chrome 扩展管理页").font(.headline)
            Text("在 Chrome 按 ⌘L、⌘V，再按回车。").font(.callout)
            Button("复制 chrome://extensions 并打开 Chrome") {
                guard copy(address) else { return }
                guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
                    feedback = "未找到 Google Chrome，请先安装。"
                    return
                }
                feedback = "地址已复制，请粘贴到 Chrome 地址栏。"
                NSWorkspace.shared.openApplication(at: chrome, configuration: .init()) { _, error in
                    if error != nil {
                        DispatchQueue.main.async { feedback = "地址已复制，请手动打开 Chrome。" }
                    }
                }
            }.buttonStyle(.borderedProminent)
            Divider()
            Text("2   打开右上角的「开发者模式」").font(.headline)
            Text("将下面的文件夹拖到扩展管理页的空白处。")
            Label("Extension", systemImage: "folder.fill")
                .font(.title3.bold()).foregroundStyle(.blue)
                .frame(maxWidth: .infinity).padding(14)
                .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
                .onDrag { NSItemProvider(object: folder as NSURL) }
            Text("无法拖入？点击「加载已解压的扩展程序」(Load unpacked)，在选取窗口按 ⇧⌘G，粘贴下方按钮复制的路径，回车后点「选择」。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("复制扩展路径") {
                    if copy(folder.path) { feedback = "已复制 Extension 文件夹路径。" }
                }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            }
            Divider()
            Text("3   确认「DDL 课程同步」已启用").font(.headline)
            Text("刷新已登录的课程作业页，约一分钟后在 DDL 的「网页来源」查看同步结果。请保留 App 在原位置。").font(.callout)
            Text(feedback).font(.caption).foregroundStyle(.secondary).frame(minHeight: 18)
        }
        .padding(22).frame(width: 390).fixedSize(horizontal: false, vertical: true)
    }

    private func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(text, forType: .string) else {
            feedback = "复制失败，请重试。"
            return false
        }
        return true
    }
}

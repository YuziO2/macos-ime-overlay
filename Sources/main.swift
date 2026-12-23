import AppKit
import Carbon
import CoreGraphics
import Foundation
import ImageIO

// MARK: - Constants

let kAppBundleID = "com.yuzi.macos-ime-overlay"
let kOpenSettingsNotification = Notification.Name("com.yuzi.macos-ime-overlay.openSettings")
let kLaunchAgentLabel = "com.yuzi.macos-ime-overlay"

// MARK: - Persistent Config (~/.config/macos-ime-overlay/config.json)

struct AppConfig: Codable, Equatable {
    var imageDir: String
    var maxSize: Double
    var intervalMinutes: Double
    var offsetX: Double
    var offsetY: Double
    var enabled: Bool

    static let configDirURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/macos-ime-overlay", isDirectory: true)
    static let configFileURL: URL = configDirURL.appendingPathComponent("config.json")
    static let defaultImagesDirURL: URL = configDirURL.appendingPathComponent("images", isDirectory: true)

    static func defaultConfig() -> AppConfig {
        AppConfig(
            imageDir: "~/.config/macos-ime-overlay/images",
            maxSize: 160,
            intervalMinutes: 15,
            offsetX: 4,
            offsetY: 0,
            enabled: true
        )
    }

    var resolvedImageDirURL: URL {
        URL(fileURLWithPath: (imageDir as NSString).expandingTildeInPath, isDirectory: true)
    }

    static func ensureDefaultAssetsAndConfig() {
        let fm = FileManager.default
        try? fm.createDirectory(at: configDirURL, withIntermediateDirectories: true)

        // Seed ~/.config/macos-ime-overlay/images with bundled sample assets on first run
        if !fm.fileExists(atPath: defaultImagesDirURL.path) {
            try? fm.createDirectory(at: defaultImagesDirURL, withIntermediateDirectories: true)
            let candidateAssetDirs: [URL?] = [
                Bundle.main.resourceURL?.appendingPathComponent("assets", isDirectory: true),
                URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                    .appendingPathComponent("assets", isDirectory: true)
            ]
            for dirOpt in candidateAssetDirs {
                guard let srcDir = dirOpt,
                      let files = try? fm.contentsOfDirectory(at: srcDir, includingPropertiesForKeys: nil),
                      !files.isEmpty else { continue }
                for file in files where !file.lastPathComponent.hasPrefix(".") {
                    let dst = defaultImagesDirURL.appendingPathComponent(file.lastPathComponent)
                    if !fm.fileExists(atPath: dst.path) {
                        try? fm.copyItem(at: file, to: dst)
                    }
                }
                break
            }
        }

        if !fm.fileExists(atPath: configFileURL.path) {
            let def = defaultConfig()
            try? def.save()
        }
    }

    static func load() -> AppConfig {
        ensureDefaultAssetsAndConfig()
        guard let data = try? Data(contentsOf: configFileURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return defaultConfig()
        }
        return decoded
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.configDirURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: Self.configFileURL, options: .atomic)
    }
}

struct LaunchOptions {
    var debug = false
    var openSettings = false
    var overrideImageDir: String?
    var overrideSize: Double?
    var overrideInterval: Double?
    var overrideOffsetX: Double?
    var overrideOffsetY: Double?

    static func parse() -> LaunchOptions {
        var opts = LaunchOptions()
        let args = CommandLine.arguments
        var i = 1
        while i < args.count {
            switch args[i] {
            case "--debug":
                opts.debug = true
            case "--settings":
                opts.openSettings = true
            case "--image-dir", "-d":
                if i + 1 < args.count {
                    opts.overrideImageDir = args[i + 1]
                    i += 1
                }
            case "--size", "-s":
                if i + 1 < args.count, let v = Double(args[i + 1]) {
                    opts.overrideSize = v
                    i += 1
                }
            case "--interval", "-i":
                if i + 1 < args.count, let v = Double(args[i + 1]) {
                    opts.overrideInterval = v
                    i += 1
                }
            case "--offset-x", "-x":
                if i + 1 < args.count, let v = Double(args[i + 1]) {
                    opts.overrideOffsetX = v
                    i += 1
                }
            case "--offset-y", "-y":
                if i + 1 < args.count, let v = Double(args[i + 1]) {
                    opts.overrideOffsetY = v
                    i += 1
                }
            case "--help", "-h":
                print("""
                IMEOverlay - macOS native IME candidate bar transparent overlay

                Config file: ~/.config/macos-ime-overlay/config.json
                Re-opening IMEOverlay.app while already running opens the Settings window.

                Options:
                  --settings               Open Settings window on launch
                  -d, --image-dir <path>   Override overlay image directory
                  -s, --size <pt>          Override max logical size in points
                  -i, --interval <min>     Override random switch interval in minutes
                  -x, --offset-x <pt>      Override horizontal offset from candidate bar
                  -y, --offset-y <pt>      Override vertical offset from candidate bar
                  --debug                  Print tracking debug logs
                """)
                exit(0)
            default:
                break
            }
            i += 1
        }
        return opts
    }

    func apply(to config: inout AppConfig) {
        if let v = overrideImageDir { config.imageDir = v }
        if let v = overrideSize { config.maxSize = max(16, min(1024, v)) }
        if let v = overrideInterval { config.intervalMinutes = max(0, v) }
        if let v = overrideOffsetX { config.offsetX = v }
        if let v = overrideOffsetY { config.offsetY = v }
    }
}

// MARK: - LaunchAgent Helper (Login Auto-Start)

enum LaunchAgentManager {
    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(kLaunchAgentLabel).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enable: Bool) {
        let fm = FileManager.default
        if enable {
            let executablePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let dict: [String: Any] = [
                "Label": kLaunchAgentLabel,
                "ProgramArguments": [executablePath],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive"
            ]
            try? fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }
}

// MARK: - Candidate Window Detection (SCIM / TCIM / Kotoeri + ViewBridge Hosting)

struct CandidateWindowInfo: Equatable {
    let windowNumber: Int
    let ownerPID: Int
    let bundleID: String
    let layer: Int
    let cgBounds: CGRect
}

final class IMEWindowTracker {
    private let selfPID = Int(ProcessInfo.processInfo.processIdentifier)
    private var bundleIDCache: [Int: String] = [:]
    private let cacheResetLimit = 256
    private var lockedWindowNumber: Int?

    private let ignoredHostBundles: Set<String> = [
        "com.apple.dock",
        "com.apple.notificationcenterui",
        "com.apple.controlcenter",
        "com.apple.Spotlight",
        "com.apple.MenuBarAgent"
    ]

    private func bundleID(for pid: Int) -> String {
        if let cached = bundleIDCache[pid] {
            return cached
        }
        if bundleIDCache.count > cacheResetLimit {
            bundleIDCache.removeAll(keepingCapacity: true)
        }
        let id = NSRunningApplication(processIdentifier: pid_t(pid))?.bundleIdentifier ?? ""
        bundleIDCache[pid] = id
        return id
    }

    func currentInputSourceID() -> String {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID) else {
            return ""
        }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }

    func isNativeIMEActive() -> Bool {
        currentInputSourceID().hasPrefix("com.apple.inputmethod.")
    }

    private func rectsMatch(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 2.0) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance &&
        abs(a.origin.y - b.origin.y) <= tolerance &&
        abs(a.size.width - b.size.width) <= tolerance &&
        abs(a.size.height - b.size.height) <= tolerance
    }

    func findVisibleCandidateWindow() -> CandidateWindowInfo? {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            lockedWindowNumber = nil
            return nil
        }

        var imeWindows: [(info: CandidateWindowInfo, isOnscreen: Bool)] = []
        var onscreenHosts: [CandidateWindowInfo] = []

        for item in list {
            guard let pid = item[kCGWindowOwnerPID as String] as? Int, pid != selfPID else { continue }
            let layer = item[kCGWindowLayer as String] as? Int ?? 0
            guard layer >= 1 else { continue }

            let alpha = item[kCGWindowAlpha as String] as? Double ?? 1.0
            guard alpha > 0.01 else { continue }

            var rect = CGRect.zero
            guard let boundsDict = item[kCGWindowBounds as String] as? NSDictionary,
                  CGRectMakeWithDictionaryRepresentation(boundsDict, &rect) else {
                continue
            }
            guard rect.width >= 40, rect.height >= 18 else { continue }

            let number = item[kCGWindowNumber as String] as? Int ?? 0
            let isOnscreen = (item[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let bid = bundleID(for: pid)

            let info = CandidateWindowInfo(
                windowNumber: number,
                ownerPID: pid,
                bundleID: bid,
                layer: layer,
                cgBounds: rect
            )

            if bid.hasPrefix("com.apple.inputmethod.") {
                imeWindows.append((info, isOnscreen))
            } else if isOnscreen {
                let ownerName = item[kCGWindowOwnerName as String] as? String ?? ""
                if ownerName != "Window Server" && !ignoredHostBundles.contains(bid) {
                    onscreenHosts.append(info)
                }
            }
        }

        // Priority 1: Direct onscreen IME candidate window
        if let direct = imeWindows.first(where: { $0.isOnscreen })?.info {
            lockedWindowNumber = direct.windowNumber
            return direct
        }

        // Priority 2: ViewBridge / RemoteView hosted candidate window in active app
        for host in onscreenHosts {
            if imeWindows.contains(where: { ime in
                abs(host.layer - ime.info.layer) <= 4 && rectsMatch(host.cgBounds, ime.info.cgBounds)
            }) {
                lockedWindowNumber = host.windowNumber
                return host
            }
        }

        // Priority 3: Anti-flicker lock during live resize
        if let locked = lockedWindowNumber,
           !imeWindows.isEmpty,
           let stillVisible = onscreenHosts.first(where: { $0.windowNumber == locked }) {
            return stillVisible
        }

        lockedWindowNumber = nil
        return nil
    }
}

// MARK: - Overlay Panel (Non-activating, Click-through, High-DPI)

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private let imageView = NSImageView(frame: NSRect(x: 0, y: 0, width: 160, height: 160))

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 160, height: 160),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.hidesOnDeactivate = false
        self.isFloatingPanel = true
        self.animationBehavior = .none
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.autoresizingMask = [.width, .height]
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = imageView
    }

    func setOverlayImage(_ cgImage: CGImage, logicalSize: CGSize) {
        let nsImage = NSImage(cgImage: cgImage, size: logicalSize)
        imageView.image = nsImage
        imageView.frame = NSRect(origin: .zero, size: logicalSize)
        self.setContentSize(logicalSize)
        self.invalidateShadow()
    }
}

// MARK: - Random Image Manager

struct LoadedOverlayImage {
    let url: URL
    let cgImage: CGImage
    let logicalSize: CGSize
}

final class OverlayImageManager {
    var directory: URL
    var maxSize: CGFloat
    private let supportedExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "bmp"]
    private(set) var current: LoadedOverlayImage?

    init(directory: URL, maxSize: CGFloat) {
        self.directory = directory
        self.maxSize = maxSize
    }

    func listImageURLs() -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items.filter { url in
            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { return false }
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            return isFile
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    @discardableResult
    func selectRandomImage(allowSame: Bool = false) -> LoadedOverlayImage? {
        var candidates = listImageURLs()
        guard !candidates.isEmpty else {
            current = nil
            return nil
        }
        if !allowSame, candidates.count > 1, let curURL = current?.url {
            candidates.removeAll { $0 == curURL }
        }
        guard let picked = candidates.randomElement() else { return nil }
        return loadImage(at: picked)
    }

    @discardableResult
    func reloadCurrentSize() -> LoadedOverlayImage? {
        guard let curURL = current?.url else {
            return selectRandomImage(allowSame: true)
        }
        return loadImage(at: curURL)
    }

    private func loadImage(at url: URL) -> LoadedOverlayImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let pw = CGFloat(cgImage.width)
        let ph = CGFloat(cgImage.height)
        guard pw > 0, ph > 0 else { return nil }

        let logicalSize: CGSize
        if pw >= ph {
            let h = max(1, (maxSize * ph / pw).rounded())
            logicalSize = CGSize(width: maxSize, height: h)
        } else {
            let w = max(1, (maxSize * pw / ph).rounded())
            logicalSize = CGSize(width: w, height: maxSize)
        }

        let loaded = LoadedOverlayImage(url: url, cgImage: cgImage, logicalSize: logicalSize)
        self.current = loaded
        return loaded
    }
}

// MARK: - Settings Window (Shown only when user re-opens IMEOverlay.app)

@MainActor
final class SettingsWindowController: NSWindowController {
    private let onApply: (AppConfig) -> Void
    private let onSwitchImage: () -> Void
    private let onQuit: () -> Void

    private let dirField = NSTextField()
    private let sizeField = NSTextField()
    private let intervalField = NSTextField()
    private let offsetXField = NSTextField()
    private let offsetYField = NSTextField()
    private let enabledCheck = NSButton(checkboxWithTitle: "启用候选栏透明图片", target: nil, action: nil)
    private let launchAtLoginCheck = NSButton(checkboxWithTitle: "登录时自动启动", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")

    init(
        onApply: @escaping (AppConfig) -> Void,
        onSwitchImage: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.onApply = onApply
        self.onSwitchImage = onSwitchImage
        self.onQuit = onQuit

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 325),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.title = "IMEOverlay 设置"
        win.isReleasedWhenClosed = false
        win.center()

        super.init(window: win)
        buildUI(in: win)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func buildUI(in win: NSWindow) {
        let root = NSView(frame: win.contentView!.bounds)
        root.autoresizingMask = [.width, .height]
        win.contentView = root

        func addLabel(_ text: String, frame: NSRect) {
            let label = NSTextField(labelWithString: text)
            label.frame = frame
            label.alignment = .right
            label.font = NSFont.systemFont(ofSize: 13)
            root.addSubview(label)
        }

        // Row 1: Image directory
        addLabel("图片目录:", frame: NSRect(x: 16, y: 274, width: 92, height: 22))
        dirField.frame = NSRect(x: 116, y: 273, width: 248, height: 24)
        dirField.placeholderString = "~/.config/macos-ime-overlay/images"
        root.addSubview(dirField)

        let browseBtn = NSButton(title: "选择...", target: self, action: #selector(browseFolder))
        browseBtn.bezelStyle = .rounded
        browseBtn.frame = NSRect(x: 370, y: 270, width: 64, height: 30)
        root.addSubview(browseBtn)

        let revealBtn = NSButton(title: "打开", target: self, action: #selector(openFolderInFinder))
        revealBtn.bezelStyle = .rounded
        revealBtn.frame = NSRect(x: 432, y: 270, width: 48, height: 30)
        root.addSubview(revealBtn)

        // Row 2: Size & Interval
        addLabel("最大尺寸 (pt):", frame: NSRect(x: 16, y: 234, width: 92, height: 22))
        sizeField.frame = NSRect(x: 116, y: 233, width: 80, height: 24)
        root.addSubview(sizeField)

        addLabel("切换间隔 (分):", frame: NSRect(x: 215, y: 234, width: 96, height: 22))
        intervalField.frame = NSRect(x: 318, y: 233, width: 80, height: 24)
        root.addSubview(intervalField)

        // Row 3: Offsets
        addLabel("水平偏移 X:", frame: NSRect(x: 16, y: 194, width: 92, height: 22))
        offsetXField.frame = NSRect(x: 116, y: 193, width: 80, height: 24)
        root.addSubview(offsetXField)

        addLabel("垂直偏移 Y:", frame: NSRect(x: 215, y: 194, width: 96, height: 22))
        offsetYField.frame = NSRect(x: 318, y: 193, width: 80, height: 24)
        root.addSubview(offsetYField)

        // Row 4: Checkboxes
        enabledCheck.frame = NSRect(x: 116, y: 152, width: 180, height: 22)
        root.addSubview(enabledCheck)

        launchAtLoginCheck.frame = NSRect(x: 300, y: 152, width: 160, height: 22)
        root.addSubview(launchAtLoginCheck)

        // Row 5: Status info + Switch Now
        statusLabel.frame = NSRect(x: 24, y: 108, width: 442, height: 32)
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        root.addSubview(statusLabel)

        let hint = NSTextField(labelWithString: "提示：关闭此窗口后应用将在后台静默运行（不占顶部菜单栏与程序坞）。\n如需再次调整设置，重新打开 IMEOverlay.app 或编辑 ~/.config/macos-ime-overlay/config.json。")
        hint.frame = NSRect(x: 24, y: 64, width: 446, height: 36)
        hint.font = NSFont.systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        root.addSubview(hint)

        // Bottom buttons
        let quitBtn = NSButton(title: "退出应用", target: self, action: #selector(handleQuit))
        quitBtn.bezelStyle = .rounded
        quitBtn.frame = NSRect(x: 20, y: 18, width: 90, height: 30)
        root.addSubview(quitBtn)

        let switchBtn = NSButton(title: "立即换一张", target: self, action: #selector(handleSwitch))
        switchBtn.bezelStyle = .rounded
        switchBtn.frame = NSRect(x: 256, y: 18, width: 100, height: 30)
        root.addSubview(switchBtn)

        let saveBtn = NSButton(title: "保存并应用", target: self, action: #selector(handleSave))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.frame = NSRect(x: 364, y: 18, width: 106, height: 30)
        root.addSubview(saveBtn)
    }

    func sync(config: AppConfig, currentImageName: String?, totalImages: Int) {
        dirField.stringValue = config.imageDir
        sizeField.stringValue = formatNumber(config.maxSize)
        intervalField.stringValue = formatNumber(config.intervalMinutes)
        offsetXField.stringValue = formatNumber(config.offsetX)
        offsetYField.stringValue = formatNumber(config.offsetY)
        enabledCheck.state = config.enabled ? .on : .off
        launchAtLoginCheck.state = LaunchAgentManager.isEnabled ? .on : .off
        updateStatus(currentImageName: currentImageName, totalImages: totalImages)
    }

    func updateStatus(currentImageName: String?, totalImages: Int) {
        if let name = currentImageName {
            statusLabel.stringValue = "当前图片：\(name)（目录共 \(totalImages) 张可用图片）"
        } else {
            statusLabel.stringValue = "当前目录未找到图片（支持 PNG / JPG / WebP / BMP）"
        }
    }

    private func formatNumber(_ v: Double) -> String {
        v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(v)
    }

    @objc private func browseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择图片目录"
        let currentURL = URL(fileURLWithPath: (dirField.stringValue as NSString).expandingTildeInPath)
        if FileManager.default.fileExists(atPath: currentURL.path) {
            panel.directoryURL = currentURL
        }
        if panel.runModal() == .OK, let url = panel.url {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            if url.path.hasPrefix(home + "/") {
                dirField.stringValue = "~" + url.path.dropFirst(home.count)
            } else {
                dirField.stringValue = url.path
            }
        }
    }

    @objc private func openFolderInFinder() {
        let path = (dirField.stringValue as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(url)
    }

    @objc private func handleSwitch() {
        onSwitchImage()
    }

    @objc private func handleSave() {
        let newCfg = AppConfig(
            imageDir: dirField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            maxSize: max(16, min(1024, Double(sizeField.stringValue) ?? 160)),
            intervalMinutes: max(0, Double(intervalField.stringValue) ?? 15),
            offsetX: Double(offsetXField.stringValue) ?? 4,
            offsetY: Double(offsetYField.stringValue) ?? 0,
            enabled: enabledCheck.state == .on
        )
        LaunchAgentManager.setEnabled(launchAtLoginCheck.state == .on)
        onApply(newCfg)
    }

    @objc private func handleQuit() {
        onQuit()
    }
}

// MARK: - App Controller (Headless / Zero Menu Bar Clutter)

@MainActor
final class OverlayController: NSObject, NSApplicationDelegate {
    private let launchOptions: LaunchOptions
    private var config: AppConfig
    private let tracker = IMEWindowTracker()
    private let imageManager: OverlayImageManager
    private let panel = OverlayPanel()
    private var settingsController: SettingsWindowController?

    private var isPanelVisible = false
    private var lastCandidate: CandidateWindowInfo?
    private var lastVisibleDate = Date.distantPast
    private var lastEventDate = Date.distantPast
    private var lastConfigMtime: Date?

    private var pollTimer: DispatchSourceTimer?
    private var currentPollIntervalMs: Int = 0
    private var randomSwitchTimer: Timer?
    private var configWatchTimer: Timer?
    private var keyMonitor: Any?

    init(launchOptions: LaunchOptions) {
        self.launchOptions = launchOptions
        var cfg = AppConfig.load()
        launchOptions.apply(to: &cfg)
        self.config = cfg
        self.imageManager = OverlayImageManager(
            directory: cfg.resolvedImageDirURL,
            maxSize: CGFloat(cfg.maxSize)
        )
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        lastConfigMtime = currentConfigMtime()
        loadInitialImage()
        resetRandomSwitchTimer()

        // Optional: if Accessibility permission is granted, global keyDown wakes burst tracking immediately
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] _ in
            Task { @MainActor in
                self?.lastEventDate = Date()
                self?.schedulePoll(intervalMs: 16)
            }
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleInputSourceChanged),
            name: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil
        )

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleOpenSettingsNotification),
            name: kOpenSettingsNotification,
            object: nil
        )

        // Hot-reload config.json when edited externally
        configWatchTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.reloadConfigIfModified()
            }
        }

        if launchOptions.debug {
            print("IMEOverlay started (stealth mode, no menu bar icon).")
            print("  Config    : \(AppConfig.configFileURL.path)")
            print("  Image dir : \(config.resolvedImageDirURL.path)")
            print("  Max size  : \(Int(config.maxSize)) pt")
            print("  Offset    : x=\(Int(config.offsetX)), y=\(Int(config.offsetY))")
            print("  Interval  : \(config.intervalMinutes) min")
            fflush(stdout)
        }

        schedulePoll(intervalMs: 50)

        if launchOptions.openSettings {
            showSettingsWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.cancel()
        randomSwitchTimer?.invalidate()
        configWatchTimer?.invalidate()
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
        }
    }

    private func currentConfigMtime() -> Date? {
        try? FileManager.default.attributesOfItem(atPath: AppConfig.configFileURL.path)[.modificationDate] as? Date
    }

    private func reloadConfigIfModified() {
        guard let mtime = currentConfigMtime(), mtime != lastConfigMtime else { return }
        lastConfigMtime = mtime
        var reloaded = AppConfig.load()
        launchOptions.apply(to: &reloaded)
        if reloaded != config {
            applyConfig(reloaded, persist: false)
        }
    }

    private func loadInitialImage() {
        if let loaded = imageManager.selectRandomImage(allowSame: true) {
            panel.setOverlayImage(loaded.cgImage, logicalSize: loaded.logicalSize)
            if launchOptions.debug {
                print("Loaded image: \(loaded.url.lastPathComponent) logical=\(Int(loaded.logicalSize.width))x\(Int(loaded.logicalSize.height))")
                fflush(stdout)
            }
        } else {
            hideOverlay()
        }
    }

    private func resetRandomSwitchTimer() {
        randomSwitchTimer?.invalidate()
        randomSwitchTimer = nil
        guard config.intervalMinutes > 0 else { return }
        randomSwitchTimer = Timer.scheduledTimer(withTimeInterval: config.intervalMinutes * 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.switchImageNow()
            }
        }
    }

    private func applyConfig(_ newConfig: AppConfig, persist: Bool) {
        let dirChanged = newConfig.resolvedImageDirURL != config.resolvedImageDirURL
        let sizeChanged = newConfig.maxSize != config.maxSize
        let intervalChanged = newConfig.intervalMinutes != config.intervalMinutes

        config = newConfig
        if persist {
            try? config.save()
            lastConfigMtime = currentConfigMtime()
        }

        imageManager.directory = config.resolvedImageDirURL
        imageManager.maxSize = CGFloat(config.maxSize)

        if dirChanged {
            if let loaded = imageManager.selectRandomImage(allowSame: true) {
                panel.setOverlayImage(loaded.cgImage, logicalSize: loaded.logicalSize)
            } else {
                hideOverlay()
            }
        } else if sizeChanged {
            if let loaded = imageManager.reloadCurrentSize() {
                panel.setOverlayImage(loaded.cgImage, logicalSize: loaded.logicalSize)
            }
        }

        if intervalChanged {
            resetRandomSwitchTimer()
        }

        if !config.enabled {
            hideOverlay()
        } else if isPanelVisible, let cand = lastCandidate {
            positionPanel(relativeTo: cand, forceOrderFront: false)
        }

        settingsController?.sync(
            config: config,
            currentImageName: imageManager.current?.url.lastPathComponent,
            totalImages: imageManager.listImageURLs().count
        )
    }

    private func switchImageNow() {
        if let loaded = imageManager.selectRandomImage() {
            panel.setOverlayImage(loaded.cgImage, logicalSize: loaded.logicalSize)
            if isPanelVisible, let cand = lastCandidate {
                positionPanel(relativeTo: cand, forceOrderFront: false)
            }
            settingsController?.updateStatus(
                currentImageName: loaded.url.lastPathComponent,
                totalImages: imageManager.listImageURLs().count
            )
            if launchOptions.debug {
                print("Switched image: \(loaded.url.lastPathComponent)")
                fflush(stdout)
            }
        }
    }

    @objc private func handleOpenSettingsNotification() {
        showSettingsWindow()
    }

    private func showSettingsWindow() {
        if settingsController == nil {
            settingsController = SettingsWindowController(
                onApply: { [weak self] newCfg in
                    self?.applyConfig(newCfg, persist: true)
                },
                onSwitchImage: { [weak self] in
                    self?.switchImageNow()
                },
                onQuit: {
                    NSApplication.shared.terminate(nil)
                }
            )
        }
        settingsController?.sync(
            config: config,
            currentImageName: imageManager.current?.url.lastPathComponent,
            totalImages: imageManager.listImageURLs().count
        )
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsController?.showWindow(nil)
        settingsController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func handleInputSourceChanged() {
        lastEventDate = Date()
        if tracker.isNativeIMEActive() {
            schedulePoll(intervalMs: 33)
        } else {
            hideOverlay()
            schedulePoll(intervalMs: 400)
        }
    }

    private func schedulePoll(intervalMs: Int) {
        guard intervalMs != currentPollIntervalMs else { return }
        currentPollIntervalMs = intervalMs
        pollTimer?.cancel()

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(max(1, intervalMs / 4))
        )
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        timer.resume()
        pollTimer = timer
    }

    private func tick() {
        guard config.enabled, imageManager.current != nil else {
            hideOverlay()
            schedulePoll(intervalMs: 500)
            return
        }

        if let candidate = tracker.findVisibleCandidateWindow() {
            lastVisibleDate = Date()
            if candidate != lastCandidate || !isPanelVisible {
                lastCandidate = candidate
                positionPanel(relativeTo: candidate, forceOrderFront: !isPanelVisible)
                if launchOptions.debug {
                    print("TRACK id=\(candidate.windowNumber) bundle=\(candidate.bundleID) layer=\(candidate.layer) cg=(\(Int(candidate.cgBounds.origin.x)),\(Int(candidate.cgBounds.origin.y)) \(Int(candidate.cgBounds.width))x\(Int(candidate.cgBounds.height)))")
                    fflush(stdout)
                }
            }
            schedulePoll(intervalMs: 16)
        } else {
            if isPanelVisible {
                hideOverlay()
                if launchOptions.debug {
                    print("HIDE")
                    fflush(stdout)
                }
            }
            let now = Date()
            if now.timeIntervalSince(lastVisibleDate) < 2.0 || now.timeIntervalSince(lastEventDate) < 1.5 {
                schedulePoll(intervalMs: 25)
            } else if tracker.isNativeIMEActive() {
                schedulePoll(intervalMs: 60)
            } else {
                schedulePoll(intervalMs: 400)
            }
        }
    }

    private func hideOverlay() {
        if isPanelVisible {
            panel.orderOut(nil)
            isPanelVisible = false
            lastCandidate = nil
        }
    }

    private func primaryScreenHeight() -> CGFloat {
        if let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) {
            return primary.frame.height
        }
        return CGDisplayBounds(CGMainDisplayID()).height
    }

    private func positionPanel(relativeTo candidate: CandidateWindowInfo, forceOrderFront: Bool) {
        guard let loaded = imageManager.current else { return }

        let mainH = primaryScreenHeight()
        let cg = candidate.cgBounds
        let panelFrame = CGRect(
            x: cg.origin.x,
            y: mainH - cg.origin.y - cg.height,
            width: cg.width,
            height: cg.height
        )

        let overlayW = loaded.logicalSize.width
        let overlayH = loaded.logicalSize.height
        let offsetX = CGFloat(config.offsetX)
        let offsetY = CGFloat(config.offsetY)

        var x = panelFrame.maxX + offsetX
        var y = panelFrame.minY + offsetY

        let center = CGPoint(x: panelFrame.midX, y: panelFrame.midY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main {
            let visible = screen.frame
            if x + overlayW > visible.maxX {
                // Insufficient space on the right: place above the right end of the candidate bar
                // so it neither clips off-screen nor covers typed text on the left.
                x = max(visible.minX, visible.maxX - overlayW - 4)
                let aboveY = panelFrame.maxY + 4 + offsetY
                if aboveY + overlayH <= visible.maxY {
                    y = aboveY
                } else {
                    let belowY = panelFrame.minY - overlayH - 4
                    y = belowY >= visible.minY ? belowY : (visible.maxY - overlayH)
                }
            }
            if y + overlayH > visible.maxY {
                y = visible.maxY - overlayH
            }
            if y < visible.minY {
                y = visible.minY
            }
        }

        let targetLevel = NSWindow.Level(rawValue: max(candidate.layer + 1, Int(CGWindowLevelForKey(.statusWindow))))
        if panel.level != targetLevel {
            panel.level = targetLevel
        }

        let targetFrame = CGRect(x: x.rounded(), y: y.rounded(), width: overlayW, height: overlayH)
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: true)
        }

        if forceOrderFront || !isPanelVisible {
            panel.orderFrontRegardless()
            isPanelVisible = true
        }
    }
}

// MARK: - Main Entry (Single Instance Check)

let launchOptions = LaunchOptions.parse()

// If another instance of IMEOverlay.app is already running, ask it to open Settings and exit cleanly
let myPID = ProcessInfo.processInfo.processIdentifier
let others = NSRunningApplication.runningApplications(withBundleIdentifier: kAppBundleID)
    .filter { $0.processIdentifier != myPID }
if !others.isEmpty {
    DistributedNotificationCenter.default().postNotificationName(
        kOpenSettingsNotification,
        object: nil,
        userInfo: nil,
        deliverImmediately: true
    )
    usleep(120_000)
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = OverlayController(launchOptions: launchOptions)
    app.delegate = controller
    app.run()
}

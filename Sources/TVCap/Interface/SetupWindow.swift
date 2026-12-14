import AVFoundation
import AppKit

final class SetupWindow: NSWindowController {
  private weak var app: AppDelegate?
  private let list = NSStackView()
  private let problem = textLabel("", size: 12, color: .secondaryLabelColor)

  init(app: AppDelegate) {
    self.app = app
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Set Up TVCap"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    super.init(window: window)

    let title = textLabel("TVCap can’t reach \(Source.deviceName) yet", size: 17, weight: .semibold)
    problem.maximumNumberOfLines = 3
    problem.preferredMaxLayoutWidth = 460
    list.orientation = .vertical
    list.alignment = .leading
    list.spacing = 14
    let retry = NSButton(title: "Try Again", target: self, action: #selector(retry))
    retry.keyEquivalent = "\r"
    let guide = NSButton(title: "Setup Guide", target: self, action: #selector(openGuide))
    let quit = NSButton(title: "Quit", target: NSApp, action: #selector(NSApplication.terminate(_:)))
    let buttons = NSStackView(views: [guide, NSView(), quit, retry])
    let stack = NSStackView(views: [title, problem, list, buttons])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 16
    stack.setCustomSpacing(6, after: title)
    stack.setCustomSpacing(22, after: list)
    buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
    stack.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 22, right: 28)
    pin(stack, in: window.contentView!)
  }

  required init?(coder: NSCoder) { fatalError() }

  func refresh() { if window?.isVisible == true { show(problem: problem.stringValue) } }

  func show(problem text: String) {
    problem.stringValue = text
    list.arrangedSubviews.forEach { $0.removeFromSuperview() }
    let camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
    let devices = AppleTV.devices().map(\.localizedName)
    let venv = Prefs.atvIdentifiers[Source.deviceName] != nil
    list.addArrangedSubview(row(camera, "Camera access", camera ? "Granted." : "TVCap reads the AirPlay picture as a camera.",
                                fix: camera ? nil : ("Open Privacy Settings", #selector(openCameraSettings))))
    list.addArrangedSubview(row(!devices.isEmpty, "Apple TV paired with this Mac",
                                devices.isEmpty ? "Pair it once in Xcode › Window › Devices and Simulators, on the same network." : "Found: \(devices.joined(separator: ", ")).",
                                fix: devices.isEmpty ? ("Open Xcode", #selector(openXcode)) : nil))
    let named = devices.contains(Source.deviceName)
    list.addArrangedSubview(row(named, "Picture from “\(Source.deviceName)”",
                                named ? "Found." : devices.isEmpty ? "Waiting for the pairing above." : "Not found. Pick another Apple TV in Settings.",
                                fix: named || devices.isEmpty ? nil : ("Settings…", #selector(openSettings))))
    list.addArrangedSubview(row(venv, "Remote paired", venv ? "Paired." : "Pair once so TVCap can press buttons on the TV.",
                                fix: venv ? nil : ("Pair…", #selector(openPairing))))
    window?.center()
    showWindow(nil)
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func row(_ done: Bool, _ title: String, _ detail: String, fix: (String, Selector)?) -> NSView {
    let icon = NSImageView(image: NSImage(systemSymbolName: done ? "checkmark.circle.fill" : "circle.dashed", accessibilityDescription: nil)!)
    icon.symbolConfiguration = .init(pointSize: 17, weight: .medium)
    icon.contentTintColor = done ? .systemGreen : .tertiaryLabelColor
    let detailLabel = textLabel(detail, size: 12, color: .secondaryLabelColor)
    detailLabel.maximumNumberOfLines = 2
    detailLabel.preferredMaxLayoutWidth = 300
    let text = NSStackView(views: [textLabel(title, size: 13, weight: .semibold), detailLabel])
    text.orientation = .vertical
    text.alignment = .leading
    text.spacing = 2
    var views: [NSView] = [icon, text, NSView()]
    if let fix {
      let button = NSButton(title: fix.0, target: self, action: fix.1)
      button.controlSize = .small
      views.append(button)
    }
    let row = NSStackView(views: views)
    row.alignment = .top
    row.spacing = 12
    row.widthAnchor.constraint(equalToConstant: 464).isActive = true
    return row
  }

  @objc private func retry() {
    close()
    Source.deviceName = Launch.option("--device") ?? Prefs.deviceName
    app?.connect()
  }

  @objc private func openGuide() { NSWorkspace.shared.open(URL(string: "https://tvcap.pages.dev/#setup")!) }
  @objc private func openSettings() { app?.showSettings() }
  @objc private func openPairing() { app?.showPairing() }
  @objc private func openXcode() {
    if let xcode = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") { NSWorkspace.shared.open(xcode) }
  }
  @objc private func openCameraSettings() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
  }
}

extension AppDelegate {
  func showSetup(problem: String) {
    let controller = setup ?? SetupWindow(app: self)
    setup = controller
    controller.show(problem: problem)
  }
}

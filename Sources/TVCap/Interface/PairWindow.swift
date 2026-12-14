import AppKit

final class PairWindow: NSWindowController, NSTextFieldDelegate, NSWindowDelegate {
  private weak var app: AppDelegate?
  private let heading = textLabel("", size: 17, weight: .semibold)
  private let detail = textLabel("", size: 12, color: .secondaryLabelColor)
  private let code = NSTextField()
  private let spinner = NSProgressIndicator()
  private let pair = NSButton(title: "Pair", target: nil, action: nil)
  private var paired = false

  init(app: AppDelegate) {
    self.app = app
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 250), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Pair Remote"
    window.appearance = NSAppearance(named: .darkAqua)
    window.isReleasedWhenClosed = false
    super.init(window: window)
    window.delegate = self

    detail.maximumNumberOfLines = 3
    detail.preferredMaxLayoutWidth = 360
    detail.alignment = .center
    spinner.style = .spinning
    spinner.controlSize = .small
    code.font = .monospacedDigitSystemFont(ofSize: 30, weight: .medium)
    code.alignment = .center
    code.placeholderString = "0000"
    code.delegate = self
    code.setAccessibilityLabel("Code shown on the TV")
    code.widthAnchor.constraint(equalToConstant: 130).isActive = true
    pair.target = self
    pair.action = #selector(submitAction)
    pair.keyEquivalent = "\r"
    let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
    cancel.keyEquivalent = "\u{1b}"
    let buttons = NSStackView(views: [cancel, pair])
    let stack = NSStackView(views: [heading, detail, spinner, code, buttons])
    stack.orientation = .vertical
    stack.spacing = 12
    stack.setCustomSpacing(6, after: heading)
    stack.setCustomSpacing(18, after: code)
    stack.edgeInsets = NSEdgeInsets(top: 26, left: 30, bottom: 22, right: 30)
    pin(stack, in: window.contentView!)
  }

  required init?(coder: NSCoder) { fatalError() }

  func present() {
    window?.center()
    showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
    begin(note: nil)
  }

  private func begin(note: String?) {
    heading.stringValue = "Pair with \(Source.deviceName)"
    detail.stringValue = (note.map { $0 + " " } ?? "") + "Asking the TV for a code…"
    code.stringValue = ""
    code.isHidden = true
    pair.isEnabled = false
    spinner.isHidden = false
    spinner.startAnimation(nil)
    app?.remote.send("pair begin") { [weak self] reply in
      guard let self else { return }
      self.spinner.stopAnimation(nil)
      self.spinner.isHidden = true
      guard reply.hasPrefix("ok") else {
        self.detail.stringValue = "Couldn’t reach \(Source.deviceName): \(reply.replacingOccurrences(of: "error ", with: "")). Check the TV is awake and on this network, then close this window and try again."
        return
      }
      self.detail.stringValue = (note.map { $0 + " " } ?? "") + "Type the four-digit code showing on the TV."
      self.code.isHidden = false
      self.window?.makeFirstResponder(self.code)
    }
  }

  func controlTextDidChange(_ notification: Notification) {
    let digits = String(code.stringValue.filter(\.isNumber).prefix(4))
    if digits != code.stringValue { code.stringValue = digits }
    pair.isEnabled = digits.count == 4
  }

  func enter(_ digits: String, _ respond: @escaping (String) -> Void) {
    guard digits.count == 4, digits.allSatisfy(\.isNumber) else { return respond("error the code is four digits") }
    code.stringValue = digits
    submit(respond)
  }

  @objc private func submitAction() { submit { _ in } }

  private func submit(_ respond: @escaping (String) -> Void) {
    let digits = code.stringValue
    guard digits.count == 4 else { return respond("error the code is four digits") }
    pair.isEnabled = false
    code.isEnabled = false
    detail.stringValue = "Pairing…"
    app?.remote.send("pair pin \(digits)") { [weak self] reply in
      guard let self else { return respond("error the pairing window closed") }
      self.code.isEnabled = true
      let parts = reply.split(separator: " ")
      guard parts.count == 2, parts[0] == "ok" else {
        respond("error That code didn't match.")
        return self.begin(note: "That code didn’t match.")
      }
      respond("ok")
      self.paired = true
      Prefs.atvIdentifiers[Source.deviceName] = String(parts[1])
      self.app?.remote.restart()
      self.close()
      self.app?.flash("Remote paired with \(Source.deviceName)")
      self.app?.setup?.refresh()
    }
  }

  @objc private func cancel() { close() }

  func windowWillClose(_ notification: Notification) {
    if !paired { app?.remote.send("pair cancel") { _ in } }
  }
}

extension AppDelegate {
  @objc func showPairing() {
    let controller = PairWindow(app: self)
    pairing = controller
    controller.present()
  }

  func checkPairing() {
    guard !checkedPairing, Source.simulatorUDID == nil else { return }
    checkedPairing = true
    remote.send("paired") { [weak self] reply in
      let parts = reply.split(separator: " ")
      guard let self, parts.count == 3, parts[0] == "ok" else { return }
      if parts[1] == "yes" {
        if Prefs.atvIdentifiers[Source.deviceName] != String(parts[2]) { Prefs.atvIdentifiers[Source.deviceName] = String(parts[2]) }
      } else {
        self.flash("The remote isn’t paired with \(Source.deviceName) yet", action: "Pair…") { [weak self] in self?.showPairing() }
      }
    }
  }
}

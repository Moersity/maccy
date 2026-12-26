import AppKit

@MainActor
enum Accessibility {
  static var allowed: Bool { AXIsProcessTrusted() }
  private static var didExplainDenial = false

  static func openSettings() {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    else { return }
    NSWorkspace.shared.open(url)
  }

  static func check() -> Bool {
    if allowed {
      didExplainDenial = false
      return true
    }

    // The copy has already succeeded. Never replay a delayed paste into a different app.
    if !didExplainDenial {
      didExplainDenial = true
      Task { @MainActor in
        guard !allowed else { return }
        let alert = NSAlert()
        alert.messageText = NSLocalizedString("paste_permission_title", comment: "")
        alert.informativeText = NSLocalizedString("paste_permission_help", comment: "")
        alert.addButton(withTitle: NSLocalizedString("paste_permission_settings", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("clear_alert_cancel", comment: ""))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
          openSettings()
        }
      }
    }
    return false
  }
}

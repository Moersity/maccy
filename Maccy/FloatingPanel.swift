import Defaults
import QuartzCore
import SwiftUI

// An NSPanel subclass that implements floating panel traits.
// https://stackoverflow.com/questions/46023769/how-to-show-a-window-without-stealing-focus-on-macos
final class FloatingPanel: NSPanel, NSWindowDelegate {
  private static var openAnimationDuration: TimeInterval { 0.19 }
  private static var dismissAnimationDuration: TimeInterval { 0.12 }
  private static var resizeAnimationDuration: TimeInterval { 0.16 }

  var isPresented: Bool = false
  var isDismissing: Bool { dismissalID != nil }
  private var dismissalID: UUID?
  var statusBarButton: NSStatusBarButton?
  let onClose: () -> Void

  override var isMovable: Bool {
    get { Defaults[.popupPosition] != .statusItem }
    set {}
  }

  init<Content: View>(
    contentRect: NSRect,
    identifier: String = "",
    statusBarButton: NSStatusBarButton? = nil,
    onClose: @escaping () -> Void,
    view: () -> Content
  ) {
    self.onClose = onClose

    super.init(
        contentRect: contentRect,
        styleMask: [.nonactivatingPanel, .resizable, .closable, .fullSizeContentView],
        backing: .buffered,
        defer: false
    )

    self.statusBarButton = statusBarButton
    self.identifier = NSUserInterfaceItemIdentifier(identifier)

    Defaults[.windowSize] = contentRect.size
    delegate = self

    animationBehavior = .none
    isFloatingPanel = true
    // TODO: Automatically detect Chrome autofill that uses window layer 999 and set to screenSaver (1000). See #1403.
    level = .statusBar
    collectionBehavior = [.auxiliary, .stationary, .moveToActiveSpace, .fullScreenAuxiliary]
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isMovableByWindowBackground = true
    hidesOnDeactivate = false
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    titlebarSeparatorStyle = .none

    // Hide all traffic light buttons
    standardWindowButton(.closeButton)?.isHidden = true
    standardWindowButton(.miniaturizeButton)?.isHidden = true
    standardWindowButton(.zoomButton)?.isHidden = true

    contentView = NSHostingView(
      rootView: FloatingPanelRootView(
        content: view(),
        onWindowDragEnded: { [weak self] in
          self?.saveWindowPosition()
        }
      )
    )
    applyRoundedCorners()
  }

  private func applyRoundedCorners() {
    for view in [contentView, contentView?.superview].compactMap({ $0 }) {
      view.wantsLayer = true
      view.layer?.cornerRadius = Popup.panelCornerRadius
      view.layer?.cornerCurve = .continuous
      view.layer?.masksToBounds = true
    }
  }

  func toggle(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    if isPresented && !isDismissing {
      dismiss()
    } else {
      open(height: height, at: popupPosition)
    }
  }

  func open(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    if isDismissing {
      close()
    }

    let size = Defaults[.windowSize]
    let minimumHeight = AppState.shared.popup.minimumHeight
    let finalWidth = min(frame.width, size.width)
    let finalHeight = max(min(height, size.height), minimumHeight)
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    setContentSize(NSSize(width: finalWidth, height: finalHeight))
    setFrameOrigin(popupPosition.origin(size: frame.size, statusBarButton: statusBarButton))
    contentView?.layer?.removeAnimation(forKey: "spotlightOpenScale")
    alphaValue = reduceMotion ? 1 : 0
    orderFrontRegardless()
    makeKey()
    isPresented = true

    if !reduceMotion {
      animateSpotlightOpen()
    }

    if popupPosition == .statusItem {
      DispatchQueue.main.async {
        self.statusBarButton?.isHighlighted = true
      }
    }
  }

  private func animateSpotlightOpen() {
    let timing = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
    let scale = CABasicAnimation(keyPath: "transform.scale")
    scale.fromValue = 0.98
    scale.toValue = 1
    scale.duration = Self.openAnimationDuration
    scale.timingFunction = timing
    contentView?.layer?.add(scale, forKey: "spotlightOpenScale")

    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.openAnimationDuration
      context.timingFunction = timing
      animator().alphaValue = 1
    }
  }

  func dismiss() {
    guard isPresented, !isDismissing else { return }
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      close()
      return
    }

    let id = UUID()
    dismissalID = id
    ignoresMouseEvents = true
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.dismissAnimationDuration
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      context.completionHandler = { [weak self] in
        guard let self, self.dismissalID == id else { return }
        self.close()
      }
      animator().alphaValue = 0
    }
  }

  func verticallyResize(to newHeight: CGFloat) {
    guard abs(newHeight - frame.height) >= 1 else { return }
    let newFrame = NSRect(x: frame.minX, y: frame.maxY - newHeight, width: frame.width, height: newHeight)

    guard isPresented, !isDismissing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
      setFrame(newFrame, display: true)
      return
    }

    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.resizeAnimationDuration
      context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
      animator().setFrame(newFrame, display: true)
    }
  }

  func determinePreviewPlacement() {
    let preview = AppState.shared.preview
    guard !preview.state.isOpen else { return }
    let newSize = preview.computeSizeWithPreview(frame.size, state: .open)
    preview.placement = preview.computePlacement(window: self, for: newSize)
  }

  func saveWindowPosition() {
    if let screenFrame = screen?.visibleFrame {
      // Only store the size of the window without the preview
      let width = AppState.shared.preview.contentWidth

      let anchorX = frame.minX + width / 2 - screenFrame.minX
      let anchorY = frame.maxY - screenFrame.minY
      Defaults[.windowPosition] = NSPoint(x: anchorX / screenFrame.width, y: anchorY / screenFrame.height)
    }
  }

  func saveWindowFrame(frame: NSRect) {
    Defaults[.windowSize] = frame.size
    saveWindowPosition()
  }

  func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
    let preview = AppState.shared.preview

    if inLiveResize && preview.resizingMode == .none {
      let screenPoint = NSEvent.mouseLocation
      let windowPoint = convertPoint(fromScreen: screenPoint)
      let location: SlideoutPlacement = windowPoint.x <= frame.width / 2 ? .left : .right
      if (location == preview.placement) && preview.state == .open {
        preview.startResize(mode: .slideout)
      } else {
        preview.startResize(mode: .content)
      }
    }

    var finalFrameSize = frameSize
    var minContent = preview.minimumContentWidth
    var minPreview = 0.0

    if inLiveResize && preview.resizingMode != .none {
      if preview.resizingMode == .content && preview.state == .open {
        minPreview = preview.slideoutWidth
      }
      if preview.resizingMode == .slideout {
        minPreview = preview.minimumSlideoutWidth
        minContent = preview.contentWidth
      }
    }
    finalFrameSize.width = max(finalFrameSize.width, minContent + minPreview)

    if !AppState.shared.preview.state.isAnimating {
      var size = frame.size
      // Only store the size of the window without the preview
      size.width = AppState.shared.preview.contentWidth
      saveWindowFrame(frame: NSRect(origin: frame.origin, size: size))
    }

    let minimumHeight = AppState.shared.popup.minimumHeight
    finalFrameSize.height = max(finalFrameSize.height, minimumHeight)

    return finalFrameSize
  }

  func windowWillMove(_ notification: Notification) {
    determinePreviewPlacement()
  }

  func windowDidMove(_ notification: Notification) {
    determinePreviewPlacement()
  }

  func windowWillStartLiveResize(_ notification: Notification) {
    AppState.shared.preview.cancelAutoOpen()
  }

  func windowDidEndLiveResize(_ notification: Notification) {
    AppState.shared.preview.startAutoOpen()
    AppState.shared.preview.endResize()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    AppState.shared.preview.enableAutoOpen()

    if AppState.shared.navigator.leadHistoryItem != nil {
      AppState.shared.preview.startAutoOpen()
    }
  }

  func windowDidResignKey(_ notification: Notification) {
    AppState.shared.preview.disableAutoOpen()
  }

  // Close automatically when out of focus, e.g. outside click.
  override func resignKey() {
    super.resignKey()
    // Don't hide while a modal interaction from this panel is active.
    if isPresented && NSApp.alertWindow == nil && !AppState.shared.suppressPopupAutoClose {
      close()
    }
  }

  override func close() {
    dismissalID = nil
    isPresented = false
    super.close()
    ignoresMouseEvents = false
    contentView?.layer?.removeAnimation(forKey: "spotlightOpenScale")
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0
      animator().alphaValue = 1
    }
    let appState = AppState.shared
    appState.preview.state = .closed
    appState.isEditingItem = false
    appState.navigator.isDragAndDropInProgress = false
    appState.navigator.isManualMultiSelect = false
    statusBarButton?.isHighlighted = false
    onClose()
  }

  // Allow text inputs inside the panel can receive focus
  override var canBecomeKey: Bool {
    return true
  }
}

private struct FloatingPanelRootView<Content: View>: View {
  @State private var appState = AppState.shared

  let content: Content
  let onWindowDragEnded: () -> Void

  var body: some View {
    content
      // The safe area is ignored because the title bar still interferes with the geometry
      .ignoresSafeArea()
      .gesture(
        DragGesture()
          .onEnded { _ in
            onWindowDragEnded()
          }
      )
  }
}

import AppKit
import Testing
@testable import Maccy

@Suite(.serialized)
enum SharedStateTests {
  @Test("Status menu keeps Quit available with or without paste access", arguments: [true, false])
  @MainActor
  static func statusMenu(hasAccess: Bool) throws {
    let delegate = AppDelegate()
    let menu = delegate.statusMenu(hasAccessibility: hasAccess)
    #expect(menu.numberOfItems == (hasAccess ? 3 : 4))
    #expect(menu.items.first?.keyEquivalent == ",")
    let quit = try #require(menu.items.last)
    #expect(quit.keyEquivalent == "q")
    #expect(quit.target === delegate)
    let action = try #require(quit.action)
    #expect(delegate.responds(to: action))
  }
}

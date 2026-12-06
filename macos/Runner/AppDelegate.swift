import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // The icon in the menu bar. Closing the window hides it (out of the Dock
  // and Cmd+Tab) and the app carries on receiving; the icon brings it back
  // or quits.
  private var statusItem: NSStatusItem?

  // FlutterAppDelegate doesn't implement this one (it listens for the
  // notification), so there is no super to call.
  override func applicationDidFinishLaunching(_ notification: Notification) {
    addStatusItem()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  // Opened again (Finder, Launchpad, Spotlight) while hidden: show the window.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    showWindow()
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  func hideWindow() {
    mainFlutterWindow?.orderOut(nil)
    NSApp.setActivationPolicy(.accessory)
  }

  @objc func showWindow() {
    NSApp.setActivationPolicy(.regular)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  // Goes through applicationShouldTerminate, so the Flutter side lets go of
  // what's held before the app ends.
  @objc func quit() {
    NSApp.terminate(nil)
  }

  private func addStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let image = NSImage(systemSymbolName: "pianokeys", accessibilityDescription: "Network MIDI")
    image?.isTemplate = true
    item.button?.image = image
    item.button?.toolTip = "Network MIDI"

    let menu = NSMenu()
    let show = NSMenuItem(title: "Show Network MIDI", action: #selector(showWindow), keyEquivalent: "")
    show.target = self
    menu.addItem(show)
    menu.addItem(.separator())
    let quit = NSMenuItem(title: "Quit Network MIDI", action: #selector(quit), keyEquivalent: "q")
    quit.target = self
    menu.addItem(quit)
    item.menu = menu

    statusItem = item
  }
}

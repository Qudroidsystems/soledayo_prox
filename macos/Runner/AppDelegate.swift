import Cocoa
import FlutterMacOS

/// Writes an Objective-C exception (thrown by a plugin: microphone, camera, video...) to
/// ~/Library/Logs/SoleXpro/native-crash.log before macOS closes the app, so the next start can
/// say what happened. SoleXpro's own diary is solexpro.log in the same folder.
private func soleXproLogException(_ exception: NSException) {
  let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SoleXpro")
  try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let stack = exception.callStackSymbols.prefix(40).joined(separator: "\n")
  let text = """
    \(ISO8601DateFormatter().string(from: Date())) native crash
    Name: \(exception.name.rawValue)
    Reason: \(exception.reason ?? "-")
    \(stack)

    """
  let url = dir.appendingPathComponent("native-crash.log")
  try? text.data(using: .utf8)?.write(to: url)
}

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    NSSetUncaughtExceptionHandler { soleXproLogException($0) }
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

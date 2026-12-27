import Cocoa
import CoreGraphics
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupKeyboardWedgeChannel(controller: flutterViewController)

    super.awakeFromNib()
  }

  private func setupKeyboardWedgeChannel(controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "com.scannerpro/keyboard_wedge",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isSupported":
        result(true)
      case "typeText":
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Expected map arguments", details: nil))
          return
        }
        let text = args["text"] as? String ?? ""
        let postAction = args["postAction"] as? String ?? "none"
        let delayMs = args["delayMs"] as? Int ?? 6
        self.injectTextMacOS(text: text, postAction: postAction, delayMs: delayMs)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func sendVirtualKey(_ keyCode: CGKeyCode) {
    let src = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)
  }

  private func injectTextMacOS(text: String, postAction: String, delayMs: Int) {
    let src = CGEventSource(stateID: .hidSystemState)
    for scalar in text.unicodeScalars {
      if scalar == "\n" {
        sendVirtualKey(36)
      } else if scalar == "\t" {
        sendVirtualKey(48)
      } else if scalar != "\r" {
        var utf16 = Array(String(scalar).utf16)
        let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false)
        down?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
        up?.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
      }
      if delayMs > 0 {
        usleep(useconds_t(delayMs * 1000))
      }
    }
    switch postAction {
    case "enter":
      sendVirtualKey(36)
    case "tab":
      sendVirtualKey(48)
    case "tabThenEnter":
      sendVirtualKey(48)
      if delayMs > 0 { usleep(useconds_t(delayMs * 1000)) }
      sendVirtualKey(36)
    default:
      break
    }
  }
}

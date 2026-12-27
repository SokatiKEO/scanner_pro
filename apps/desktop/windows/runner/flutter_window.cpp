#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

void SendVirtualKey(WORD vk) {
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_KEYBOARD;
  inputs[0].ki.wVk = vk;
  inputs[1].type = INPUT_KEYBOARD;
  inputs[1].ki.wVk = vk;
  inputs[1].ki.dwFlags = KEYEVENTF_KEYUP;
  SendInput(2, inputs, sizeof(INPUT));
}

void SendUnicodeUnit(wchar_t code_unit) {
  INPUT inputs[2] = {};
  inputs[0].type = INPUT_KEYBOARD;
  inputs[0].ki.wScan = code_unit;
  inputs[0].ki.dwFlags = KEYEVENTF_UNICODE;
  inputs[1].type = INPUT_KEYBOARD;
  inputs[1].ki.wScan = code_unit;
  inputs[1].ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
  SendInput(2, inputs, sizeof(INPUT));
}

bool InjectTextWin32(const std::string& utf8_text,
                     const std::string& post_action,
                     int delay_ms) {
  if (!utf8_text.empty()) {
    int wide_len = MultiByteToWideChar(
        CP_UTF8, 0, utf8_text.c_str(), static_cast<int>(utf8_text.size()),
        nullptr, 0);
    if (wide_len <= 0) {
      return false;
    }
    std::wstring wide_text(static_cast<size_t>(wide_len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8_text.c_str(),
                        static_cast<int>(utf8_text.size()), wide_text.data(),
                        wide_len);

    for (wchar_t ch : wide_text) {
      if (ch == L'\n') {
        SendVirtualKey(VK_RETURN);
      } else if (ch == L'\r') {
        continue;
      } else if (ch == L'\t') {
        SendVirtualKey(VK_TAB);
      } else {
        SendUnicodeUnit(ch);
      }
      if (delay_ms > 0) {
        Sleep(static_cast<DWORD>(delay_ms));
      }
    }
  }

  if (post_action == "enter") {
    SendVirtualKey(VK_RETURN);
  } else if (post_action == "tab") {
    SendVirtualKey(VK_TAB);
  } else if (post_action == "tabThenEnter") {
    SendVirtualKey(VK_TAB);
    if (delay_ms > 0) {
      Sleep(static_cast<DWORD>(delay_ms));
    }
    SendVirtualKey(VK_RETURN);
  }

  return true;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetupKeyboardWedgeChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::SetupKeyboardWedgeChannel() {
  keyboard_wedge_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.scannerpro/keyboard_wedge",
          &flutter::StandardMethodCodec::GetInstance());

  keyboard_wedge_channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "isSupported") {
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "typeText") {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (!args) {
            result->Error("INVALID_ARGS", "Expected map arguments");
            return;
          }
          std::string text;
          std::string post_action = "none";
          int delay_ms = 6;

          auto text_it = args->find(flutter::EncodableValue("text"));
          if (text_it != args->end()) {
            if (const auto* val = std::get_if<std::string>(&text_it->second)) {
              text = *val;
            }
          }
          auto action_it = args->find(flutter::EncodableValue("postAction"));
          if (action_it != args->end()) {
            if (const auto* val =
                    std::get_if<std::string>(&action_it->second)) {
              post_action = *val;
            }
          }
          auto delay_it = args->find(flutter::EncodableValue("delayMs"));
          if (delay_it != args->end()) {
            if (const auto* val = std::get_if<int32_t>(&delay_it->second)) {
              delay_ms = *val;
            }
          }

          bool ok = InjectTextWin32(text, post_action, delay_ms);
          result->Success(flutter::EncodableValue(ok));
          return;
        }
        result->NotImplemented();
      });
}

void FlutterWindow::OnDestroy() {
  if (keyboard_wedge_channel_) {
    keyboard_wedge_channel_ = nullptr;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

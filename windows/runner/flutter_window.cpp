#include "flutter_window.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

// UTF-8 (Dart strings on the channel) to UTF-16 (Win32).
std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int size = static_cast<int>(utf8.size());
  const int length = ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                           utf8.data(), size, nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring utf16(length, L'\0');
  ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8.data(), size,
                        utf16.data(), length);
  return utf16;
}

// Settings > Accessibility > Visual effects > Animation effects is off.
bool ReduceMotion() {
  BOOL animate = TRUE;
  ::SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
  return animate == FALSE;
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

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "mm6/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<Result> result) {
        HandleCall(call, std::move(result));
      });
  StartFileDrop();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::HandleCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<Result> result) {
  const std::string& method = call.method_name();
  if (method == "reduceMotion") {
    result->Success(flutter::EncodableValue(ReduceMotion()));
  } else if (method == "setTitle") {
    const auto* title = std::get_if<std::string>(call.arguments());
    if (title == nullptr) {
      result->Error("bad-arguments", "setTitle expects a string");
      return;
    }
    const std::wstring wide = Utf16FromUtf8(*title);
    ::SetWindowTextW(GetHandle(), wide.c_str());
    result->Success();
  } else if (method == "placement") {
    // [left, top, right, bottom, maximized as 0 or 1]
    RECT r = {};
    bool maximized = false;
    if (!GetPlacement(&r, &maximized)) {
      result->Success();
      return;
    }
    result->Success(flutter::EncodableValue(flutter::EncodableList{
        flutter::EncodableValue(static_cast<int32_t>(r.left)),
        flutter::EncodableValue(static_cast<int32_t>(r.top)),
        flutter::EncodableValue(static_cast<int32_t>(r.right)),
        flutter::EncodableValue(static_cast<int32_t>(r.bottom)),
        flutter::EncodableValue(static_cast<int32_t>(maximized ? 1 : 0))}));
  } else if (method == "setPlacement") {
    const auto* list = std::get_if<flutter::EncodableList>(call.arguments());
    LONG values[5] = {};
    bool valid = list != nullptr && list->size() == 5;
    for (size_t i = 0; valid && i < 5; ++i) {
      const auto* value = std::get_if<int32_t>(&(*list)[i]);
      valid = value != nullptr;
      values[i] = valid ? *value : 0;
    }
    if (!valid) {
      result->Error("bad-arguments", "setPlacement expects five integers");
      return;
    }
    result->Success(flutter::EncodableValue(SetPlacement(
        {values[0], values[1], values[2], values[3]}, values[4] != 0)));
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::StartFileDrop() {
  const auto arguments = [](const std::vector<std::wstring>& paths, POINT at) {
    flutter::EncodableList list;
    for (const auto& path : paths) {
      list.emplace_back(Utf8FromUtf16(path.c_str()));
    }
    return std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
        {flutter::EncodableValue("paths"), flutter::EncodableValue(list)},
        {flutter::EncodableValue("x"),
         flutter::EncodableValue(static_cast<double>(at.x))},
        {flutter::EncodableValue("y"),
         flutter::EncodableValue(static_cast<double>(at.y))},
    });
  };
  FileDrop::Listener listener;
  listener.over = [this, arguments](const std::vector<std::wstring>& paths,
                                    POINT at, std::function<void(bool)> done) {
    if (!window_channel_) {
      done(false);
      return;
    }
    window_channel_->InvokeMethod(
        "fileDrag", arguments(paths, at),
        std::make_unique<
            flutter::MethodResultFunctions<flutter::EncodableValue>>(
            [done](const flutter::EncodableValue* answer) {
              const auto* yes = std::get_if<bool>(answer);
              done(yes != nullptr && *yes);
            },
            [done](const std::string&, const std::string&,
                   const flutter::EncodableValue*) { done(false); },
            [done]() { done(false); }));
  };
  listener.leave = [this]() {
    if (window_channel_) {
      window_channel_->InvokeMethod("fileDragLeave", nullptr);
    }
  };
  listener.drop = [this, arguments](const std::vector<std::wstring>& paths,
                                    POINT at) {
    if (window_channel_) {
      window_channel_->InvokeMethod("fileDrop", arguments(paths, at));
    }
  };
  file_drop_ = FileDrop::Start(
      flutter_controller_->view()->GetNativeWindow(), std::move(listener));
}

void FlutterWindow::OnDestroy() {
  if (file_drop_) {
    file_drop_->Stop();
    file_drop_->Release();
    file_drop_ = nullptr;
  }
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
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
    case WM_SETTINGCHANGE:
      if (wparam == SPI_SETCLIENTAREAANIMATION && window_channel_) {
        window_channel_->InvokeMethod(
            "reduceMotion",
            std::make_unique<flutter::EncodableValue>(ReduceMotion()));
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

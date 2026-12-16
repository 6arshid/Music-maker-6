#include "file_drop.h"

#include <shellapi.h>

#include <utility>

namespace {

std::vector<std::wstring> PathsOf(IDataObject* data) {
  std::vector<std::wstring> paths;
  FORMATETC format = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  STGMEDIUM medium = {};
  if (data == nullptr || FAILED(data->GetData(&format, &medium))) {
    return paths;
  }
  if (auto drop = static_cast<HDROP>(::GlobalLock(medium.hGlobal))) {
    const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; ++i) {
      const UINT length = ::DragQueryFileW(drop, i, nullptr, 0);
      std::wstring path(length + 1, L'\0');
      path.resize(::DragQueryFileW(drop, i, path.data(), length + 1));
      if (!path.empty()) {
        paths.push_back(std::move(path));
      }
    }
    ::GlobalUnlock(medium.hGlobal);
  }
  ::ReleaseStgMedium(&medium);
  return paths;
}

}  // namespace

// static
FileDrop* FileDrop::Start(HWND window, Listener listener) {
  auto* target = new FileDrop(window, std::move(listener));
  if (FAILED(::RegisterDragDrop(window, target))) {
    target->Release();
    return nullptr;
  }
  return target;
}

FileDrop::FileDrop(HWND window, Listener listener)
    : window_(window), listener_(std::move(listener)) {}

void FileDrop::Stop() {
  ::RevokeDragDrop(window_);
  listener_ = {};
  ++drag_;
}

HRESULT FileDrop::QueryInterface(REFIID id, void** object) {
  if (object == nullptr) {
    return E_POINTER;
  }
  if (id == IID_IUnknown || id == IID_IDropTarget) {
    *object = static_cast<IDropTarget*>(this);
    AddRef();
    return S_OK;
  }
  *object = nullptr;
  return E_NOINTERFACE;
}

ULONG FileDrop::AddRef() { return ++references_; }

ULONG FileDrop::Release() {
  const ULONG left = --references_;
  if (left == 0) {
    delete this;
  }
  return left;
}

POINT FileDrop::Local(POINTL at) const {
  POINT point = {at.x, at.y};
  ::ScreenToClient(window_, &point);
  return point;
}

DWORD FileDrop::Effect(DWORD allowed) const {
  return accepted_ ? (allowed & DROPEFFECT_COPY) : DROPEFFECT_NONE;
}

void FileDrop::Ask(POINTL at) {
  last_ = at;
  if (!listener_.over) {
    return;
  }
  // The answer may come after this object was given up by its owner.
  AddRef();
  listener_.over(paths_, Local(at), [this, drag = drag_](bool accepted) {
    if (drag == drag_) {
      accepted_ = accepted;
    }
    Release();
  });
}

HRESULT FileDrop::DragEnter(IDataObject* data, DWORD, POINTL at,
                            DWORD* effect) {
  ++drag_;
  accepted_ = false;
  paths_ = PathsOf(data);
  if (!paths_.empty()) {
    Ask(at);
  }
  *effect = Effect(*effect);
  return S_OK;
}

HRESULT FileDrop::DragOver(DWORD, POINTL at, DWORD* effect) {
  if (!paths_.empty() && (at.x != last_.x || at.y != last_.y)) {
    Ask(at);
  }
  *effect = Effect(*effect);
  return S_OK;
}

HRESULT FileDrop::DragLeave() {
  ++drag_;
  accepted_ = false;
  if (!paths_.empty() && listener_.leave) {
    listener_.leave();
  }
  paths_.clear();
  return S_OK;
}

HRESULT FileDrop::Drop(IDataObject*, DWORD, POINTL at, DWORD* effect) {
  ++drag_;
  *effect = Effect(*effect);
  if (!paths_.empty() && listener_.drop) {
    listener_.drop(paths_, Local(at));
  }
  accepted_ = false;
  paths_.clear();
  return S_OK;
}

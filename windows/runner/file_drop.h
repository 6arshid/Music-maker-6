#ifndef RUNNER_FILE_DROP_H_
#define RUNNER_FILE_DROP_H_

#include <oleidl.h>
#include <windows.h>

#include <functional>
#include <string>
#include <vector>

// Files dragged from Explorer (or another program) over the window. The app
// decides what becomes of them; only copying is ever offered, so a drag can
// not move or delete anything.
class FileDrop : public IDropTarget {
 public:
  // What happens, with the pointer in pixels of the window it is over.
  struct Listener {
    // |done| says whether the app would take the files here.
    std::function<void(const std::vector<std::wstring>& paths, POINT at,
                       std::function<void(bool)> done)>
        over;
    std::function<void()> leave;
    std::function<void(const std::vector<std::wstring>& paths, POINT at)> drop;
  };

  // Starts watching |window|; needs OLE (::OleInitialize). Release() it
  // after Stop().
  static FileDrop* Start(HWND window, Listener listener);
  void Stop();

  // IUnknown:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** object) override;
  ULONG STDMETHODCALLTYPE AddRef() override;
  ULONG STDMETHODCALLTYPE Release() override;

  // IDropTarget:
  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD keys, POINTL at,
                                      DWORD* effect) override;
  HRESULT STDMETHODCALLTYPE DragOver(DWORD keys, POINTL at,
                                     DWORD* effect) override;
  HRESULT STDMETHODCALLTYPE DragLeave() override;
  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD keys, POINTL at,
                                 DWORD* effect) override;

 private:
  FileDrop(HWND window, Listener listener);
  virtual ~FileDrop() = default;

  void Ask(POINTL at);
  POINT Local(POINTL at) const;
  DWORD Effect(DWORD allowed) const;

  ULONG references_ = 1;
  HWND window_;
  Listener listener_;
  std::vector<std::wstring> paths_;
  POINTL last_ = {};

  // The app's answer for the last place; it comes a moment later, and
  // Windows asks again and again while the drag goes on.
  bool accepted_ = false;

  // Counts drags, so that a late answer does not reach the next one.
  int drag_ = 0;
};

#endif  // RUNNER_FILE_DROP_H_

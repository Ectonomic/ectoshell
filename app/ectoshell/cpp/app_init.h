#pragma once

namespace ecto {
// Call before the application object is made. Qt WebEngine needs its OpenGL contexts shared with the window's.
void pre_app_init();
// Call once the application object exists: registers every font file shipped inside the program (Geist and
// Geist Mono), so the window never depends on fonts installed on the machine. Returns how many were loaded.
int load_fonts();
// Call once the application object exists, before any window: gives every window the product's mark as its icon.
// On Wayland a window with no installed menu entry otherwise gets the desktop's stand-in icon; the mark is handed
// to the desktop with the window itself (the xdg-toplevel-icon protocol, which KDE and Qt 6.9 and later speak).
// Returns false when the mark could not be read (Qt's SVG icon plugin is missing).
bool set_window_icon();
// Call once the application object exists, before any page is made: where the system's Qt WebEngine has no inspector
// (its files are an optional package on many systems) and Ectoshell was installed with its own copy for this Qt
// (share/ectoshell/inspector/qt-<major>.<minor>/ beside bin/, or the folder ECTOSHELL_INSPECTOR_DIR names), the browser
// is pointed at a folder of links to the system's own resource files and that copy. The system's own inspector, and a
// QTWEBENGINE_RESOURCES_PATH the person set, are left as they are. Returns true when Ectoshell's copy is the one in use.
bool inspector_setup();
}

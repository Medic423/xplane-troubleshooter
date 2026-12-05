// StallDetective - finds out what X-Plane's main thread is doing when it stops producing frames.
//
// A watchdog thread notices when no frame has finished for more than 1 second. While the stall
// lasts it samples every 250 ms: it briefly suspends the main thread, copies its instruction
// pointer and the top of its stack into a pre-allocated buffer, and resumes it at once (no memory
// allocation, file I/O or locks while the main thread is suspended). Afterwards it maps those
// addresses to the program modules (X-Plane, plugins, drivers, Windows DLLs) they belong to.
//
// It never calls the X-Plane SDK from its own thread. Rows are written through the callback.
#pragma once
#include <functional>

namespace StallDetective {

// writeRow(event, frameMs, detail) must be safe to call from the watchdog thread.
using RowWriter = std::function<void(const char* event, double frameMs, const char* detail)>;

// Call from X-Plane's main thread (XPluginEnable). Returns false if it couldn't start.
bool Start(RowWriter writeRow);

// Call once per frame from the main thread (cheap: one atomic store).
void FrameDone();

// Call from the main thread (XPluginDisable) before the log file is closed.
void Stop();

}  // namespace StallDetective

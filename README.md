# X-Plane Troubleshooter (beta)

*A flight data recorder for X-Plane 12 performance.*

## Download

**[Download the latest version (1.0 beta 3)](https://github.com/Medic423/xplane-troubleshooter/releases)** - on the release page, click **X-Plane_Troubleshooter_1.0_beta3.zip** under *Assets* (not "Source code"). Then follow `READ ME FIRST.txt` inside the zip.

The same zip is also in the [beta folder on Google Drive](https://drive.google.com/drive/folders/1vfiQ4nqWSssOqh-WZm7uZIpS6RznGU_h).

A free troubleshooting tool for **X-Plane 12 on Windows**. It helps you find out *why* X-Plane stutters, freezes, loses frame rate or won't load an add-on, explains it in plain English, and can fix common install mistakes, always asking first.

> **Status:** 1.0 beta 3 (December 2026), being tested by volunteers from the X-Plane.org and community.x-plane.com forums. New in beta 3: run the Install Check from inside X-Plane (Plugins > X-Plane Troubleshooter > Run Install Check), a browser version of the Install Check report, and the flight report's "Ask for help" summary now leaves out old Install Check findings that don't apply to that flight. New in beta 2: a browser version of the flight report with a chart of the whole flight, an AT A GLANCE summary, a Plugins section, an "Ask for help" summary to paste into a forum or an AI, and an optional prompt when you shut down after landing.

## Plain promises
- It never changes anything without showing you first and asking.
- It never deletes your add-ons. Anything it fixes is **moved** to a holding folder, and "Undo the last fix" puts it back.
- The only thing that deletes anything is "Delete the holding folder", and that one makes you type `DELETE` first.
- **It doesn't connect to the internet or send anything anywhere.** There is no network code in the plugin or the scripts; you can check for yourself in this repository.
- Want it to only look, never touch? Use only "Flight report" and "Install Check", and untick "Back up settings when X-Plane starts" in the plugin menu. See `XP_Tools/README.txt`.

## What it does
- **In X-Plane** (Plugins > X-Plane Troubleshooter): press *Mark this moment* (you can put it on a joystick button) when you see a stutter, freeze or blurry scenery. Press it twice quickly and a plain-English flight report opens inside X-Plane. After you land, park, set the parking brake and shut the engines down, it can ask whether you'd like the report (Plugins > X-Plane Troubleshooter > After each flight).
- **Flight report:** opens in your web browser (a file on your PC; no internet needed) with a chart of frame rate and altitude through the whole flight, and is saved as plain text too. It explains every pause and what caused it (scenery loading, a plugin, the graphics driver, a menu). It also shows:
  - frame rate by phase of flight and by day, dusk and night;
  - how full your graphics card's memory got;
  - your graphics settings;
  - whether the graphics card, the processor or a frame-rate cap was holding the frame rate back;
  - what was happening at each moment you marked;
  - which plugins loaded or failed, and which ones X-Plane was busy in during a pause;
  - an "Ask for help" summary (no names or folder paths) to paste into a forum post or an AI.
- **Install Check:** looks through your aircraft, scenery and plugins for things installed the wrong way. It finds duplicate aircraft, packs one folder too deep, overlapping forest packs, scenery order problems, missing libraries and known add-on clashes. It changes nothing. Run it from the menu file, or from inside X-Plane while you fly (Plugins > X-Plane Troubleshooter > Run Install Check); the report also opens in your browser.
- **Guided fix with Undo**, **Safe Mode** (take add-on plugins out and put them back), and an **automatic backup of your settings** each time X-Plane starts, with Restore.

## What's in this repository
| Folder | What it is |
|---|---|
| `XP_Tools/` | The menu (`X-Plane Troubleshooter.bat`) and the PowerShell scripts behind each option. Plain text: open any of them in Notepad to see exactly what it does. `XP_Tools/README.txt` is the full user guide. |
| `plugin/` | Source code of the X-Plane plugin (C++, X-Plane SDK). It records frame times, memory, scenery loading and graphics settings to `Output/XPLoadMonitor`, and adds the in-sim menu and report window. |
| `READ ME FIRST.txt` | Install steps, the same file that's in the download. |

## Installing (users)
Download the ready-made zip (it includes the compiled plugin, `win.xpl`) from the beta folder:
https://drive.google.com/drive/folders/1vfiQ4nqWSssOqh-WZm7uZIpS6RznGU_h

Then follow `READ ME FIRST.txt`. It's two folders to copy, about 5 minutes.

## Building the plugin yourself
1. Install Visual Studio 2022 or later with the **Desktop development with C++** workload (it includes CMake and Ninja).
2. Download the X-Plane SDK from https://developer.x-plane.com/sdk/ and unzip it into a folder named `SDK` at the top of this repository, so you have `SDK/CHeaders/XPLM`. You can also set `XPLANE_SDK_DIR` to wherever it is.
3. Double-click `plugin/Build Release.bat`. The result is `plugin/out/build/x64-Release/win.xpl`.
4. If your X-Plane folder is `D:/X-Plane 12`, the build copies the plugin into `Resources/plugins/XPLoadMonitor/64` for you. Otherwise set `XPLANE_ROOT` in `plugin/CMakeLists.txt`, or copy `win.xpl` there yourself.

## How it was made
I'm a long-time simmer, not a professional programmer. I built this with the help of an AI assistant (Claude) and tested each part on my own X-Plane 12 install over many flights before sharing it. Bug reports and suggestions are very welcome. Please open an issue here or reply in the forum threads.

## License
MIT. See `LICENSE`. The X-Plane SDK is not included and has its own license.

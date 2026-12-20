X-PLANE TROUBLESHOOTER  1.0 beta 3
==================================================
A flight data recorder for X-Plane 12 performance.
For X-Plane 12 on Windows 10 or 11.

It helps you find out WHY X-Plane stutters, freezes, loses frame rate or
won't load an add-on - and fixes common install mistakes for you.

Plain promises:
   - It never changes anything without showing you first and asking.
   - It never deletes your add-ons. Anything it fixes is MOVED to a holding
     folder, and "Undo the last fix" puts it back.
   - The only thing that deletes anything is "Delete the holding folder",
     and that one makes you type DELETE first.
   - It doesn't connect to the internet or send anything anywhere.

Want it to only look, never touch?
   If you'd rather it never changes anything in your X-Plane setup:
   1. Use only "Flight report" (menu option 2) and "Install Check"
      (menu option 3). Both only read your files and write a report.
   2. In X-Plane, open Plugins > X-Plane Troubleshooter and untick
      "Back up settings when X-Plane starts".
   3. Don't use menu options 1 or 4 to 8.
   The plugin still records each flight (frame times, memory, scenery
   loading and your graphics settings), but only into its own files in
   Output\XPLoadMonitor and XP_Tools\Reports - never into your settings,
   scenery or aircraft.


CONTENTS
   1. Install it (5 minutes)
   2. How to use it - the short version
   3. What each menu option does
   4. Reading the Flight Report
   5. Where it keeps things
   6. Taking it off again
   7. Beta testers: what to send back
   8. Extra: Route Density Check


1. INSTALL IT
--------------------------------------------------
The download is a zip file with two folders inside: XP_Tools and XPLoadMonitor.

0. Before unzipping: right-click the zip > Properties. If there's an
   "Unblock" box at the bottom, tick it and click OK. (Windows marks downloaded
   files; this stops it asking about every file.) Then right-click the zip >
   Extract All.
1. Find your X-Plane 12 folder - the one with X-Plane.exe in it.
   1a. Not sure where it is? Right-click your X-Plane shortcut > Open file
       location.
2. Copy the XP_Tools folder INTO your X-Plane 12 folder.
   2a. Afterwards you should have:  X-Plane 12\XP_Tools\X-Plane Troubleshooter.bat
3. Copy the XPLoadMonitor folder into X-Plane 12\Resources\plugins
   3a. Afterwards you should have:
       X-Plane 12\Resources\plugins\XPLoadMonitor\64\win.xpl
   3b. Careful: not  ...\plugins\XPLoadMonitor\XPLoadMonitor\64  (one folder too
       deep is the most common install mistake there is - the Install Check
       will catch it if it happens).
   3c. Updating from an earlier beta? Windows asks whether to replace files
       that are already there. Choose "Replace the files in the destination".
4. Optional - a desktop shortcut that backs up your settings BEFORE X-Plane
   starts. (Not needed for most people: the plugin backs up your settings
   every time X-Plane starts anyway - see section 3.)
   4a. In XP_Tools, right-click "Start X-Plane (with backup).bat" > Show more
       options > Send to > Desktop (create shortcut).
   4b. Right-click the new shortcut > Properties > Change Icon > Browse > pick
       X-Plane.exe > OK > OK.
   4c. If you use this shortcut, the plugin sees the fresh backup and doesn't
       make a second one.
5. Open the menu: go to X-Plane 12\XP_Tools and double-click
   "X-Plane Troubleshooter.bat". (You can make a desktop shortcut to it the
   same way as in step 4a.)
   5a. Use the one in X-Plane 12\XP_Tools - not the copy in your Downloads.
       If you open the wrong one, it tells you.
6. You can delete the downloaded zip and its unzipped folder now.

XPLoadMonitor is the flight recorder. It runs quietly inside X-Plane and
writes down frame times, pauses and memory use, so the Flight Report can tell
you what happened. It doesn't change how X-Plane flies or looks, and in
testing it made no measurable difference to frame rate.

Windows may warn the first time you run a .bat file ("Windows protected your
PC"). Click "More info" > "Run anyway". The files are plain text - you can open
any of them in Notepad to see exactly what they do.


2. HOW TO USE IT - THE SHORT VERSION
--------------------------------------------------
1. Start X-Plane with "Start X-Plane (with backup)" and fly as usual.
   1a. See a stutter or a freeze? In X-Plane choose Plugins > X-Plane
       Troubleshooter > Mark this moment. The Flight Report then shows what was
       happening at that exact moment - no need to note the time.
2. After the flight - still inside X-Plane - park, set the parking brake and
   shut the engines down. After 15 seconds a small window asks "View your
   post-flight walkaround?". Click View report: it opens in a window in
   X-Plane after 10-30 seconds. Read the AT A GLANCE box at the top.
   "Open full report (browser)" shows the same report with a chart.
   You can also ask for it any time: press Mark twice quickly, or choose
   Plugins > X-Plane Troubleshooter > Show flight report.
   2a. This report covers the flight up to that moment. For the complete one,
       including how the session ended: quit X-Plane, double-click
       "X-Plane Troubleshooter.bat" in XP_Tools, and press 2.
3. If the report says an add-on problem is likely: choose Plugins > X-Plane
   Troubleshooter > Run Install Check to look right away (X-Plane keeps
   running). To fix what it finds: quit X-Plane, open
   "X-Plane Troubleshooter.bat" and press 4 (Fix install problems).

X-Plane replaces its own log (Log.txt) every time it starts. You don't need to
worry about that: XPLoadMonitor saves a copy of each flight's Log.txt when
X-Plane closes, so you can report on any of your last 20 flights later.


3. WHAT EACH MENU OPTION DOES
--------------------------------------------------
IN X-PLANE: Plugins > X-Plane Troubleshooter
   Mark this moment   Press it when you notice a stutter, freeze or blurry
                      scenery. A message confirms it. Easier still: put it on a
                      joystick button or key - in X-Plane's Settings > Keyboard
                      (or Joystick), search for "mark" and pick
                      "X-Plane Troubleshooter: mark this moment".
                      PRESS IT TWICE QUICKLY (within a second) to see the
                      flight report so far - the second press cancels the mark.
   Show flight report (up to now)
                      Builds the report in the background (X-Plane keeps
                      running normally) and shows it in a window you can scroll
                      with the mouse wheel. "Open full report (browser)"
                      opens the browser version with a chart; "Open in
                      Notepad" keeps a text copy open outside X-Plane. Saved
                      as XP_Tools\Reports\Flight_Report_<date>_so_far.txt
                      (and .html)
   Run Install Check  The same Install Check as menu option 3, without
                      quitting X-Plane. It runs in the background at low
                      priority (about a minute) and shows the result in the
                      same window; "Open full report (browser)" opens the
                      browser version. It only LOOKS - to fix anything, quit
                      X-Plane and use option 4. Can also go on a key or
                      button: search for "install check" in Settings >
                      Keyboard. Saved as
                      XP_Tools\Install_Check_<date>_in_sim.txt (and .html)
   Status...          A small window: is the recorder running, how long, how
                      many marks and freezes so far, and how full the graphics
                      card's memory is right now.
   Stall detective    Ticked = on. Click to switch it off or on (remembered).
   Back up settings when X-Plane starts
                      Ticked = on (the default). Each time X-Plane starts, a
                      copy of your preferences (joystick, axes, graphics), the
                      scenery list, plugin settings and aircraft settings goes
                      into Config_Backups - the same backup as menu option 1.
                      It runs in the background in a few seconds. Status...
                      shows what was saved; option 8 (Restore) puts it back.
   After each flight  What happens when you've landed, parked, set the
                      parking brake and shut the engines down (for 15 s):
                         Ask me if I want the report  (the default) - a small
                                         window asks; nothing opens unless
                                         you click View report
                         Show the report automatically
                         Do nothing
                      Remembered in XPLoadMonitor.ini ([AfterFlight] mode=).
   Open Troubleshooter folder   Opens XP_Tools in File Explorer.

THE MENU FILE: X-Plane Troubleshooter.bat
Quit X-Plane before options 3 to 8.

1  START X-PLANE
   Saves a backup of your settings (joystick and axis setup, graphics,
   scenery list, plugin settings, aircraft settings), then starts X-Plane.
   Keeps the newest 20 backups. Starting X-Plane the normal way gives you the
   same backup through the plugin (see "Back up settings when X-Plane
   starts" above) - this option just makes it before X-Plane opens.

2  FLIGHT REPORT
   Lists your last 6 flights. Press Enter for the newest, or type a number.
   The report opens in your web browser (no internet needed - it's a file on
   your PC), with a chart of the whole flight. The same report is saved as a
   text file next to it. See section 4. Changes nothing.
   If Windows asks "How do you want to open this file?", pick your web
   browser (Chrome, Edge, Firefox...), tick "Always use this app", and click
   OK. Windows only asks once.

3  INSTALL CHECK
   Looks through Aircraft, Custom Scenery and plugins for things installed
   the wrong way, and reads X-Plane's log for errors. Writes a report in plain
   English: PROBLEMS first, then WARNINGS, then NOTES. Changes nothing.
   The report opens in Notepad; a browser version (.html) is saved next to
   it. You can also run it from inside X-Plane (see "Run Install Check"
   above).
   It finds things like:
      - aircraft installed twice, or a copy stored inside another copy
      - scenery packs or plugins one folder too deep (X-Plane ignores them)
      - zip files and installers left inside X-Plane's folders
      - two forest packs, or two overlay packs, covering the same area
        (this has caused frame-rate collapses down to 1-2 FPS)
      - plugins built only for Mac or Linux
      - missing scenery libraries and plugin errors from the log
      - known clashes between your navigation data and an aircraft (for
        example the X-Crafts E-Jets FMC crashing at airports whose
        Navigraph data has helicopter approaches, such as KLGA and KJFK)

4  FIX INSTALL PROBLEMS
   Runs the Install Check, then goes through every problem it knows how to
   fix, one at a time:
   4a. It explains the problem and shows exactly what it will do.
   4b. It does nothing unless you type Y. N skips it. Q stops.
   4c. Where there's a real choice (which copy of an aircraft to keep, which
       forest pack stays on) it asks you to pick.
   4d. Folders and files are MOVED to X-Plane 12\Troubleshooter_Holding.
       Scenery packs are only switched off in the scenery list - their folders
       stay where they are.
   Afterwards: start X-Plane and fly a short test.

5  UNDO THE LAST FIX
   Puts back everything the last fix changed. Run it again to undo the fix
   before that.

6  DELETE THE HOLDING FOLDER
   When you're happy after a test flight, this frees the disk space. It lists
   what will go and asks you to type DELETE. After this, Undo can't bring
   those items back.

7  SAFE MODE
   Moves every add-on plugin out of X-Plane (and puts them all back later),
   so you can test "is a plugin causing this?".
   7a. Choose 1 to take them out. Fly the same flight.
   7b. Problem gone? A plugin is the cause. Choose 2 to put them all back,
       then add them back a few at a time by hand to find which one.
   7c. Problem still there? Plugins aren't the cause. Choose 2 to put them
       back.
   X-Plane's own plugins and XPLoadMonitor always stay. Plugins inside an
   aircraft's folder aren't touched. Hardware plugins (panels, throttles)
   move out too, so those devices may not work while in Safe Mode.

8  RESTORE SETTINGS
   Use when a settings change broke something (for example the rudder curve
   or a joystick axis). Pick a backup from before the problem, then choose
   what to restore - "preferences only" is the one for joystick and axis
   problems. It saves your current settings first, so a restore can be undone
   by restoring the "SAFETY_" backup it makes.


4. READING THE FLIGHT REPORT
--------------------------------------------------
Every report comes in two versions with the same facts, side by side in
XP_Tools\Reports: Flight_Report_<date>.html (opens in your browser, with a
chart of frame rate and altitude through the whole flight) and
Flight_Report_<date>.txt (plain text - this is what the window in X-Plane
shows). The text version runs in this order:

AT A GLANCE - a box at the top with the most important findings, one line
   each: OK = fine, NOTE = worth knowing, WARN = a problem. If every line
   says OK, you can stop there.
YOUR MARKS and PAUSES AND FREEZES come next (see below), so the moments you
   noticed are explained first.
FRAME RATE BY PHASE - average FPS on the ground, climbing, cruising,
   descending and on approach, with a bar for each and the lowest marked.
FRAME RATE BY LIGHT - shown when part of the flight was at dusk or at night:
   average FPS in daylight, at dusk/dawn and at night.
WHAT HELD THE FRAME RATE BACK - for each phase, how busy the graphics card
   was. Near 100%: the graphics card is the limit (anti-aliasing, shadows,
   clouds, screen resolution and texture quality matter most). Well under:
   the processor is the limit (world objects, vegetation, traffic, scenery
   loading and plugins matter most). Uses X-Plane's own estimate, which is
   only a hint in between - the report says how to check for sure. Time
   spent at a frame-rate cap (for example a steady 60 FPS) is shown
   separately, because then neither part is the limit.
PAUSES AND FREEZES - every time X-Plane stopped for a second or more, with
   the most likely reason:
      - loading (at the start, or scenery loading as you fly)
      - you (a menu or the Settings screen was open, or you saved the flight -
        X-Plane pauses add-ons while menus are open, so this is normal)
      - a named plugin (XPLoadMonitor saw that plugin working when X-Plane
        stopped - the best clue it can give)
      - the graphics driver, or X-Plane itself
FRAME-RATE COLLAPSE - frame rate fell and stayed down. If memory jumped by
   several GB just before, a scenery combination is usually to blame: run
   the Install Check.
MEMORY - how full your graphics card got (video memory) and where.
      under 75%   fine
      75 - 90%    getting close - adding heavy scenery here could push it over
      over 90%    at the limit - expect stutters or blurry textures
   It also lists any time X-Plane itself ran short of texture memory and
   lowered texture sharpness for a few seconds. On graphics cards with less
   memory this is often the first warning sign. Lowering "Texture Quality" one
   step in X-Plane's graphics settings is the usual cure.

PLUGINS - every plugin that loaded (including ones that come with your
   aircraft or a scenery pack), any that failed to load, and how many pauses
   X-Plane was busy inside each one. It can't measure each plugin's
   frame-rate cost from outside X-Plane - for that, use X-Plane's own
   Plugins > Plugin Admin > Performance tab while flying, or fly the same
   route once in Safe Mode (option 7) and compare the two reports.
GRAPHICS SETTINGS - your screen size and the graphics settings X-Plane
   started with, and any you changed during the flight.

Other sections appear only when they have something to say: BURSTS OF SMALL
HITCHES (several short stutters close together), REPEATING STUTTER (stutters
at a steady beat - usually a plugin), GRAPHICS CHECKS and HOW THE SESSION ENDED.

YOUR MARKS - one entry for every time you chose "Mark this moment": any
   pause, small hitches, frame rate, scenery loading and memory in the minute
   before you pressed it. It also compares the seconds before your press with
   the few minutes before that, so a frame-rate dip or a small stutter (too
   short to count as a hitch) still shows up - for example when flying into
   cloud or when a city comes into view.

ASK FOR HELP - always at the end of the report. A short summary written to
   be copied into a forum post or pasted into an AI: your PC (processor,
   memory, graphics card, screen size, Windows version), X-Plane version and
   graphics settings, the aircraft and route, frame rate by phase, what
   happened (headlines, your marks, the worst pauses), what the tool already
   ruled out, the scenery packs that loaded along your route, your plugins,
   and what your latest Install Check found (with the time it ran; findings
   that don't apply to this flight - a scenery pack that wasn't turned on,
   or a folder that's gone - are left out, with a note). It contains no
   Windows user name, computer name or folder paths. Copy from the line
   "ASK FOR HELP" to the end of the report - or, in the browser version,
   click Copy.

"Brief - only a couple of samples" means XPLoadMonitor only caught one or two
glimpses during a short pause. Treat it as a clue, not proof.


5. WHERE IT KEEPS THINGS (all inside your X-Plane 12 folder)
--------------------------------------------------
   Output\XPLoadMonitor\              flight recordings (session_<date>.csv)
   XP_Tools\Reports\                  Flight Reports
   XP_Tools\Reports\Logs\             copies of Log.txt (newest 20)
   XP_Tools\Install_Check_<date>.txt  Install Check reports (and .html)
   XP_Tools\Fix_Records\              what each fix changed (used by Undo)
   Config_Backups\                    settings backups (newest 20)
   Troubleshooter_Holding\            things the fix moved out of the way
   Plugins_SafeMode\                  plugins parked by Safe Mode

To turn off the "stall detective" part of XPLoadMonitor (the part that looks
at what X-Plane is doing during a pause): in X-Plane, Plugins > X-Plane
Troubleshooter > Stall detective (click to untick). It's remembered in
   Resources\plugins\XPLoadMonitor\XPLoadMonitor.ini  (enabled=0 / enabled=1).


6. TAKING IT OFF AGAIN
--------------------------------------------------
1. Quit X-Plane.
2. If Safe Mode is on, run option 7 and choose 2 to put your plugins back.
3. If Troubleshooter_Holding has anything you want, use Undo first (option 5).
4. Delete the XP_Tools folder and Resources\plugins\XPLoadMonitor.
5. Optional: delete Output\XPLoadMonitor, Config_Backups and
   Troubleshooter_Holding.
X-Plane itself is not changed by any of this.


7. BETA TESTERS: WHAT TO SEND BACK
--------------------------------------------------
Thank you for trying it. During your flights, use "Mark this moment" (see
section 3) whenever you notice something - stutters, freezes, blurry
scenery. After a flight that had a problem (or didn't):
1. Run the Flight Report for that flight.
2. Send the report file (XP_Tools\Reports\Flight_Report_<date>.txt) and a
   line or two about what you saw and when ("froze for 5 seconds on
   approach, around 17:10").
3. Also useful: your graphics card and how much video memory it has, and
   anything in the report that was confusing or wrong.
The reports contain your aircraft name, flight times and positions, and the
names of your add-ons - nothing else. Read one before sending if you like.


8. EXTRA: ROUTE DENSITY CHECK
--------------------------------------------------
Not on the menu - double-click "Route Density Check.bat" in XP_Tools.
X-Plane loads objects for every airport, heliport and seaplane base within
about 5 nm of your track. This counts how many a route passes and where they
bunch up - busy stretches are where loading stutters are most likely.
1. Save your flight plan as an X-Plane 12 .fms file in Output\FMS plans
   (SimBrief and Navigraph can export this).
2. Run it and type the plan's name (for example KLASKLAX01), or two airports
   (for example KLAS KLAX) for a straight-line guess.
3. The first run reads X-Plane's airport list and takes a minute or two.

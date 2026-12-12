![Controller](Icon.png)
# iGameMode

A SwiftUI menu bar experiment for World of Warcraft Retail and League of Legends on macOS. Test a frame cap, change V-Sync or reduce competition from selected apps. No root, network calls, injection or kernel extensions. MIT licensed.

## Build

Use Xcode 26 or newer on macOS 26 or later. Run `zsh build.sh` and open `iGameMode.app`. This builds and signs locally. The build runs config tests in a temporary directory and reads supported local game settings when present. To test the optional meter, run `lua Tests/Meter.lua`.

## Controls

- Choose nonessential apps, then enable **Reduce background priority**. When the WoW or League match executable is frontmost, a small worker requests Darwin background priority for each selected app's main process. Helpers such as browser renderers may be unaffected. Switching away, sleeping or quitting requests normal priority again. The worker exits after losing its connection or eight seconds without a heartbeat. If a worker is forcibly killed, restart the affected app. Avoid selecting voice chat, recording tools or apps already managed by other priority tools.
- With the game closed, adjust an existing enabled WoW foreground FPS cap or disable League V-Sync. Higher caps can increase heat and disabling sync may cause tearing. These changes persist. **Restore** recovers the original value from ~/Library/Application Support/iGameMode while preserving unrelated edits. If an external change conflicts, use the game's settings. Clients may overwrite local settings on launch.
- Supported paths are /Applications/World of Warcraft/_retail_/WTF/Config.wtf and /Applications/League of Legends.app/Contents/LoL/Config/game.cfg. The League setting requires a writable installation. Use Refresh to check the file after quitting the game.

## Measure in WoW

Copy WoW/iGameMeter to the Retail Interface/AddOns directory and enable it before logging in. Warm up, then type `/igm a` for a 60-second baseline. Change one setting, repeat the route and camera motion with `/igm b`. Type `/igm` to compare or `/igm stop` to cancel. Avoid loading screens. Repeat in reverse order. The last two samples use WoW SavedVariables, so log out normally to save.

The meter samples UI OnUpdate intervals. It reports mean FPS, the reciprocal of the mean slowest 1% of intervals, p99 frame time and the number of intervals above 33 ms. These approximate UI pacing. They do not measure physical display presentation or input latency. No live gameplay gain has been established. For League use its built-in FPS display and the same replay segment.

This utility complements [Apple Game Mode](https://support.apple.com/105118). It cannot enable High Power Mode on unsupported Macs or control CPU and GPU clocks. Inspired by [Feral GameMode](https://github.com/FeralInteractive/gamemode).

![Controller](Icon.png)
# iGameMode

A SwiftUI menu bar experiment for World of Warcraft Retail and League of Legends on macOS. Test a frame cap, change V-Sync or reduce competition from selected apps. No root, network calls, injection or kernel extensions. MIT licensed.

## Download for Mac

[Download the Apple silicon beta](https://github.com/eduardoruisjbv/iGameMode/releases/tag/v0.2.0-beta.1) for macOS 26 or later. Open the DMG, drag the app to Applications, eject the image and launch from Applications. The optional WoW addon is in the disk image. Copy iGameMeter into the Retail Interface/AddOns folder with WoW closed.

This community build is ad-hoc signed and has no Apple notarization. Gatekeeper may block the first launch. Verify the published SHA-256 checksum. If in doubt, build from source.

## Build

Use Xcode 26 or newer on macOS 26 or later. Run `zsh build.sh` and open `iGameMode.app`. This builds and signs locally. The build runs config tests in a temporary directory and reads supported local game settings when present. To test the optional meter, run `lua Tests/Meter.lua`.

## Game sessions

A session starts when a game comes to the front and ends when it quits, or after five minutes in the background.

- **Game service.** Turn it on and allow iGameMode once in System Settings › General › Login Items & Extensions. During a session it takes down AWDL, the radio AirDrop and Continuity use to scan, which causes most Wi-Fi ping spikes on a Mac, and gives Spotlight indexing, photo and media analysis, backups and software updates background priority. A running Time Machine backup is stopped and runs again at its next schedule. Everything returns when the session ends, the app quits or hangs (about 10 seconds), or the service stops. AirDrop and Handoff are unavailable during the session.
- **Network.** iGameMode sends one ping per second to your router and, once the game connects, to its server, and warns about 2.4 GHz or a weak signal. Some servers do not answer pings.
- **Focus.** With Run Focus shortcuts on, iGameMode runs your shortcuts named “iGameMode Focus On” and “iGameMode Focus Off” (built with the Set Focus action) at the start and end.
- **Last session.** Peak CPU and GPU temperatures (with iFan Control open), time throttled, server and Wi-Fi latency, and the background apps that used the most CPU. The last 10 sessions are kept.

Charge holding is not included: this Mac's firmware has no key to pause charging, only one that disconnects the charger, which would cycle the battery while you play.

## Controls

- **Automatically lower background priority** is on by default. While a game is frontmost, iGameMode checks the main processes of [supported browsers and productivity apps](Policy.swift) every two seconds. **Eligible** lists candidates, not necessarily affected apps. A process needs at least 5% of one CPU core for two consecutive intervals. Five intervals below 2% release the policy. These are starting thresholds, not benchmarked performance targets. Renderer helpers are outside the sample. A game is World of Warcraft, a League match, an app in a games category or a Steam game, the same detection iFan Control uses.
- **Add app…** puts another app on the list, for example a chat or music app. Games and system apps cannot be added. **Exclude app…** protects a chosen app from priority changes. Exceptions persist across launches. Unknown apps, games and system services are skipped. Exclude browsers you use for voice or video calls. Earlier target lists are ignored on upgrade. The existing on/off preference is preserved.
- Switching away, sleeping or quitting requests normal priority again. Workers also exit after losing their connection or eight seconds without a heartbeat. If a worker is forcibly killed, restart the affected app. Avoid combining priority tools.
- With the game closed, adjust an existing enabled WoW foreground FPS cap or disable League V-Sync. Higher caps can increase heat and disabling sync may cause tearing. These changes persist. **Restore** recovers the original value from ~/Library/Application Support/iGameMode while preserving unrelated edits. If an external change conflicts, use the game's settings. Clients may overwrite local settings on launch.
- **WoW in the background** sets the frame cap WoW uses while it is not the active window. A cap of 10–20 FPS keeps the Mac cooler while you switch to other apps. If the lines are missing, WoW uses its default; **Restore** puts back the exact original lines.
- Supported paths are /Applications/World of Warcraft/_retail_/WTF/Config.wtf and /Applications/League of Legends.app/Contents/LoL/Config/game.cfg. The League setting requires a writable installation. Use Refresh to check the file after quitting the game.

## Measure in WoW

Copy WoW/iGameMeter to the Retail Interface/AddOns directory and enable it before logging in. Warm up, then type `/igm a` for a 60-second baseline. Change one setting, repeat the route and camera motion with `/igm b`. Type `/igm` to compare or `/igm stop` to cancel. Avoid loading screens. Repeat in reverse order. The last two samples use WoW SavedVariables, so log out normally to save.

The meter samples UI OnUpdate intervals. It reports mean FPS, the reciprocal of the mean slowest 1% of intervals, p99 frame time and the number of intervals above 33 ms. These approximate UI pacing. They do not measure physical display presentation or input latency. No live gameplay gain has been established. For League use its built-in FPS display and the same replay segment.

This utility complements [Apple Game Mode](https://support.apple.com/105118). It cannot enable High Power Mode on unsupported Macs or control CPU and GPU clocks. With [iFan Control](https://github.com/eduardoruisjbv/iFan-Control) running, the panel also shows CPU, GPU and battery temperatures and the active fan profile. Inspired by [Feral GameMode](https://github.com/FeralInteractive/gamemode).

## Open at login

Move the app to its permanent location before enabling **Open at login**. macOS starts it in the background when you sign in. Turn the switch off to remove the login item. If approval is pending, choose **Review in Settings…**. Automatic scheduling follows your saved preference and requires a supported game in front.

## Frame pacing

Close the game and open **Frame pacing…**. Choose one game and apply a preset. The saved preset stays in the config until you restore it. **Restore previous** recovers the two settings in effect just before the first preset. It preserves earlier individual backups.

| Preset | Target | V-Sync | Intended test |
| --- | --- | --- | --- |
| Smooth 60 | 16.67 ms | On | Steady presentation on a fixed 60 Hz display |
| Sync 120 | 120 FPS ceiling | On | Compare against Smooth 60 on a fixed 60 Hz screen. The screen still refreshes every 16.67 ms. |
| Capped 60 | 16.67 ms | Off | Compare latency and tearing at the same cap |
| Fast 120 | 8.33 ms | Off | Test higher throughput if the machine can sustain it |

These are game-native settings. The utility does not intercept graphics calls or schedule individual Metal frames. A target cannot guarantee stable delivery. League uses community-documented [FrameCapType codes](https://github.com/WelFedTed/LoL-Config/blob/master/MainWindow.xaml.cs) 5 and 7. Verify the actual cap in the video menu as client versions can differ. WoW requires an existing enabled foreground cap and a vsync setting.

League summaries come from up to three recent completed local game logs. Frame time standard deviation includes spikes and may reflect loading or focus changes. In WoW, toggle the optional graph with `/igm graph`. Each column shows the longest UI frame interval in roughly 100 ms, clipped at 66 ms, with a white reference at 16.67 ms. The graph adds overhead, so keep it in the same state across comparison runs.

# Dimly

Dimly is a macOS menu bar app that gradually dims each display when you stop using the keyboard and mouse. You can keep a task visible across the room while lowering the brightness of your OLED monitor.

## Display support

Dimly runs on macOS 14 or later. Each display in an extended desktop has its own controls, presets and idle rules.

- Built-in displays use Apple DisplayServices.
- On Apple silicon, Dimly discovers external DDC/CI monitors across brands. It matches the display path and EDID, checks the features the monitor advertises, reads their actual values and scales hardware ranges to percentages. Input and color menus require a list of choices from the monitor.
- If hardware brightness cannot be read or the connection cannot be matched reliably, **Software dimming** uses a click-through overlay on that display. At 100% it disappears. This changes the visible image, not the backlight. Other readable controls remain available.

Adapters, docks, HDR modes and firmware affect DDC support. Dimly uses private macOS APIs that can change after system updates. Real hardware testing so far covers built-in MacBook brightness and the Dell S3225QC brightness path in the earlier version. Multi-monitor routing and additional controls have been tested with simulated devices.

## Build and run

Install Xcode with the Swift toolchain, then run the following commands from the project directory.

    swift test
    sh build.sh
    open build/Dimly.app --args --show

To edit the project in Xcode, open Package.swift.

## Quick controls

Click the sun in the menu bar and choose a display by name. Drag a slider or click its number to type an exact value. On a display with volume control, click the speaker to set volume to zero and click again to restore it.

- **Work**, **Night**, and **Cinema** start at 60%, 20%, and 85% brightness. Use the ellipsis to save your own presets, replace one, or move it to the front. Each saved preset captures brightness, contrast and sharpness where available.
- **Dimming** sets three idle times in minutes, their brightness limits and the fade duration. Click a time and enter minutes (e.g. `2.5` or `2,5`) or `2:30`, then press Return. Values round to 30-second steps between 30 seconds and 240 minutes. Times must increase. Dimly uses the lowest applicable limit and never raises brightness to meet it. Keyboard or pointer activity ends idle dimming.
- **Picture** appears when picture controls are available. Available controls depend on the monitor’s replies. Before switching inputs, make sure you can use the monitor buttons to return to your Mac.
- **Rules** can cap brightness between two local hours. Add a running app to override idle dimming while it is in front. For voice workflows or video, choose **Keep bright**. The night limit still applies. Voice and playback alone do not reset the idle timer.
- **Usage** shows time awake and time at or above 80% in this session. Sleep, display reconfiguration or quitting starts a new session. An optional four-hour reminder changes the menu bar icon. The monitor’s reported usage hours are independent of these counters. Dimly does not run pixel maintenance.

The pause menu suspends automation on all displays. Manual controls remain available. macOS display sleep settings still apply.

### Optional keyboard shortcuts

Turn on **Global shortcuts** in the gear menu. Hold Control and Option together with the following keys.

| Key | Action |
| --- | --- |
| Up / Down | Adjust brightness on the display under the pointer |
| Right / Left | Adjust monitor volume |
| M | Mute or restore monitor volume |

The volume shortcuts target the monitor under the pointer. If only one monitor supports volume, they also work from other screens.

## Troubleshooting

If hardware control is unavailable, enable DDC/CI in the monitor menu, check the cable or dock, then choose **Refresh displays** in the gear menu. Reconnecting resets manual software dimming.

A preset or HDR mode may lock some settings. Dimly checks returned values after adjustment. Input switching can interrupt communication.

Quitting normally restores any display Dimly has dimmed. After a crash, you may need to restore brightness manually.

To test hardware control, quit Dimly and run the command below. It briefly lowers each DDC display’s brightness by one percentage point where possible and attempts to restore the original setting.

    build/Dimly.app/Contents/MacOS/Dimly --probe

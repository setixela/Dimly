# Dimly

Dimly is a macOS menu bar app that gradually dims each display when you stop using the keyboard and mouse. You can keep a task visible across the room while lowering the brightness of your OLED monitor.

## Supported setup

- An Apple silicon MacBook Pro running macOS 14 or later
- One optional external Dell S3225QC with DDC/CI enabled

Dimly adjusts hardware brightness. It uses private macOS APIs (DisplayServices and IOAVService), so compatibility may change after a macOS update.

## Build and run

Install Xcode with the Swift toolchain, then run the following commands from the project directory.

    swift test
    sh build.sh
    open build/Dimly.app --args --show

To edit the project in Xcode, open Package.swift.

## Quick controls

Click the sun in the menu bar and choose a display by name. Drag a slider or click its number to type an exact value. On the Dell, click the speaker to set volume to zero and click again to restore it.

- **Work**, **Night**, and **Cinema** start at 60%, 20%, and 85% brightness. Use the ellipsis to save your own presets, replace one, or move it to the front. Each saved preset captures brightness, contrast and sharpness where available.
- **Dimming** sets three idle times in minutes, their brightness limits and the fade duration. Times must increase. Dimly uses the lowest applicable limit and never raises brightness to meet it. Keyboard or pointer activity ends idle dimming.
- **Picture** appears on the Dell. Available controls depend on the monitor’s replies. Before switching inputs, make sure you can use the monitor buttons to return to your Mac.
- **Rules** can cap brightness between two local hours. Add a running app to override idle dimming while it is in front. For voice workflows or video, choose **Keep bright**. The night limit still applies. Voice and playback alone do not reset the idle timer.
- **Usage** shows time awake and time at or above 80% in this session. Sleep, display reconfiguration or quitting starts a new session. An optional four-hour reminder changes the menu bar icon. The Dell’s reported usage hours are independent of these counters. Dimly does not run pixel maintenance.

The pause menu suspends automation on both displays. Manual controls remain available. macOS display sleep settings still apply.

### Optional keyboard shortcuts

Turn on **Global shortcuts** in the gear menu. Hold Control and Option together with the following keys.

| Key | Action |
| --- | --- |
| Up / Down | Adjust brightness on the display under the pointer |
| Right / Left | Adjust Dell speaker volume |
| M | Mute or restore Dell speaker volume |

## Troubleshooting

If the Dell does not respond, check DDC/CI in the monitor menu, disconnect other external displays, and click **Refresh displays**.

DDC controls other than brightness are experimental on the S3225QC. A preset or HDR mode may lock some settings. Dimly checks returned values after adjustment. Input switching can interrupt communication.

Quitting normally restores any display Dimly has dimmed. After a crash, you may need to restore brightness manually.

To test hardware control, quit Dimly and run the command below. It briefly lowers the Dell’s brightness by one percentage point and attempts to restore the original setting.

    build/Dimly.app/Contents/MacOS/Dimly --probe

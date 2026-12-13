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

## Set up dimming

1. Click the sun icon in the menu bar and choose a display.
2. Turn on **Auto-dim when idle** for that display.
3. Set the idle time and brightness limit for each of the three steps. Choose how long each fade takes.

Dimly saves each display’s settings automatically. A step only lowers brightness if the display is brighter than its limit. Move the pointer or press a key to restore the original brightness.

**Pause** suspends dimming on both displays. Use it during video playback or voice sessions if you want steady brightness. Voice activity and video playback do not reset the idle timer. Your macOS display sleep settings still apply.

## Troubleshooting

If the Dell does not respond, check DDC/CI in the monitor menu, disconnect other external displays, and click **Refresh displays**.

Quitting normally restores any display Dimly has dimmed. After a crash, you may need to restore brightness manually.

To test hardware control, quit Dimly and run the command below. It briefly lowers the Dell’s brightness by one percentage point and attempts to restore the original setting.

    build/Dimly.app/Contents/MacOS/Dimly --probe

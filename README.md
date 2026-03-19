# Flappy Lid

`Flappy Lid` is a macOS app that uses the MacBook lid angle sensor as a game controller.

Open and close the lid to move the bird, dodge pipes, and keep the run alive. This repository also includes the lower-level lid sensor wrapper plus two audio experiments that map lid motion to sound.

## What Is In This Repo

- A native macOS app written in Objective-C and AppKit
- A `LidAngleSensor` wrapper around the internal HID device
- `FlappyBirdView`, a lid-controlled Flappy Bird-style game
- `CreakAudioEngine`, which maps lid velocity to a creaking door loop
- `ThereminAudioEngine`, which maps lid angle and movement to a synthesized tone

## How It Works

The app looks for a specific Apple HID sensor device and reads feature reports to get the current lid angle. The game smooths those readings, maps the usable angle range to vertical bird movement, and updates the scene on a timer.

Current gameplay behavior:

- Move the MacBook lid to fly
- The game starts once lid movement is detected
- Hit a pipe, the ground, or the ceiling to lose
- Click or press `Space` to restart after game over

## Hardware Notes

This project currently matches a specific Apple lid sensor configuration in code:

- Vendor ID: `0x05AC`
- Product ID: `0x8104`
- Usage Page: `0x0020`
- Usage: `0x008A`

That means compatibility is hardware-dependent. If the app launches but does not react to lid movement, your machine may expose the sensor differently or not expose it at all.

## Build

Open `LidAngleSensor.xcodeproj` in Xcode and run the `LidAngleSensor` target.

This project currently uses:

- Objective-C / AppKit
- Xcode project format from Xcode 26
- macOS deployment target `26.0`

If command-line builds fail because of signing, you can compile locally with signing disabled:

```bash
xcodebuild -project LidAngleSensor.xcodeproj \
  -scheme LidAngleSensor \
  -configuration Debug \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build
```

## Project Structure

- `LidAngleSensor/LidAngleSensor.m`: HID discovery and lid-angle reads
- `LidAngleSensor/FlappyBirdView.m`: game loop, collision detection, and drawing
- `LidAngleSensor/CreakAudioEngine.m`: sample-based creak audio experiment
- `LidAngleSensor/ThereminAudioEngine.m`: synthesized theremin audio experiment

## Credits

This project started from the original `LidAngleSensor` idea and has been adapted here into a game-oriented experiment.

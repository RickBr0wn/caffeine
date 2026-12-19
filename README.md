# Caffeine

A macOS menu bar app that prevents your display from sleeping.

![Caffeine menu bar icon](images/caffeine01.png)

## Features

- Lives in the menu bar, no Dock icon
- Left-click the cup to toggle sleep prevention on/off, right-click (or Control-click) for the menu
- Animated cup icon shows whether Caffeine is on
- Optional countdown timer: 15 min, 30 min, 1 hr, 2 hrs, 5 hrs, indefinitely, or until a time you pick
- Remembers your last-used duration between launches
- Remaining time shown next to the menu bar icon
- Pause while your screen is locked, then carry on with the time that was left when you unlock
- Allow display to sleep: keep the Mac awake for downloads and builds while the screen turns off
- Turn off automatically when the battery drops to 20% (on by default, laptops only)
- Notification when a timed session expires
- Launch at Login support
- Activate at Launch support
- Siri and Shortcuts actions: Turn On (with an optional duration), Turn Off, Toggle, and Is Caffeine On?

## Screenshot

![Caffeine popover](images/caffeine03.png)

## Requirements

- macOS 13.0+
- Xcode 15+

## Getting Started

1. Clone the repo and open `Caffeine.xcodeproj` in Xcode
2. Set your Development Team under **Signing & Capabilities**
3. Build (Cmd+B), then drag `Caffeine.app` from the build folder to `/Applications`

## Making a release

`scripts/release.sh` runs the tests, archives, signs with Developer ID, builds `Caffeine-<version>.dmg`, notarises and staples it, ready to attach to a GitHub release. It needs a paid Apple Developer account and the one-off setup described at the top of the script.

To check the build and disk image without an account, run `scripts/release.sh --skip-notarize`. That image is only signed for development, so it will only open on your own Mac.

Bump the version in Xcode (target > General > Version and Build) before releasing.

## Running the tests

```sh
xcodebuild test -project Caffeine.xcodeproj -scheme Caffeine -destination 'platform=macOS'
```

## How it works

Uses an `IOPMAssertion` to tell macOS not to sleep: `PreventUserIdleDisplaySleep` normally, or `PreventUserIdleSystemSleep` when "Allow display to sleep" is on. The assertion is released when Caffeine is toggled off, when a timer expires, when the screen locks (if "Pause while locked" is on), when the battery guard fires, or when the app quits.

You can verify it's active from Terminal:

```sh
pmset -g assertions
```

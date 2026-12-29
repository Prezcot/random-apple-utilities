# Toolbelt

A menu-bar app for macOS 14+ that holds small utilities ("modules"). Turn modules on in Settings; their controls show up when you click the menu-bar icon.

## Using it

- Click the menu-bar icon to open the panel. It shows the controls for the modules you've turned on, with tabs once two or more are on.
- Open Settings from the panel's footer button (or ⌘, while the panel is open), or by opening Toolbelt again from Finder or Spotlight. Toolbelt shows in the Dock only while Settings is open.
- On first launch, Settings opens with a welcome message and Toolbelt turns on Launch at login. You can switch it off in Settings.

## Modules

- **Night Shift Forever**: keeps Night Shift on until you turn it off, with a warmth slider. It needs no permissions.
  - **On**: sets Apple's Night Shift schedule so it always ends 11 to 12 hours from now, moves it on every hour, and turns Night Shift back on whenever macOS switches it off. After you quit Toolbelt, Night Shift stays on until that schedule ends.
  - **Off**: turns Night Shift off and sets the schedule to Off, so macOS doesn't turn it back on.
  - **Warmth**: drag the slider to preview the warmth, even while Night Shift is off. A warmth change made in System Settings shows up in the slider.
  - **Turning the module off** in Settings puts back the Night Shift setup you had before. Quitting Toolbelt leaves Night Shift as it is.

  It uses Apple's private CoreBrightness framework (the same approach as [Shifty](https://github.com/thompsonate/Shifty) and [nightlight](https://github.com/smudge/nightlight)), so Toolbelt can't ship on the Mac App Store.

- **Charge Limit**: stops charging at a limit you pick (50% to 95%) and drains the battery back to it when it's above. It needs an Apple silicon MacBook with macOS 26.4 or later.
  - It sets macOS's own charge limit, so macOS does the work, including while the Mac sleeps or Toolbelt isn't running.
  - **The level in the panel** is measured from the battery's own charge readings. macOS can show a few percent more, and applies the limit to its own number, so the panel shows both when they differ.
  - **Below 80%** needs macOS 27. macOS asks for an administrator password each time you set one, because it keeps those limits in a root-owned settings file. Toolbelt never sees the password and installs no helper.
  - **Battery calibration**: every few weeks macOS ignores all limits and charges to 100%. Afterwards it drains back to your limit by itself. macOS only checks whether it's done about every 12 hours, so the battery can stay at 100% for a while. Reconnecting the charger once the battery is full starts the drain right away.
  - **Turning the module off** in Settings removes the limit if Toolbelt set it. Quitting Toolbelt leaves it in place.
  - Don't run it alongside AlDente or another charge limiter. They change the same setting.

  It uses Apple's private PowerUI framework. Setting a limit below 80% was first worked out by [ampere](https://github.com/az-code-lab/ampere) and [batt](https://github.com/charlie0129/batt).

## Build

You'll need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
make run      # build, copy to /Applications, and launch
make project  # just generate Toolbelt.xcodeproj to open in Xcode
make icons    # redraw the app and menu-bar icons from scripts/make-icons.swift
```

`make build` runs `make icons` first, so edit the script rather than the files in `Toolbelt/Assets.xcassets`.

## Adding a module

1. Create a folder under `Toolbelt/Modules/`.
2. Write a class that conforms to `ToolbeltModule` (see `ToolbeltModule.swift`). Mark it `@Observable` so its panel updates when its state changes.
3. Add it to `ModuleRegistry.makeAll()`.

If the module needs a macOS permission, list it in `permissions`. Toolbelt asks for it when the module is turned on. Add new permissions to `ModulePermission.swift`.

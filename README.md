<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Headroom icon">
</p>

<h1 align="center">Headroom</h1>

<p align="center">
  See what’s slowing your Mac down, from the menu bar.
</p>

<p align="center">
  <a href="https://github.com/oobagi/headroom-macos/releases/latest/download/Headroom.zip">Download</a> &middot;
  <a href="#settings">Settings</a> &middot;
  <a href="https://github.com/oobagi/headroom-macos/issues">Issues</a> &middot;
  <a href="LICENSE">License</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.4%2B-blue" alt="macOS 14.4 or later">
  <img src="https://img.shields.io/badge/license-MIT-green" alt="MIT">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark.png">
    <img src="assets/panel-light.png" width="424" alt="Headroom’s panel, with a swap chart, memory by app, CPU and disk">
  </picture>
</p>

When a Mac runs out of memory, it moves data to the disk, which is called swap. A little is normal. A lot makes everything slow, and “memory used” won’t tell you, because macOS keeps memory full on purpose. Headroom watches swap instead, and shows which apps are behind it.

## Install

[Download Headroom for Mac](https://github.com/oobagi/headroom-macos/releases/latest/download/Headroom.zip) · macOS 14.4 or later · Apple silicon and Intel

Unzip the download, drag **Headroom.app** into **Applications**, and open it.

## Using Headroom

- The chart shows swap over the last hour or day, with macOS’s own memory pressure rating below it. Point at it to see any moment.
- Each tile is an app, sized by the memory it uses. Click one to see what’s inside, like the projects your Node processes belong to.
- iPhone simulators, Android emulators and Docker containers have a Stop button.
- Option-click the menu bar icon to open Activity Monitor.

Headroom sends a notification when swap stays critical, and names the app using the most memory. History stays on your Mac.

## Settings

Click the gear, or right-click the menu bar icon, and choose **Settings**.

- Show a chart, a number or both in the menu bar. The number can be swap, CPU or free disk space.
- Hide the parts of the panel you don’t need.
- Warning levels match your Mac’s memory, or you can set your own.
- Choose when to be notified, or never.
- Run a command after stopping containers, for example to shut down Docker too.
- Pick a light or dark panel and any color.
- Set a keyboard shortcut that opens the panel from anywhere.
- Turn on **Launch at Login**.

macOS hides menu bar icons that don’t fit beside the notch. If Headroom’s icon goes missing, the shortcut still works, and so does opening the app again.

## Updates

Headroom checks GitHub at launch and once a day, which you can turn off. A dot on the menu bar icon means a new version is out. Click **Update** in the panel to download it, verify its signature, and restart.

## Build from source

Install the Xcode Command Line Tools, then run:

```sh
git clone https://github.com/oobagi/headroom-macos.git
cd headroom-macos
./build.sh --install
```

This builds Headroom for your Mac, copies it to `~/Applications`, and opens it. `./test.sh` runs the tests.

## More menu bar apps

[Mixy](https://github.com/oobagi/mixy-macos), a volume slider for every app and [Cappuccino](https://github.com/oobagi/cappuccino-macos), which keeps your Mac awake.

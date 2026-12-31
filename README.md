<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Snipr app icon">
</p>

<h1 align="center">Snipr</h1>

<p align="center">
  A lightweight screenshot and annotation tool for macOS.
</p>

<p align="center">
  <a href="https://github.com/xiaojundebug/Snipr/releases/download/v0.1.0/Snipr-0.1.0.zip"><strong>Download Snipr</strong></a> · macOS 26+ · English / <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/xiaojundebug/Snipr/releases/latest"><img src="https://img.shields.io/github/v/release/xiaojundebug/Snipr" alt="GitHub Release"></a>
  <a href="https://github.com/xiaojundebug/Snipr/releases"><img src="https://img.shields.io/github/downloads/xiaojundebug/Snipr/total" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

<p align="center">
  <a href="docs/images/capture.png"><img src="docs/images/capture.png" width="49%" alt="Snipr annotating a sample chart in Light Mode"></a>
  <a href="docs/images/capture-dark.png"><img src="docs/images/capture-dark.png" width="49%" alt="Snipr annotating the same chart in Dark Mode"></a>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#development">Development</a>
</p>

## Features

- **Capture** a region or an entire window. Set a timer if you need a moment to open a menu.
- **Scroll** through a long page or document and preview the stitched image as you go.
- **Annotate** with arrows, shapes, text, and numbered steps. Sketch freehand or spotlight a detail.
- **Blur or pixelate** a rectangle or brush over an irregular area.
- **Extract text and colors** from the screen. Copy colors as HEX or RGB values.
- **Pin** a screenshot above other windows for reference, copy it to the clipboard, or save it as a PNG.
- **Revisit a capture** in History to move an arrow, edit text, or add a note without taking another screenshot.

## Get started

Snipr requires a Mac with Apple silicon running macOS 26 or later.

[Download Snipr 0.1.0 (ZIP)](https://github.com/xiaojundebug/Snipr/releases/download/v0.1.0/Snipr-0.1.0.zip) · [All releases](https://github.com/xiaojundebug/Snipr/releases)

1. Unzip `Snipr-0.1.0.zip` and drag `Snipr.app` into **Applications**.
2. Open Snipr. This build is self-signed and has not been notarized by Apple. If macOS cannot verify the developer, check that you trust the source before choosing **Open Anyway** in **System Settings → Privacy & Security**.
3. Allow screen recording when prompted, then relaunch Snipr.

Choose **Capture Area** and drag to select a region. You can customize global shortcuts for area capture, scrolling capture, and text extraction in Settings.

## Privacy

Text recognition runs on your Mac. History stores captures locally. You can choose how many to keep in Settings.

> [!IMPORTANT]
> History saves the original image, including pixels beneath blurred or pixelated areas.
> To clear existing history and stop keeping new captures, set **Captures to keep in history** to **0** in **Settings → Capture**.

## Development

See the [development guide](docs/development.md) to build, test, and package Snipr, or explore the [architecture](docs/architecture.md) to see how captures work.

## License

[MIT](LICENSE) © 2026 xiaojundebug

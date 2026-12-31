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
  <a href="#demos">Demos</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#development">Development</a>
</p>

## Features

- **Capture** a region or window, set a timer, or scroll through a long page.
- **Annotate** with rectangles, ellipses, lines, and arrows. Add text or number each step and attach a note.
- **Draw and highlight** with the freehand pen, mark a passage with the highlighter, or spotlight a detail.
- **Pixelate or blur** a rectangular selection or brush over an irregular area.
- **Pin or export** a capture. Keep it above other windows, copy it to the clipboard, or save it as a PNG.
- **Extract text and pick colors** on your Mac. Copy colors as HEX or RGB values.
- **Reopen a capture** from History to edit existing annotations.

## Demos

### Capture and annotate

Use shapes and arrows to highlight details and numbered notes to explain steps. Pixelate sensitive information or spotlight a specific area.

![A rectangle, arrow, and numbered note on the left. A pixelated download count and a spotlight on the peak on the right.](docs/images/annotations.svg)

### Scrolling capture

Preview the stitched image beside the page as you scroll.

<p align="center">
  <a href="docs/images/scroll.png"><img src="docs/images/scroll.png" width="640" alt="A scrolling list beside a preview of the stitched image"></a>
</p>

### Pin to screen

Keep a screenshot in view as you switch windows.

<p align="center">
  <a href="docs/images/pin.png"><img src="docs/images/pin.png" width="640" alt="An annotated screenshot pinned above a document"></a>
</p>

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>Color picker</h3>
      <a href="docs/images/color.png"><img src="docs/images/color.png" width="100%" alt="Magnified pixel grid and color value"></a>
      <p>Use the magnifier to copy a pixel’s HEX or RGB value.</p>
    </td>
    <td width="50%" valign="top">
      <h3>Text recognition</h3>
      <a href="docs/images/ocr.png"><img src="docs/images/ocr.png" width="100%" alt="Original image beside editable recognized text"></a>
      <p>Extract text on your Mac and check it against the original before copying.</p>
    </td>
  </tr>
</table>

## Interaction details

<details>
<summary><strong>Shape recognition with the pen</strong></summary>

Release immediately to keep a freehand stroke. Pause for about half a second before releasing to snap it to a line, rectangle, or ellipse.

![The same strokes drawn freehand on the left and recognized as a rectangle and an ellipse on the right](docs/images/pen.svg)

</details>

<details>
<summary><strong>Adjust the selection after annotating</strong></summary>

Annotations stay in place when you move or resize the selection. Lines beyond the edge fade and reappear as you expand it.

![The rectangle fades beyond the selection and reappears as the edge moves back. The arrow stays on target.](docs/images/selection.svg)

</details>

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
> History and pins retain the original image, including pixels beneath blurred or pixelated areas. Open pins remain editable after you clear History.
> To clear existing history and stop keeping new captures, set **Captures to keep in history** to **0** in **Settings → Capture**.

## Development

See the [development guide](docs/development.md) to build, test, and package Snipr, or explore the [architecture](docs/architecture.md) to see how captures work.

## License

[MIT](LICENSE) © 2026 xiaojundebug

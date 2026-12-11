<p align="center"><img src="assets/seamframe.svg" width="128" height="128" alt="Seamframe icon"></p>

<h1 align="center">Seamframe</h1>

**English** · [Português (Brasil)](README.pt-BR.md) · [Website](https://rebquaker.github.io/Seamframe/) · [Download](https://github.com/rebquaker/Seamframe/releases/latest)

Open-source capture card viewer (tested with Fifine, works with any UVC card) written in **Rust + QML**.
The goal is to use a PC as the display for a console such as an Xbox. Seamframe shows the card's video
and plays its audio in fullscreen. On the GPU it generates intermediate frames to take a 30 fps source
to 60/120/144 fps, and it applies upscaling and filters.

## Features

- **Video capture** through Media Foundation (MJPG, YUY2, NV12, RGB32). The card is detected
  automatically, and you can also pick the device and format by hand.
- **Audio** from the card is passed through to the output you choose. The buffer corrects drift between
  the two devices' clocks, and you get volume, mute and an adjustable delay to sync it with the video.
- **Frame generation** on the GPU:
  - *Motion interpolation* uses its own optical flow: hierarchical 3-level, bidirectional block
    matching with half-pixel refinement. It picks the best vector per pixel and prefers "no motion",
    which keeps the HUD stable. Where something is occluded, it falls back to warping from one side.
  - *Frame blending* is available as a simpler mode.
  - Frame pacing uses the device timestamps, which absorbs USB jitter.
- **Upscaling**: AMD FSR 1.0 EASU (a port of the reference code), Catmull-Rom bicubic or bilinear.
- **Sharpening**: AMD FSR 1.0 RCAS.
- **Filters**:
  - noise and MJPEG artifact reduction (bilateral);
  - deband;
  - brightness, contrast, saturation, vibrance and gamma.
- **Display**:
  - fit, stretch, fill and integer scaling;
  - VSync, Mailbox or Immediate presentation;
  - FPS limit.
- **QML interface**:
  - a panel with side navigation and quick presets (Low latency, Balanced, Quality, Light);
  - a thin OSD strip at the top;
  - a "no signal" screen, toasts that confirm shortcuts, and labels for the comparator.
  - Settings are saved automatically.
- **Updates**: a discreet notice when a new release is out, and one-click self-update.
- **Languages**: English, Portuguese and Spanish, picked from the system language. To add a language,
  add a table to [qml/I18n.qml](qml/I18n.qml).

### About DLSS / FSR 2-3 / driver frame generation

DLSS, FSR 2/3 and DLSS 3 frame generation need data that only the game engine has: motion vectors,
depth and camera jitter. A captured HDMI signal carries none of that, so these technologies cannot be
integrated here. Instead, the project uses:

- its own optical flow to generate frames;
- FSR 1.0 (EASU + RCAS), which is spatial and works on any image.

These driver-level alternatives work outside this program:

- **AMD Fluid Motion Frames (AFMF)**;
- **NVIDIA RTX Video Super Resolution**;
- **Lossless Scaling**.

## Download

1. Get `Seamframe-v<version>-windows-x64.zip` from the
   [latest release](https://github.com/rebquaker/Seamframe/releases/latest).
2. Extract it to a folder you can write to, such as `Documents\Seamframe`.
3. Run `seamframe.exe`.

Requires Windows 10/11 x64 and a GPU with DirectX 12 or Vulkan. The zip already includes Qt and the
Visual C++ runtime.

### Updates

Seamframe checks GitHub for a new release a few seconds after it starts and then every 6 hours. You can
turn this off in **General › Updates**. When there is a new version, a short notice appears and the
panel header shows a small "available" pill.

**Update and restart** downloads the new zip, checks it against the published SHA-256, replaces the
files and opens the new version. Your settings are kept, because they live in `%APPDATA%`. This works
for copies extracted from the release zip into a writable folder. A development build, or a copy in a
read-only folder, shows the notice and a download link instead.

## Building from source

### Requirements


- Windows 10/11 x64
- Rust stable (MSVC), tested with 1.100
- Qt 6 for MSVC, with the Qt Quick and Qt Quick Controls modules. Tested with 6.10.3 in
  `C:\Qt\6.10.3\msvc2022_64`.
- Visual Studio 2022 Build Tools (C++)
- A GPU with DirectX 12 or Vulkan

Qt's `qmake` must be on `PATH`, or the `QMAKE` variable must point to it:

```powershell
$env:PATH = "C:\Qt\6.10.3\msvc2022_64\bin;$env:PATH"
```

### Build and run

```powershell
cargo build --release
cargo run --release
```

To run the `.exe` outside `cargo`, the Qt DLLs must be on `PATH` or copied next to the executable.
To build a folder you can distribute:

```powershell
mkdir dist; copy target\release\seamframe.exe dist\
windeployqt --release --qmldir qml dist\seamframe.exe
```

Debug builds log to the console. Change the log level with `$env:RUST_LOG="debug"`.

## Usage

1. Connect the console to the card, and the card to the PC. A USB 3 port is preferred.
2. Open the program. It finds the card by itself, for both video and audio, by looking for names such
   as "fifine", "capture" and "hdmi".
3. Open the panel with **Esc** or **F1** (or right-click) to adjust settings.

| Shortcut | Action |
|---|---|
| Esc / F1 / Tab / right-click | Open or close the panel |
| F11 / Alt+Enter / double-click | Fullscreen |
| F2 | OSD |
| F3 | Turn frame generation on or off |
| F4 | Show motion vectors (debug) |
| C | Side-by-side comparator: RAW (unprocessed) on the left, processed on the right |
| M | Mute |

### Tips

- **Format**: USB 2.0 cards usually deliver 1080p60 only in MJPG. With a 30 fps source, frame generation
  raises the output to the monitor's refresh rate.
- **Greyish blacks or crushed shadows**: change *Colour range* (Limited or Full) to match the Xbox video
  settings.
- **Stutter with frame generation**: increase the *Pacing buffer*. For lower latency, reduce the buffer
  or turn frame generation off (F3).
- **Audio ahead of the video**: increase *Audio delay*. Frame generation adds about one source frame of
  latency (~33 ms at 30 fps), plus the pacing buffer.
- **Compression artifacts**: raise *Noise / MJPG artefact reduction* a little before adding more sharpening.

Settings are stored in `%APPDATA%\Seamframe\settings.json`. Delete the file to restore the defaults.
Settings from the old version (`%APPDATA%\CapCardFrameGen`) are copied over automatically on the first
run.

## Architecture

```
Capture (Media Foundation) ──► queue ──► Render (wgpu, DX12/Vulkan) ──► native child window
                                          upload → YUV→RGB → prefilters → luma pyramid
                                          → motion estimation → interpolation
                                          → FSR1 EASU → RCAS → present
Audio (cpal / WASAPI): card input ──► ring buffer with resampling ──► output
QML (cxx-qt): main window, panel and OSD ◄── settings and stats JSON
```

| File | Role |
|---|---|
| [src/main.rs](src/main.rs) | Starts Qt and loads the QML |
| [src/controller.rs](src/controller.rs) | `AppController` QObject (the cxx-qt bridge to QML) |
| [src/engine.rs](src/engine.rs) | Shared state, threads and the frame queue |
| [src/capture.rs](src/capture.rs) | Video capture through Media Foundation |
| [src/audio.rs](src/audio.rs) | Audio passthrough with drift control |
| [src/render.rs](src/render.rs) | GPU pipeline and frame pacing |
| [src/video_window.rs](src/video_window.rs) | Child HWND that wgpu draws into |
| [src/settings.rs](src/settings.rs) | Persistent settings |
| [src/shaders/](src/shaders/) | WGSL shaders (conversion, filters, motion, interpolation, FSR1) |
| [qml/](qml/) | User interface |

Rust/wgpu draws the video into a Win32 child window that covers the QML window. The child window ignores
the mouse, so clicks and keys still reach QML. The panel and the OSD are separate QML windows on top.

## Releases

The [Release workflow](.github/workflows/release.yml) builds Windows x64 on every push to `main`.
Each build is kept as a workflow artifact for 14 days. To publish a version:

1. Bump `version` in [Cargo.toml](Cargo.toml) and run `cargo build`, so `Cargo.lock` follows.
2. Add `release-notes/v<version>.md`. It becomes the release description.
3. Push to `main`. If the tag `v<version>` doesn't exist yet, the workflow creates it and publishes
   the release with the zip and its `.sha256`.

The [website](https://rebquaker.github.io/Seamframe/) lives in [site/](site/) and is published by the
[Pages workflow](.github/workflows/pages.yml). For it to work, the repository's
**Settings › Pages › Source** must be set to **GitHub Actions** once.

## License

Seamframe is free software: you can redistribute it and/or modify it under the terms of the
**GNU General Public License, version 2 or (at your option) any later version**, as published by the
Free Software Foundation. See [LICENSE](LICENSE).

This program is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even
the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

`SPDX-License-Identifier: GPL-2.0-or-later`

Third-party components:

- `src/shaders/rcas.wgsl` and the EASU part of `src/shaders/upscale.wgsl` are ports of AMD FidelityFX
  Super Resolution 1.0, under the MIT license, © 2021 Advanced Micro Devices, Inc.
- The libraries used (Qt, cxx-qt, wgpu, cpal and others) have their own licenses.

Details are in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). Qt is LGPL-3.0 and cpal is
Apache-2.0, so binaries distributed with these libraries follow the terms of GPL-3.0, which the
"or later" clause allows.

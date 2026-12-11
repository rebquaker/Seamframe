# Third-party notices

## AMD FidelityFX Super Resolution 1.0

`src/shaders/upscale.wgsl` (EASU part) and `src/shaders/rcas.wgsl` are WGSL ports of the
reference FSR 1.0 shaders (`ffx_fsr1.h`) by Advanced Micro Devices, Inc., distributed under
the MIT license:

```
Copyright (c) 2021 Advanced Micro Devices, Inc. All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

## Libraries

Seamframe links against the following libraries, each under its own license:

| Library | License |
|---|---|
| Qt 6 (Qt Core, Gui, Qml, Quick, Quick Controls) | LGPL-3.0 / GPL-3.0 (open-source edition) |
| cxx-qt, cxx-qt-lib | MIT OR Apache-2.0 |
| wgpu, naga | MIT OR Apache-2.0 |
| cpal | Apache-2.0 |
| windows-rs | MIT OR Apache-2.0 |
| serde, serde_json, parking_lot, log, env_logger, bytemuck, pollster, raw-window-handle | MIT OR Apache-2.0 (bytemuck: Zlib OR Apache-2.0 OR MIT) |
| ureq, native-tls, sha2, flate2 (updater) | MIT OR Apache-2.0 |
| zip, schannel (updater) | MIT |
| zlib-rs (updater) | Zlib |
| zopfli (updater) | Apache-2.0 |
| Microsoft Visual C++ runtime (bundled in release zips) | Microsoft Visual C++ Redistributable license |

Because Seamframe is licensed GPL-2.0-**or-later**, binaries that bundle Qt are distributed under
the terms of GPL-3.0, which is compatible with Qt's LGPL-3.0 and with Apache-2.0.

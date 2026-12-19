# WiredDisplay

**Use your Mac as a low-latency, full-screen display for iPhone games over a single USB cable**—with local Metal / Anime4K upscaling, zero third-party dependencies, and an optional companion viewer for Apple's iPhone Mirroring.

[Quick Start](#quick-start) · [Quality Comparison](#quality-comparison) · [Shortcuts](#keyboard-shortcuts) · [Architecture](#architecture--rendering-pipeline) · [Benchmarks](#benchmarks--reproducible-tests) · [Troubleshooting](#troubleshooting) · [中文说明](Docs/README.zh-CN.md) · [Deep-Dive Post](https://phyll1s0.com/posts/wired-display) · [MIT](LICENSE)

---

## Overview

Playing a controller-supported iPhone game at a desk next to a 4K Mac monitor shouldn't require squinting at a phone screen, fiddling with QuickTime previews, or fighting window focus. **WiredDisplay** is a pair of lightweight native macOS apps written in Swift, AppKit, Core Image, and Metal—compiled straight from source with `swiftc`, with no Xcode project overhead, no external packages, and no model downloads at runtime:

| App / Mode | Requirements | iPhone State | What It Does |
| --- | --- | --- | --- |
| **Wired Viewer** (`build/有线投屏.app`) | macOS 14+ | Unlocked, screen awake | Streams iPhone video (NV12) and audio over USB, auto-enters full screen, recovers from lock/black frames, and switches aspect/quality modes without reconnecting. |
| **Local AI Upscaling** (built into Wired Viewer) | Apple GPU family 4+ (Metal nonuniform threadgroups) | Same as above | Runs a single-frame 4-pass Anime4K CNN in `half4` precision directly on the Mac GPU, fused with a halo-clamped local detail pass. All weights are bundled in [`Resources/Upscale.metal`](Resources/Upscale.metal). |
| **Wireless Companion** (`build/镜像放大.app`) | macOS 15.2+ and hardware supporting [Apple's iPhone Mirroring](https://support.apple.com/en-us/120421) | Locked, near Mac | Captures Apple's iPhone Mirroring window via `SCContentSharingPicker` onto any chosen monitor using a non-activating floating panel so keyboard focus stays in Apple's original window. See [`Docs/Mirroring.md`](Docs/Mirroring.md). |

> **UI language note:** The compiled macOS app bundles currently ship with Simplified Chinese app names (`有线投屏.app` and `镜像放大.app`) and Chinese in-app labels/tooltips. All keyboard shortcuts and behavior below apply identically.

## Quick Start

You need a Mac, a data-capable USB cable, and either Xcode or the Xcode Command Line Tools (`xcode-select --install` if you haven't installed them yet). Releases ship as source; `./build.sh` compiles, embeds procedural SF-Symbol icons and `Upscale.metal`, and ad-hoc signs the `.app` bundle for your Mac's architecture.

```sh
git clone https://github.com/Phyll1s0/WiredDisplay.git
cd WiredDisplay
./build.sh wired
open build/有线投屏.app
```

1. **Prepare the connection:** Quit QuickTime's iPhone movie preview and Apple's iPhone Mirroring if either is open. Plug in one iPhone via USB, **unlock it and keep the screen awake**, and tap **Trust** when prompted.
2. **Launch your game:** As soon as the first non-black frame arrives, the viewer automatically enters full screen (when focused). Move the pointer to reveal the bottom HUD—the left readout shows input resolution and active renderer telemetry.
3. **Tune framing and sharpness:** Press **`1`** (`Fit`) to keep all edge HUD buttons visible, press **`E`** (`Strong`) for crisp small text and outlines, or press **`A`** to toggle **AI Upscaling** back and forth against your previous non-AI setting. Your quality preference persists across launches.

You can move `build/有线投屏.app` into `/Applications` (quit any running instance before replacing it). To build both apps (requires a macOS 15.2+ SDK), run `./build.sh`; to build only the wireless companion, run `./build.sh mirror` (produces `build/镜像放大.app`). Set `WIRED_BUILD_DIR` if you want outputs placed somewhere other than `./build`.

## Quality Comparison

When comparing modes in a game menu, inspect tight gaps inside digits and look for dark ringing along curved icons or light text. The four crops below come directly from the actual GPU pipeline on a synthetic `2556 × 1180` video-range NV12 test card rendered to `3840 × 2160` (`Fit` mode), pixel-replicated 3× (nearest neighbor) so individual pixels stay visible. See [Benchmarks & Reproducible Tests](#benchmarks--reproducible-tests) to regenerate them locally.

| Clear (`C`) | Strong (`E`) |
| --- | --- |
| ![Clear mode crop showing Lanczos scaling and light luminance sharpening](Docs/clear.png) | ![Strong mode crop showing stronger luminance sharpening and dark halos around glyphs](Docs/strong.png) |
| Core Image `CILanczosScaleTransform` + light luminance sharpening (`0.36`). | Stronger sharpening (`0.68`); boosts small text contrast, but can introduce dark halos around light strokes. |
| **CNN Only (Benchmark Baseline)** | **AI Upscale (`A`)** |
| ![CNN-only crop without the local detail pass](Docs/cnn.png) | ![Full AI upscale crop with halo-clamped local detail pass](Docs/ai.png) |
| Raw Anime4K CNN x2 S 2×2 residual output with the detail pass disabled (`detail = 0`), kept in benchmarks to isolate the network itself. | Anime4K CNN reconstruction fused with an adaptive, halo-clamped local contrast pass (`detail = 0.50`) that sharpens edges without dark ringing or color fringes. |

### Practical notes

- **Choosing a mode:** Start with **`A`** (AI) or **`E`** (Strong) for dense HUDs and subtitles. If `E` rings too heavily around light text, switch to **`A`** or **`C`**. Press **`O`** at any time to view the untouched `AVSampleBufferDisplayLayer` output.
- **When AI engages:** Look at the left status readout (`AI 运行中` / `AI GPU x.x ms`). AI activates only when **both** output width and height exceed `1.2×` the input size, the input stays within `4096 px` per side, the Mac has an Apple GPU family 4+ Metal device, and you are not in Native (`4`) mode. In smaller windows it falls back seamlessly to **Clear**; if a Metal command buffer ever errors, the app falls back to **Original**.
- **Know the source ceiling:** Press **`4`** (`Native`) to inspect raw 1:1 input pixels, then **`1`** to return. For example, a `2556 × 1180` iPhone 15 Pro landscape feed scales cleanly to `3840 × 1773` on a 4K display with ~194 px letterbox bars top and bottom. Upscaling refines edges and UI legibility, while native game render resolution and USB stream dimensions are controlled by the phone.

## Keyboard Shortcuts

Click the viewer window once so it has focus. Shortcuts are plain single keys (no Command key required; equivalent items are also listed in the Display menu):

| Key | Action |
| --- | --- |
| **`O`** / **`C`** / **`E`** | **Original** (system layer) / **Clear** (`0.36`) / **Strong** (`0.68`) |
| **`A`** | Toggle **AI Upscale** against your last selected non-AI quality for instant A/B comparison |
| **`Q`** | Cycle through all available quality modes |
| **`1`** / **`2`** / **`3`** | **Fit** (full frame, letterboxed) / **Fill** (aspect-preserving crop) / **Stretch** (fill display) |
| **`4`** | **Native** 1:1 pixels (downscales proportionally if the window is smaller; bypasses enhancement—press **`1`** to re-enable) |
| **`F`**, **`Space`**, or double-click | Toggle full screen (**`Esc`** exits full screen) |
| **`M`** / **`R`** | Toggle audio mute / Reconnect USB capture session |

## Controller Setup

Pair your controller directly with the **iPhone** over Bluetooth and enable controller input inside supported games. WiredDisplay's shortcuts only control the Mac viewer window—it never injects keyboard, mouse, or controller events into iOS.

**Tested combination:** iPhone 15 Pro + Flydigi Apex 6 Pro + *Zenless Zone Zero*:
1. Switch the controller to **Switch mode** and pair it as `Pro Controller` in iPhone Bluetooth settings.
2. In-game, open **Settings → Input → UI Layout → Controller**.
3. If on-screen A/B or X/Y prompts don't match the physical face labels, verify by button position first and remap as needed in iOS **Settings → General → Game Controller** (exact menus vary by controller firmware and game version).

## Architecture & Rendering Pipeline

```text
iPhone ── USB ── CoreMediaIO / AVFoundation (NV12 preferred, late frames dropped)
                      ├─ audio ── AVCaptureAudioPreviewOutput
                      └─ video ── CVPixelBuffer
                                     ├─ Original / Native ── AVSampleBufferDisplayLayer
                                     └─ LatestFrame (1-slot) ── PixelView (≤ 2 in-flight GPU jobs)
                                                                   ├─ Clear / Strong ── Core Image (Lanczos + Sharpen)
                                                                   └─ AI Upscale ────── Metal CNN (4 passes) + compositeSR
                                                                                              ↓
                                                                                        CAMetalLayer
```

Key design choices (see [`Docs/Rendering.md`](Docs/Rendering.md) for the Chinese technical walkthrough):

- **Strict device scoping & black-frame recovery (`Sources/Stream.swift`):** Enables `kCMIOHardwarePropertyAllowScreenCaptureDevices` and exclusively accepts connected Apple muxed `iOS Device` sources (never Continuity Camera, webcams, or microphones). Keeps `AVSampleBufferDisplayLayer` alive underneath with `DisplayImmediately` so quality switches never reconnect USB. A lightweight sparse brightness check (23 × 31 grid on the luma plane) detects locked/stalled black feeds and automatically retries with bounded backoff (up to 9 s).
- **Bounded latency without UI stalls (`Sources/LatestFrame.swift`, `Shared/PixelView.swift`):** `LatestFrame` holds at most one pending `CVPixelBuffer` per generation, coalescing bursts so slow redraws never queue stale tasks on the main queue. `PixelView` gates Metal submission with a non-blocking 2-slot `DispatchSemaphore` (`slots.wait(timeout: .now())`), dropping excess frames immediately rather than building a multi-frame backlog.
- **Single-frame Metal CNN + fused compositor (`Sources/NeuralScaler.swift`, `Resources/Upscale.metal`):** Core Image first converts the phone's YUV buffer into an sRGB `.private` texture so color primaries and video-range metadata stay accurate. Four `3 × 3` `half4` convolution kernels (`conv0`–`conv3`, CReLU activation) run entirely at **input resolution**, writing a 2×2 single-channel `r16Float` luma residual via depth-to-space. Finally, `compositeSR` samples the base RGB + 2× residual directly into the physical display drawable (`CAMetalLayer`) in one pass—avoiding a 4K intermediate texture—and applies a 4-tap Laplacian detail boost gated by local contrast (`smoothstep`) and clamped to the neighborhood min/max range plus a tight margin to prevent halos and color fringes.

### Optional Wireless Companion (`MirrorZoom`)

`./build.sh mirror` builds `build/镜像放大.app` (macOS 15.2+). It uses macOS's native single-window `SCContentSharingPicker` restricted strictly to Apple's iPhone Mirroring process (`com.apple.ScreenContinuity`) and displays the scaled output on any selected monitor inside a `.nonactivatingPanel` floating `NSPanel` (`MirrorZoom/TypingPanel.swift`). Because the panel refuses key/main focus and auto-hides whenever you switch away from iPhone Mirroring, keyboard input goes straight to Apple's window without accessibility permissions or event hooks. Known macOS 26/27 landscape window dimensions (`671×348`, `868×440`, `1293×635` at 1×/2×) can have their 8 pt bezel and 30 pt title bar trimmed automatically (`Shared/Placement.swift`). Full usage notes live in [`Docs/Mirroring.md`](Docs/Mirroring.md).

## Benchmarks & Reproducible Tests

All automated tests run locally on synthetic NV12/BGRA inputs—no physical iPhone is required. A Metal GPU is needed (the CNN tests require an Apple GPU family 4+ device). Close heavy GPU apps before benchmarking.

```sh
./test.sh                                  # placement math, 4K render/orientation checks, LatestFrame mailbox, short CNN check
./test.sh --bench                          # 4-path 4K offscreen benchmark (6 warmup + 100 measured frames each, rotated order)
WIRED_SAMPLE_DIR="$PWD/Docs" ./test.sh --bench  # also regenerates the 4 README comparison PNGs in Docs/
./test.sh window                           # interactive 90s AppKit orientation & click-retention check (macOS 15.2+)
```

Representative offscreen 4K measurements from [`Tests/SuperResolution/Bench.swift`](Tests/SuperResolution/Bench.swift) on an **Apple M5** (`2556 × 1180` video-range NV12 → `3840 × 2160` BGRA `Fit` mode, milliseconds):

| Path | GPU Median (ms) | GPU P95 (ms) | Encode-to-Finish Median (ms) |
| --- | ---: | ---: | ---: |
| Clear (Core Image Lanczos + `0.36` sharpen) | 5.94 | 7.28 | 19.83 |
| Strong (Core Image Lanczos + `0.68` sharpen) | 5.52 | 8.57 | 22.66 |
| CNN Only (`detail = 0`) | 3.05 | 5.11 | 5.55 |
| AI Upscale (`detail = 0.50`, halo-clamped) | 3.71 | 5.36 | 6.06 |

*Notes:* GPU time is measured from Metal command buffer `gpuStartTime` to `gpuEndTime`. Encode-to-finish also includes CPU encoding, queueing, and synchronous `waitUntilCompleted()` in the benchmark harness (whereas the live app overlaps up to 2 in-flight command buffers). Numbers vary with GPU load, thermals, macOS version, and frame content, and **do not** include controller input, phone rendering, USB transport, or display scanout—do not extrapolate end-to-end latency from GPU frame time alone.

In live use, hover over the GPU readout in the bottom-left HUD to see rolling 90-frame median and P95 stats (skipping 8 warmup frames after each mode switch).

### Verifying Embedded Model Weights

The Metal CNN uses upstream trained parameters from [bloc97/Anime4K v3.2 Upscale CNN x2 S](https://github.com/bloc97/Anime4K/blob/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl). Normal building and running need neither Python nor internet access. Maintainers can verify byte-for-byte parity (upstream SHA-256, all 63 `4×4` convolution matrices, 4 bias vectors, and original MIT license header) with Python 3—the script parses numeric coefficients only and never executes the GLSL:

```sh
curl -fsSL https://raw.githubusercontent.com/bloc97/Anime4K/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl -o /tmp/WiredDisplay-CNN.glsl
python3 Tools/import_weights.py /tmp/WiredDisplay-CNN.glsl
```

Pass `--output /tmp/Upscale.metal` to regenerate a standalone copy from the repository's Metal template.

## Troubleshooting

| Symptom | What to Try |
| --- | --- |
| Stuck on "Connect iPhone" or frequent disconnects | Connect directly to the Mac with a data-capable USB cable, try another port, and swap cables if drops persist. |
| Black screen or "Waiting for phone display" | Unlock the phone, keep the screen awake, open your game, wait a few seconds, then press **`R`**. Long pure-black cutscenes can also trigger automatic black-frame retry. |
| "Cannot connect exclusively" / busy state | Keep only one iPhone connected over USB, quit QuickTime previews and Apple's iPhone Mirroring, then press **`R`**. |
| Quality buttons disabled | Press **`1`** to leave Native (`4`) mode and confirm the stream is live. Resize the window or enter full screen and check the left HUD readout for the active renderer. |
| Only part of the screen is visible | Press **`1`** (`Fit`). For the wireless companion, verify Apple's original iPhone Mirroring window isn't clipped first—see [`Docs/Mirroring.md`](Docs/Mirroring.md). |
| iPhone status bar frozen at `09:41` | Some iOS/macOS combinations display Apple's canonical `09:41` status bar during USB screen capture. Disconnect to see the real clock on the phone. |

## Privacy & License

- **Strictly local:** Neither app records, screenshots, uploads, or transmits video or audio.
- **No input injection or system modification:** The wired viewer only opens Apple's muxed USB iOS display source; the wireless companion only accepts windows owned by `com.apple.ScreenContinuity` chosen through Apple's system picker. DRM / protected content may remain black.
- **License:** Released under the [MIT License](LICENSE). The Metal upscaling shader ([`Resources/Upscale.metal`](Resources/Upscale.metal)) embeds parameters and preserves the original MIT license from [bloc97/Anime4K](https://github.com/bloc97/Anime4K/blob/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl).

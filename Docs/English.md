# WiredDisplay

[中文首页](../README.md) · [Rendering and benchmarks](Rendering.md) · [License](../LICENSE)

Use your Mac as a full-screen display for an iPhone game. Connect the gamepad to the phone and send video and audio to the Mac over USB. The native Swift app includes a single-frame Anime4K upscaler that runs locally on Metal.

## Build and run

The wired viewer runs on macOS 14 or later. Install Xcode or Command Line Tools with a compatible SDK. The build produces an ad hoc signed app for your Mac’s architecture. The model is included in the repository.

```sh
git clone https://github.com/Phyll1s0/WiredDisplay.git
cd WiredDisplay
./build.sh wired
open build/有线投屏.app
```

1. Close any QuickTime preview of the phone and quit Apple’s iPhone Mirroring. Connect one iPhone with a USB data cable, unlock it and approve the trust prompt.
2. Keep the phone awake and launch your game on it. Enable gamepad input in supported games. The viewer enters full screen on connection if its window has focus.
3. Press **1** to keep every button visible. Press **E** for stronger outlines. Press **A** twice to compare AI upscaling with that setting. Move the pointer to show the toolbar.

## Keys

| Key | Action |
| --- | --- |
| **O**, **C**, **E** | Original system preview, clear, stronger sharpening |
| **A**, **Q** | Toggle AI against the last non-AI setting, cycle all available modes |
| **1**, **2**, **3**, **4** | Fit, crop to fill, stretch, native pixels with downscaling if needed |
| **F**, **Esc** | Toggle full screen, exit full screen |
| **R**, **M** | Reconnect, toggle sound |

Native-pixel mode bypasses enhancement. AI requires a supported Apple GPU and a scale above 1.2× on both axes. If the window is too small, the app falls back to clear scaling. The toolbar reports the active renderer and GPU time. That time excludes the phone, USB transport and display scanout.

If the viewer stays black, wake and unlock the phone, then press **R**. For repeated disconnects, try a direct USB connection and another data cable. Some protected content may remain black.

## Optional wireless viewer

`./build.sh mirror` builds `build/镜像放大.app`. This requires macOS 15.2 or later and a Mac and iPhone that support [Apple’s iPhone Mirroring](https://support.apple.com/en-us/120421). Quit the wired viewer, lock your phone and connect through Apple’s app. Use the system single-window picker to select the iPhone Mirroring window. Type and click in Apple’s original window. The preview hides when you switch to another app.

## Development

Run `./test.sh` for render and placement checks or `./test.sh --bench` for the four-path synthetic 4K benchmark. The tests use generated input and require no phone. See the [sample crops](../README.md#画质对比) and [implementation notes](Rendering.md).

Both apps process frames locally, without recording or uploading them. The wired viewer accepts the iOS USB display source. The wireless viewer checks the selected window’s owner. Neither app injects input into your phone.

Released under [MIT](../LICENSE). The [Metal shader](../Resources/Upscale.metal) includes parameters and the original license from [bloc97/Anime4K](https://github.com/bloc97/Anime4K/blob/28535a4aff3deb55707a36c2f2d05009e0cb7fb3/glsl/Upscale/Anime4K_Upscale_CNN_x2_S.glsl).

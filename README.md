# MKVCast

An iPhone and iPad browser that finds MKV videos on web pages and sends them to your TV with AirPlay.

AirPlay does not accept MKV files. MKVCast repackages the video on the phone while it plays, and the TV fetches it from the phone over Wi-Fi. H.264 and HEVC pictures are passed on untouched. DTS and TrueHD sound is converted, and formats a TV cannot take, such as VP9, are re-encoded.

## Install and update with Feather

1. In Feather, open **Sources**, tap **+** and paste this address:

   ```
   https://raw.githubusercontent.com/Afraaz1/MKVCast/gh-pages/source.json
   ```

2. Open MKVCast in the source, download it, then sign and install it.

The source also lists [MangaOCR](https://github.com/Afraaz1/MangaOCR-iOS), so it can replace that app's own source. A new MKVCast version appears a few minutes after its release, and a new MangaOCR version within about an hour. The IPA is also on the [releases page](https://github.com/Afraaz1/MKVCast/releases/latest). It is unsigned, so sign it with your own certificate. It needs iOS 17.4 or later.

## Use

1. Browse to a page with a video. When MKVCast finds one, a button appears at the bottom. Tapping a direct MKV link opens it straight away.
2. The video opens in the player. Tap the AirPlay icon and choose your TV.
3. Keep the app running while you watch, because the video goes through the phone. The phone and TV must be on the same Wi-Fi network.

The player shows what the original file is, such as "MKV · 4K · HEVC". While casting it also shows whether the picture goes to the TV in its original quality or is re-encoded.

If a TV turns the video down, the app tries again with a simpler stream, without Dolby Vision and without subtitles on the TV. You can also turn that on yourself in the player's menu. **Share log** in the same menu saves what happened between the phone and the TV.

Copy-protected streams such as Netflix do not work.

## Build

Every push to `main` runs `.github/workflows/build.yml` on GitHub's Mac runners. It builds the IPA, publishes a release (`release.yml`), and updates the Feather source on the `gh-pages` branch (`source.yml`). To also play an MKV in the iOS Simulator and take screenshots, start the workflow by hand with **simulator** ticked. No Mac is needed.

To build on a Mac: `brew install xcodegen && xcodegen generate`, then open `MKVCast.xcodeproj` in Xcode 27.

## Credits

Playback is [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.87.0 (LGPL-3.0 with an App Store exception), with [FFmpeg](https://ffmpeg.org) (LGPL-2.1 or later, [build sources](https://github.com/superuser404notfound/FFmpegBuild)) and [libdovi](https://github.com/quietvoid/dovi_tool) (MIT, © quietvoid).

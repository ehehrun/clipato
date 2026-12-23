# Clipato

[Download DMG](https://github.com/ehehrun/clipato/releases) · [User guide](GUIDE.md) · [Changelog](CHANGELOG.md) · [简体中文](README.zh-CN.md)

Clipato is a lightweight menu bar app for **macOS 14 or later**. Annotate screenshots, pin reference images, and record GIFs or MP4s. Your captures stay on your Mac.

![Clipato Console with sample images](assets/clipato-console.webp)

## Quick start

1. Download `arm64` for Apple Silicon or `x86_64` for Intel. If you're unsure, choose `Universal`.
2. Drag `Clipato.app` to any local folder and open it. Grant Screen Recording permission when prompted.
3. Press `F1` and drag to capture an area. To browse screenshots and recordings, open **Console** from the Clipato menu bar icon.

| Capture area | Pin latest image | Record GIF | Repeat area capture | Toggle click-through |
| --- | --- | --- | --- | --- |
| `F1` | `F2` | `F3` | `F4` | `F5` |

If the function keys control brightness or volume, hold `Fn` as you press them.

- [Image processing](GUIDE.md#image-processing) lets you compress and convert images in batches, find duplicates, and filter for images containing QR codes.
- [AI integration](GUIDE.md#ai-collaboration) is off by default. Install the Clipato Skill for Codex or Claude Code, or connect other clients via MCP.

## Build from source

With Xcode, Swift 6 and an Apple Development certificate, run `./scripts/build-app.sh --stage-only` from the project root. The `Staged` line shows the Universal app path. [Local builds](.github/RELEASING.md) reuse the same signing certificate.

[MIT License](LICENSE) © 2026 ehehrun · [libwebp license](Vendor/libwebp/COPYING) · [Patent grant](Vendor/libwebp/PATENTS)

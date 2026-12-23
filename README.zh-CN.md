# Clipato

[下载 DMG](https://github.com/ehehrun/clipato/releases) · [使用指南](GUIDE.zh-CN.md) · [更新记录](CHANGELOG.md) · [English](README.md)

Clipato 是一款适用于 **macOS 14 及以上版本**的轻量菜单栏工具。你可以截图标注、置顶参考图，或直接录制 GIF 和 MP4。素材保存在本机。

![Clipato 控制台与示例图片](assets/clipato-console.webp)

## 快速开始

1. 下载时，Apple Silicon 选 `arm64`，Intel 选 `x86_64`。不确定芯片型号时选 `Universal`。
2. 将 `Clipato.app` 拖到任意本地文件夹并打开。首次截图或录屏时，按提示授予屏幕录制权限。
3. 按 `F1` 拖选截图区域。点击菜单栏里的 Clipato 图标，打开 **控制台** 查看截图和录屏。

| 截图 | 贴出最近图片 | 录制 GIF | 固定区域连续截图 | 切换贴图穿透 |
| --- | --- | --- | --- | --- |
| `F1` | `F2` | `F3` | `F4` | `F5` |

如果功能键控制亮度或音量，请同时按住 `Fn`。

- [图像处理](GUIDE.zh-CN.md#图像处理)支持批量压缩、转换格式、查重，还能筛出带二维码的图片。
- [AI 协作](GUIDE.zh-CN.md#ai-协作)支持为 Codex 或 Claude Code 安装 Clipato Skill，也可通过 MCP 接入其他客户端。外部调用默认关闭。

## 从源码构建

安装带 Swift 6 的 Xcode 并配置 Apple Development 证书后，在项目根目录运行 `./scripts/build-app.sh --stage-only`。终端的 `Staged` 行会显示 Universal 应用路径。[本地构建](.github/RELEASING.md)会沿用同一张签名证书。

[MIT 许可证](LICENSE) © 2026 ehehrun · [libwebp 许可证](Vendor/libwebp/COPYING) · [专利授权](Vendor/libwebp/PATENTS)

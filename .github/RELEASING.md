# 本地打包与 Release

在项目根目录运行：

```bash
./scripts/release-local.py
```

脚本使用 macOS 自带的 `/usr/bin/python3`，无需安装 pip 或 Node 依赖。打包仍使用项目已有的 Swift、Xcode 与 DMG 构建脚本。

方向键移动，空格勾选，`V` 修改版本与构建号，`C` 切换 Stable / Nightly，Enter 继续，Esc 或 `q` 取消。修改版本或渠道后会保留已勾选的选项。可选项如下：

| 选项 | 默认 |
| --- | --- |
| Universal（Apple Silicon 与 Intel 通用） | 勾选 |
| Apple Silicon（arm64，单架构） | 不勾选 |
| Intel（x86_64，单架构） | 不勾选 |
| 运行 Release 测试 | 勾选 |
| 备份已有同名安装包 | 不勾选 |
| 创建 GitHub Release 并公开发布 | 不勾选 |

只查看计划、不执行测试、构建或上传：

```bash
./scripts/release-local.py --dry-run
```

## 发布渠道

仅有 Stable 和 Nightly 两种渠道，默认 Stable。

| 渠道 | Tag 示例 | GitHub 类型 |
| --- | --- | --- |
| Stable | `v0.1.1` | 正式版本 |
| Nightly | `v0.1.1-nightly.4` | Pre-release |

Nightly tag 末尾使用 `CFBundleVersion` 构建号，每次发布同一版本的 Nightly 需增加构建号。Stable 与 Nightly 的 tag 独立，不会互相覆盖。

可以在勾选界面按 `C` 切换，也可直接指定：

```bash
./scripts/release-local.py --release-channel nightly
```

两种渠道都直接公开发布 Release。GitHub 工作流在版本 tag 构建成功后发布；本地脚本在展示产物并收到完整确认文字后发布。

## 版本与产物

可直接通过命令行修改版本号和构建号：

```bash
./scripts/release-local.py --set-version 0.1.1 --set-build 4
```

也可以只修改其中一项，另一项保持原值：

```bash
./scripts/release-local.py --set-build 5
```

想按提示输入并确认保存，运行：

```bash
./scripts/release-local.py --edit-version
```

以上命令只修改 `Sources/Clipato/Resources/Version.plist`，完成后退出；不会构建或操作 Git、GitHub。添加 `--dry-run` 可预览改动而不保存。版本号须为 `major.minor.patch`，构建号须为正整数；未填写的交互项保留原值。

原字段仍为 `CFBundleShortVersionString` 和 `CFBundleVersion`。后续打包、文件名和 tag 均使用这份配置。上传前需提交全部改动，工作区必须干净。更改构建号不会改变 Stable 的 `v<版本号>` tag；新建 Stable Release 需使用尚未发布的版本号。

### 签名

仅本地构建时，脚本使用 `development`，DMG 内的应用沿用同一张 Apple Development 证书。项目根目录下的 `.framevault-signing-identity` 只保存证书指纹，Git 会忽略该文件。首次构建如有多个可用的开发证书，请将 `FRAMEVAULT_SIGNING_IDENTITY` 设为选中证书的 40 位 SHA-1 指纹。成功后本地构建会记住它。已有证书失效时构建会停止，需显式指定新证书。切换签名后可能需要重新授权屏幕录制。

勾选“创建 GitHub Release 并公开发布”时，脚本重新打包并使用 `adhoc`，与 GitHub 工作流一致。Stable 和 Nightly 均不上传本地开发签名的应用。这些发布包尚未经过 Developer ID 签名和 Apple 公证。

### 安装包

默认生成一个同时包含 `arm64` 与 `x86_64` 的 Universal App 和 DMG，Apple Silicon 与 Intel Mac 使用同一份安装包。也可选择单架构产物。每种已选架构在 `dist/` 下生成一个 `.dmg` 和对应的 `.dmg.sha256` 文件。

```text
Clipato-0.1.0-3-universal.dmg
Clipato-0.1.0-3-universal.dmg.sha256
```

已有同名文件不会静默覆盖。勾选备份后，旧文件移入 `dist/archive/`；否则需先修改构建号或自行处理旧文件。

`./scripts/build-app.sh --stage-only` 与 `./scripts/build-dmg.sh` 也默认构建 Universal。开发时可用 `--arch arm64` 或 `--arch x86_64` 只构建指定架构。打包逐一校验两份可执行切片、dSYM UUID、导出符号、剥离状态与代码签名；不会在某个架构失败后退回单架构安装包。

最低系统版本为 **macOS 14**。截图直接使用 macOS 14 的 `SCScreenshotManager`，界面和状态依赖 Observation、`ContentUnavailableView` 及对应 SwiftUI API；仅修改最低版本声明无法使它们在更早系统运行。系统声音录制仍按功能要求限制为 macOS 27 及以上。

## 版本功能记录

每次更新版本，同时在根目录的 `CHANGELOG.md` 顶部增加对应章节，例如：

```markdown
## 0.1.7

### 新增

- 录制工具栏支持悬停功能提示。
```

章节名必须与 `Version.plist` 的版本号一致，每个版本只保留一个章节，并至少填写一条功能变化。将版本配置与更新记录一起提交，再创建 tag。Stable 和 Nightly 均读取该版本的记录。

GitHub 工作流从 tag 对应的提交读取记录，在 Release 正文顶部生成“本次更新”；本地交互发布使用同一格式，`--dry-run` 选择发布后也会展示说明。缺少、重复或空的版本记录会在打包前报错。仅构建本地文件或 Artifacts 时无需填写发布记录。

本地发布可额外指定 Markdown 文件，作为“补充说明”附在正文中；当前版本的功能记录始终保留。

## 上传到 GitHub

只有需要上传时才要求安装并登录 GitHub CLI，请自行执行：

```bash
brew install gh
gh auth login
```

勾选“创建 GitHub Release 并公开发布”后，脚本根据所选渠道生成 tag；本地或远程已有同名 tag 时会停止。Stable 需使用新版本号，Nightly 需使用新的版本 / 构建号组合。

测试、构建成功后，脚本展示实际安装包与发布说明。只有输入与渠道和版本匹配的完整确认文字，例如 `publish v0.1.0` 或 `publish v0.1.0-nightly.3`，才会创建并推送带注释的 tag、上传选中架构的安装包及校验文件，并公开发布 Release。脚本不会推送分支。

tag 注释含有 `Clipato-Local-Build: <commit SHA>`，标明此次本地构建对应的提交。云端工作流识别该标记后会跳过 macOS 打包，只运行轻量的 Ubuntu 检查，避免重复构建。

标题明确显示 Stable 或 Nightly；只有 Nightly 标记为 Pre-release。

## 云端打包

日常推送和 PR 暂不触发工作流，也没有定时构建。推送 `v<版本号>` 或 `v<版本号>-nightly.<构建号>` tag 会分别打包 `arm64`、`x86_64` 和 `universal` 三种 DMG，并自动识别渠道。

三个打包任务并行运行：`arm64` 使用 Apple Silicon runner，`x86_64` 使用 Intel runner，两者分别运行原生测试；`universal` 使用 Apple Silicon runner 编译并合并两个切片，不重复运行 ARM 测试。构建成功后，Release 一并附上三份 DMG 和各自的 SHA-256 校验文件。任一任务失败都不会创建 Release；发行前仍需目标 macOS 版本的实际验证。

也可在 Actions 中手动运行，选择 `channel` 为 `stable` 或 `nightly`。不填写 tag 时仅保存 Artifacts；填写现有 tag 时，所选渠道必须与 tag 一致，验证版本号 / 构建号并构建成功后直接公开发布。

云端与本地使用相同标题：`Clipato <版本号> (build <构建号>) · Stable` 或 `· Nightly`。签名与公证情况写在安装说明中。

Actions 的 Artifacts 是构建附件；只有发布 Release 的条件满足且相关任务成功时，才会公开出现 Stable 或 Nightly Release。

手动运行时，先在运行来源选择已包含最新工作流的分支，再在 `tag` 输入要打包的版本 tag；这样使用最新发布流程，源码仍严格取自所填 tag。选择旧 tag 作为运行来源会继续使用该 tag 中保存的旧工作流。已经启动的运行不受后续文件修改影响。

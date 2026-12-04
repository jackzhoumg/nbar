<p align="center">
  <img src="docs/banner.png" alt="NBar：把菜单栏竖起来" width="100%">
</p>

<p align="center">
  <a href="https://github.com/jackzhoumg/nbar/releases/latest"><img src="https://img.shields.io/github/v/release/jackzhoumg/nbar?label=下载&color=6f5cff" alt="最新版本"></a>
  <a href="https://github.com/jackzhoumg/nbar/actions/workflows/ci.yml"><img src="https://github.com/jackzhoumg/nbar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT 许可证"></a>
</p>

<p align="center"><a href="README.md">English</a> · <b>简体中文</b></p>

---

**NBar（牛吧）把你的菜单栏竖起来。**

带刘海的 MacBook 都有同一个老毛病：应用一多，菜单栏图标就被刘海吞掉，想点都点不到。Hidden Bar 这类工具能把图标藏起来，但一展开还是横着排，照样撞上刘海。

NBar 换了个方向。所有第三方图标收进一个竖向列表，从菜单栏下拉出来，可以搜索、可以滚动。点哪个，就在原地弹出它自己的菜单；用完关掉，它又乖乖回到 NBar 里。不排成一行，不怕刘海，图标再多也装得下。

<p align="center">
  <img src="docs/panel-light.png" alt="NBar 面板" width="340">
  &nbsp;&nbsp;
  <img src="docs/panel-dark.png" alt="NBar 面板（深色模式）" width="340">
</p>

## 亮点

- **竖着放，不横着挤。** 十个图标还是五十个，列表照样滚得动，屏幕宽度和刘海都不再是问题。
- **原汁原味的菜单。** NBar 直接“按下”原来的图标，弹出的是应用自己的菜单，不是简单的启动器。右键一行，打开它的右键菜单。
- **两个分组，拖一下就换。** 上面是“收在 NBar 里”，下面是“菜单栏上”。把一行拖到另一组，NBar 就替你把真实的图标挪过去。
- **接管 «。** 在 macOS 27 上，NBar 把原图标收进系统溢出区，并把自己的标志盖在 « 上。点它打开的是 NBar 列表，不会把收起的图标全部摊开。
- **自己装好自己。** 首次启动有简短引导：授权之后，NBar 会把自己的图标挪到合适的位置，不用你按住 ⌘ 手动拖。
- **系统图标不碰。** 电池、Wi‑Fi、时钟、控制中心、输入法、Siri、聚焦搜索原样保留。
- **多屏友好。** 默认只在带刘海的屏幕上收起，其他屏幕上显示 NBar 标志；也可以改成跟随鼠标。
- **键盘优先。** 点开直接打字搜索，↑↓ 选择，↩ 打开，Esc 关闭。
- **原生质感。** macOS 26 及以上使用 Liquid Glass，原生菜单，跟随系统强调色和深浅色模式，支持旁白操作。
- **小巧、私密。** Swift 与 AppKit 原生开发，通用二进制，零依赖，不联网，不收集任何数据。

## 安装

### Homebrew

```bash
brew tap jackzhoumg/nbar https://github.com/jackzhoumg/nbar
brew trust jackzhoumg/nbar
brew install --cask nbar
```

### 直接下载

在 [最新版本](https://github.com/jackzhoumg/nbar/releases/latest) 下载 `NBar-<版本>.dmg`，把 NBar 拖进“应用程序”。`main` 分支的每次提交都会自动更新 [每日构建](https://github.com/jackzhoumg/nbar/releases/tag/nightly)。

> [!NOTE]
> NBar 用项目自己的证书签名，没有使用苹果的 Developer ID，所以第一次打开需要确认一次：打开“系统设置 → 隐私与安全性”，点“仍要打开”。证书始终不变，升级后系统会保留 NBar 的权限。

### 从源码构建

需要 Xcode Command Line Tools。

```bash
git clone https://github.com/jackzhoumg/nbar.git
cd nbar
scripts/setup-signing.sh   # 只需一次：生成固定的本地签名证书
make install
```

## 开始使用

首次启动时 NBar 会打开引导窗口：

1. **授权**：点“打开辅助功能设置”，打开 NBar 的开关，NBar 会自动继续。
2. **放置**：点“帮我放好”，NBar 会把自己的图标挪到输入法左边。如果它一开始就在 « 里，点一下 «，剩下的交给 NBar。
3. **完成**：点菜单栏上原来 « 位置的 NBar 标志，打开图标列表。

<p align="center">
  <img src="docs/onboarding.png" alt="首次使用引导" width="520">
</p>

## 怎么用

| 想要 | 操作 |
| --- | --- |
| 打开列表 | 点菜单栏上的 NBar 标志 |
| 打开应用的菜单 | 点它那一行，或选中后按 ↩ |
| 打开应用的右键菜单 | 右键它那一行 |
| 让图标一直显示在菜单栏上 | 把它拖到“菜单栏上”，或在行末的 ⋯ 菜单里选择 |
| 收回 NBar | 把它拖回“收在 NBar 里” |
| 在列表里置顶 | ⋯ → 在 NBar 中置顶 |
| 修改设置 | 面板右上角的齿轮，或右键 NBar 标志 |

## 工作原理

NBar 只使用公开的 macOS API。

| 步骤 | 做法 |
| --- | --- |
| 发现 | 通过辅助功能属性 `AXExtrasMenuBar` 读取每个应用的状态栏项目。 |
| 打开 | 对选中的项目执行 `AXPress` 或 `AXShowMenu`，图标收起时也能打开它的菜单。 |
| 收起 | 把 NBar 自己的状态栏项目加宽，填满刘海到 NBar 之间的空间。macOS 27 会把放不下的图标移进溢出区。NBar 每次都等菜单栏重新排好再调整，宽度也不会超过刘海右侧的空间。 |
| 接管 « | 在溢出按钮上画出 NBar 标志，并用事件监听拦截对它的点击。 |
| 调整顺序 | macOS 没有提供调整菜单栏图标顺序的接口，NBar 模拟一次人手的 ⌘ 拖动，然后检查结果。 |

NBar 需要操作其他应用的界面元素，因此无法运行在 App Sandbox 中，也不能上架 Mac App Store。Ice、Bartender 等菜单栏工具同样在 App Store 之外分发。

## 兼容性

| | macOS 14–26 | macOS 27 |
| --- | :---: | :---: |
| 竖向列表、搜索、置顶 | ✓ | ✓ |
| 打开图标的菜单和右键菜单，包括被刘海挡住的 | ✓ | ✓ |
| 收起原图标、接管 « | | ✓ |
| 常驻菜单栏、自动放置 NBar | | ✓ |

已在 14 英寸 MacBook Pro、macOS 27、外接显示器上测试。

## 隐私

NBar 读取菜单栏项目的标题和位置，用来列出、打开和排列它们。所有数据都留在你的 Mac 上。NBar 不发起任何网络请求，只保存你的偏好设置：置顶项目、是否收起、多屏模式、是否开机启动。

## 已知限制

- 列表显示的是应用图标，不是菜单栏里的实时图标，比如网速或 CPU 数值。
- 图标只有在系统画出来时才能移动。内置屏图标太多时，有些图标始终放不下；接上外接屏或退出几个菜单栏应用后就能移动。
- 接多块屏幕时，少数应用会把菜单弹在它上次显示图标的那块屏幕上。
- 刘海右侧空间不大。常驻图标放不下时 NBar 会直接提示，避免把 NBar 自己挤进 «。
- 收起功能依赖 macOS 27 的菜单栏布局方式，未来版本可能需要调整。

## 开发

```bash
make check    # 逻辑检查
make app      # 为本机构建 build/NBar.app
make install  # 构建、安装到 ~/Applications 并启动
make e2e      # 对已安装的 NBar 操作真实菜单栏做端到端测试，运行时不要动鼠标
make e2e ARGS="soak 30"  # 连续观察菜单栏 30 分钟
make dmg      # 通用构建，打包为 build/NBar-<版本>.dmg 和 .zip
```

macOS 把辅助功能权限绑定到应用的代码签名。`scripts/setup-signing.sh` 会在一个单独的钥匙串文件里生成固定的自签证书，构建脚本会自动使用它，重新构建后不用重新授权。

### 发布

推送一个标签，剩下的交给 [发布工作流](.github/workflows/release.yml)：构建通用版本、签名、发布到 GitHub Releases，并更新 Homebrew cask。

```bash
git tag v1.1.0 && git push origin v1.1.0
```

签名用的 Secrets（按优先级）：

| Secret | 内容 |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64`、`DEVELOPER_ID_P12_PASSWORD`、`APPLE_ID`、`APPLE_TEAM_ID`、`APPLE_APP_PASSWORD` | Developer ID 证书和公证账号。用户打开时没有任何警告。 |
| `NBAR_SIGNING_P12_BASE64`、`NBAR_SIGNING_P12_PASSWORD` | `scripts/setup-signing.sh --export` 导出的证书。升级后保留权限，首次打开需要点“仍要打开”。 |

两者都没有时，使用临时签名。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交改动前请运行 `make check`，涉及菜单栏的改动请再跑一遍 `make e2e`。反馈问题时附上“设置 → 关于 → 复制诊断信息”的内容，能帮我们更快定位。

## 许可证

[MIT](LICENSE)

<p align="center"><sub>NBar，牛吧。献给菜单栏图标太多的你。</sub></p>

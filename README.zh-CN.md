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

## 亮点

- **竖着放，不横着挤。** 十个图标还是五十个，列表照样滚得动，屏幕宽度和刘海都不再是问题。
- **原汁原味的菜单。** NBar 通过 macOS 辅助功能直接“按下”原来的图标，弹出的是应用自己的菜单，不是简单的启动器。
- **看完就收回去。** 打开、使用、关闭，全程不会把其他图标铺开。
- **接管 «。** 在 macOS 27 上，NBar 把原图标收进系统溢出区，并把自己的标志盖在 « 按钮上。点它打开的是 NBar 列表，不会把收起的图标全部摊开。
- **系统图标不碰。** 电池、Wi‑Fi、时钟、控制中心、输入法、Siri、聚焦搜索原样保留。
- **键盘优先。** 点开直接打字搜索，↑↓ 选择，↩ 打开，Esc 关闭。
- **置顶常用。** 最常用的几个放在最上面。
- **原生质感。** macOS 26 及以上使用 Liquid Glass 材质，跟随系统强调色和深浅色模式，支持旁白。
- **小巧、私密。** Swift 与 AppKit 原生开发，通用二进制，零依赖，不联网，不收集任何数据。

## 安装

### Homebrew

```bash
brew tap jackzhoumg/nbar https://github.com/jackzhoumg/nbar
brew install --cask nbar
```

### 直接下载

在 [最新版本](https://github.com/jackzhoumg/nbar/releases/latest) 下载 `NBar-<版本>.dmg`，把 NBar 拖进“应用程序”。`main` 分支的每次提交都会自动更新 [每日构建](https://github.com/jackzhoumg/nbar/releases/tag/nightly)。

> [!NOTE]
> 配置好 Developer ID 证书后，发布包会经过苹果公证。在此之前，首次打开时 macOS 会要求确认：打开“系统设置 → 隐私与安全性”，点击“仍要打开”。

### 从源码构建

需要 Xcode Command Line Tools。

```bash
git clone https://github.com/jackzhoumg/nbar.git
cd nbar
make install
```

## 开始使用

1. 打开 NBar，它会弹出简短的引导。
2. 点击“打开辅助功能设置”，打开 NBar 的开关。NBar 会自动继续。
3. 按住 ⌘ 把菜单栏里的 NBar 图标拖到你喜欢的位置，比如输入法左边。它左边的图标会自动收进 NBar。

之后点击原来 « 位置上的 NBar 标志打开列表，右键打开设置。

## 工作原理

NBar 只使用公开的 macOS API。

| 步骤 | 做法 |
| --- | --- |
| 发现 | 通过辅助功能属性 `AXExtrasMenuBar` 读取每个应用的状态栏项目。 |
| 打开 | 对选中的项目执行 `AXPress`，菜单在原位置弹出，图标收起时也一样。 |
| 收起 | 把 NBar 自己的状态栏项目加宽，填满刘海到 NBar 之间的空间。macOS 27 会把放不下的图标移进溢出区；如果宽度超了，NBar 会逐步缩小。 |
| 接管 « | 在溢出按钮上画出 NBar 标志，并用事件监听拦截对它的点击，点它就打开 NBar。 |

NBar 需要操作其他应用的界面元素，因此无法运行在 App Sandbox 中，也不能上架 Mac App Store。Ice、Bartender 等菜单栏工具同样在 App Store 之外分发。

## 兼容性

| | macOS 14–26 | macOS 27 |
| --- | :---: | :---: |
| 竖向列表、搜索、置顶 | ✓ | ✓ |
| 打开图标的菜单，包括被刘海挡住的 | ✓ | ✓ |
| 收起原图标 | | ✓ |
| 接管 « 按钮 | | ✓ |

已在 14 英寸 MacBook Pro、macOS 27 上测试。

## 隐私

NBar 读取菜单栏项目的标题和位置，用来列出和打开它们。所有数据都留在你的 Mac 上。NBar 不发起任何网络请求，只保存你的偏好设置：置顶项目、是否收起原图标、是否开机启动。

## 开发

```bash
make check    # 逻辑检查
make app      # 为本机构建 build/NBar.app
make install  # 构建、安装到 ~/Applications 并启动
make dmg      # 通用构建，打包为 build/NBar-<版本>.dmg 和 .zip
```

macOS 把辅助功能权限绑定到应用的代码签名。本地构建默认使用临时签名，每次重新构建都需要重新打开一次权限。想让权限在重新构建后保留，可以使用固定证书签名。在 Xcode 中登录免费 Apple ID 即可获得：

```bash
SIGN_IDENTITY="Apple Development: 你的名字 (TEAMID)" make install
```

### 发布

推送一个标签，剩下的交给 [发布工作流](.github/workflows/release.yml)：构建通用版本，配置了下列密钥时自动签名和公证，发布到 GitHub Releases，并更新 Homebrew cask。

```bash
git tag v1.0.0 && git push origin v1.0.0
```

| 密钥 | 内容 |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | 导出为 `.p12` 的 Developer ID Application 证书，base64 编码 |
| `DEVELOPER_ID_P12_PASSWORD` | `.p12` 的密码 |
| `APPLE_ID` | 用于公证的 Apple ID |
| `APPLE_TEAM_ID` | 团队 ID |
| `APPLE_APP_PASSWORD` | 该 Apple ID 的 App 专用密码 |

## 已知限制

- 列表显示的是应用图标，不是菜单栏里的实时图标，比如网速或 CPU 数值。
- 部分应用的状态栏项目没有可读标题，列表会显示应用名称。
- 少数应用不响应辅助功能点击，NBar 会改为打开该应用。
- 收起功能依赖 macOS 27 的菜单栏布局方式，未来版本可能需要调整。

## 参与贡献

欢迎提交 Issue 和 Pull Request。提交改动前请运行 `make check`；反馈菜单栏布局问题时，请附上 macOS 版本和 Mac 型号。

## 许可证

[MIT](LICENSE)

<p align="center"><sub>NBar，牛吧。献给菜单栏图标太多的你。</sub></p>

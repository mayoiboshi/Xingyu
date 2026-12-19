<p align="center"><img src="Star.png" width="112" alt="星屿图标"></p>

# 星屿 · Xingyu

用 SwiftUI 编写的 macOS 本地游戏库。把分散在不同文件夹的游戏放进同一个书架，按引擎或自定义分类浏览，管理封面、收藏和最近启动记录。

> **仅供非商业学习交流，禁止商用。** 本项目不提供游戏本体、游戏资源、下载链接、存档或汉化包。请自行购买并准备合法取得的正版游戏。请勿在 Issue、PR 或附件中上传游戏文件、剧本、图片、音频或密钥。

This macOS game library is source-available for non-commercial study only.
**No games, game assets or download links are provided.** Please supply your own legally acquired, licensed games. See [LICENSE](LICENSE).

## 使用

打开星屿，选择「导入」，选中游戏根目录或 macOS 应用。Windows 版游戏请选择目录，不要选 EXE。只启动来源可信的游戏。导入前建议备份存档。

| 类型 | 当前能力 |
| --- | --- |
| macOS 应用、Electron | 启动本机应用，或由 Electron 加载应用入口 |
| TyranoScript | 兼容运行部分作品，可按游戏加载用户自备的[本地语言包](汉化说明.md) |
| RPG Maker MV / MZ | 尝试加载网页入口，部分依赖 NW.js 的插件可能不可用 |
| Unity IL2CPP、Ren’Py、KiriKiri、万华镜系列 | 识别与收录。特定 Wine 配置的启动接口不含运行环境或配置文件 |

识别引擎不代表整作兼容。游戏逻辑、插件、影音、存档格式和系统环境都可能影响运行。星屿不会自动下载游戏。

## 在 macOS 构建

准备 Xcode 命令行工具及与 Mac 架构匹配的 [Electron 官方发行包](https://github.com/electron/electron/releases)。本地验证用的是 Apple Silicon 和 Electron 38.8.6。建议选用仍受维护的版本并复测。

1. 解压 macOS 版 Electron，将包含 `Electron.app`、`LICENSE`、`LICENSES.chromium.html` 的目录放到仓库下的 `vendor/electron/`。
2. 在仓库根目录运行以下命令。

```bash
bash build.sh
open "星屿游戏库.app"
```

也可以用 `bash build.sh "/path/to/electron-directory"` 指定解压目录。已有构建会复用应用内的 Electron。更换版本时请先将旧应用移出项目目录。脚本只做本机临时签名。

## 本地测试

引擎识别测试使用临时目录，语言包测试需要 Node.js。两项测试都不需要商业游戏。

```bash
mkdir -p .build
swiftc Tests/main.swift Engines.swift Native/WineProfile.swift -o .build/library-tests
.build/library-tests
node --test Tests/localization.cjs
```

## 许可

源码公开，采用[星屿游戏库学习用途许可协议](LICENSE)，禁止商业使用。第三方组件遵循各自许可。仓库不包含 Electron 二进制、私人研究资料或任何玩家数据。

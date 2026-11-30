# LyricsX Glass

LyricsX Glass 是为 Apple Silicon Mac 制作的桌面悬浮歌词应用。播放时，玻璃字幕同时显示当前句和下一句；下一句以 55% 不透明度显示，唱到时提亮。

本项目由 duanbofeng 在 Xander Deng（ddddxxx）的 LyricsX 基础上修改，沿用原项目的播放器接入、歌词搜索和同步显示，并采用 WuBarlynn 在 LyricsX 2.0 中的 Apple Silicon 构建配置、Swift Package Manager 迁移及长句裁切修复。[LyricsX 原项目](https://github.com/ddddxxx/LyricsX) · [LyricsX 2.0](https://github.com/WuBarlynn/LyricsX_2.0)

## 下载与安装

**[下载 LyricsX Glass · Apple Silicon](https://github.com/duanbofeng/LyricsX-Glass/releases/latest/download/LyricsX-Glass-arm64.zip)**

退出已运行的 LyricsX，解压 ZIP，将 `LyricsX.app` 拖入「应用程序」后打开。从菜单栏的「歌词外观」选择「顶部玻璃岛」「悬浮玻璃字幕」或「经典」。

当前发行包采用本地临时签名，未经 Apple 公证。后续版本请从本仓库的 [Releases](https://github.com/duanbofeng/LyricsX-Glass/releases) 获取。当前版本的应用内更新器仍连接上游，看到提示时请选择「取消更新」。

## 本分支的修改

- **玻璃外观。** macOS 15 使用自定义透明材质，将模糊集中在弧形边缘；macOS 26 及以上使用系统 Clear Liquid Glass。
- **桌面显示。** 顶部玻璃岛固定在屏幕安全区域下方，悬浮字幕可开启拖动调整位置。默认暂停或鼠标经过时隐藏；需要截取干净的画面时，可用菜单里的「无歌词截图」。
- **歌词加载恢复。** 曲目信息延迟到达时会重新匹配。搜索超时或无可显示的结果时，应用最多自动重试三次。也可从菜单选择「重新加载当前歌曲歌词」；快速切歌后会丢弃上一首迟到的结果。

## 源码与许可

构建使用 Xcode 和 Swift Package Manager。依赖兼容补丁、构建参数和打包步骤见 [macOS 构建工作流](.github/workflows/glass-build.yml)。

源码沿用 [Mozilla Public License 2.0](LICENSE)，保留上游版权声明。歌词处理使用 [LyricsKit](https://github.com/ddddxxx/LyricsKit)，播放器接入使用 [MusicPlayer](https://github.com/ddddxxx/MusicPlayer)。歌词版权归各自权利人所有。

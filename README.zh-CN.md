<p align="center">
  <img src="docs/images/icon.png" width="112" alt="Snipr 应用图标">
</p>

<h1 align="center">Snipr</h1>

<p align="center">
  一款轻巧的 macOS 截图与标注工具。
</p>

<p align="center">
  <a href="https://github.com/xiaojundebug/Snipr/releases/download/v0.1.0/Snipr-0.1.0.zip"><strong>下载 Snipr</strong></a> · macOS 26+ · <a href="README.md">English</a> / 简体中文
</p>

<p align="center">
  <a href="https://github.com/xiaojundebug/Snipr/releases/latest"><img src="https://img.shields.io/github/v/release/xiaojundebug/Snipr" alt="GitHub Release"></a>
  <a href="https://github.com/xiaojundebug/Snipr/releases"><img src="https://img.shields.io/github/downloads/xiaojundebug/Snipr/total" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

<p align="center">
  <a href="docs/images/capture.png"><img src="docs/images/capture.png" width="49%" alt="浅色模式下用 Snipr 标注示例图表"></a>
  <a href="docs/images/capture-dark.png"><img src="docs/images/capture-dark.png" width="49%" alt="深色模式下用 Snipr 标注同一张图表"></a>
</p>

<p align="center">
  <a href="#功能">功能</a> ·
  <a href="#开始使用">开始使用</a> ·
  <a href="#隐私">隐私</a> ·
  <a href="#参与开发">参与开发</a>
</p>

## 功能

- **截图** · 框选区域或截取整个窗口。需要先展开菜单时，可以设置倒计时。
- **滚动截图** · 将长网页或文档拼成一张图，滚动时实时预览拼接效果。
- **标注** · 用箭头和聚光灯突出细节，用文字和编号说明步骤，也可以画图形或自由涂写。
- **马赛克** · 框选或涂抹需要遮挡的部分，选择像素化或模糊效果。
- **提取文字与取色** · 从屏幕上提取文字，或复制颜色的 HEX 或 RGB 值。
- **贴图与导出** · 将截图置顶，方便对照原图操作。也可以复制到剪贴板或保存为 PNG。
- **历史记录** · 重新打开之前的截图，移动箭头、修改文字或补充标注，无需重新截图。

## 开始使用

Snipr 仅支持搭载 Apple 芯片且运行 macOS 26 或更高版本的 Mac。

[下载 Snipr 0.1.0（ZIP）](https://github.com/xiaojundebug/Snipr/releases/download/v0.1.0/Snipr-0.1.0.zip) · [查看所有版本](https://github.com/xiaojundebug/Snipr/releases)

1. 解压 `Snipr-0.1.0.zip`，将 `Snipr.app` 拖入「应用程序」。
2. 打开 Snipr。当前版本使用自签名证书，未经 Apple 公证。如果 macOS 提示无法验证开发者，请先确认安装包来源可信，再前往「系统设置 → 隐私与安全性」选择「仍要打开」。
3. 按提示授予 Snipr 屏幕录制权限，重新启动 Snipr。

选择「区域截图」，拖动框选要截取的内容。你也可以在设置中为区域截图、滚动截图和提取文字自定义全局快捷键。

## 隐私

文字识别在你的 Mac 上完成。截图历史保存在本地，保留数量可在设置中调整。

> [!IMPORTANT]
> 即使截图上打了马赛克或做了模糊处理，历史记录中仍会保留未遮挡的原图。
> 如需清空并停用历史记录，请在「设置 → 截图」中将「历史记录最多保留（张）」设为 **0**。

## 参与开发

[开发指南](docs/development.md)介绍了如何从源码构建、测试和打包 Snipr。项目结构和截图流程见[架构说明](docs/architecture.md)。

## 许可证

[MIT](LICENSE) © 2026 xiaojundebug

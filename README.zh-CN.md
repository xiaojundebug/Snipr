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
  <a href="#功能演示">功能演示</a> ·
  <a href="#开始使用">开始使用</a> ·
  <a href="#隐私">隐私</a> ·
  <a href="#参与开发">参与开发</a>
</p>

## 功能

- **截图** · 框选区域、截取窗口或滚动截取长页面，也可以设置倒计时。
- **标注** · 用矩形或椭圆圈出细节，用直线和箭头指明位置。添加文字，或为每个步骤编号并附上说明。
- **画笔与高亮** · 用画笔自由勾画，用荧光笔划出关键语句，或用聚光灯突出局部。
- **马赛克** · 框选或涂抹需要遮挡的区域，选择像素化或模糊效果。
- **贴图与导出** · 将截图置顶、复制到剪贴板或保存为 PNG。
- **提取文字与取色** · 在本机识别文字，或复制屏幕上任意一点的 HEX 或 RGB 色值。
- **历史记录** · 重新打开截图，继续修改已有标注。

## 功能演示

<p align="center">
  <img src="docs/images/capture-annotate.zh-CN.svg" width="100%" alt="截图 &amp; 标注 — 用箭头和编号说明步骤，用马赛克遮挡敏感信息，或用聚光灯突出局部。"><br>
  <a href="docs/images/annotations.svg"><img src="docs/images/annotations.svg" width="100%" alt="左图用矩形、箭头和编号附注标出重点，右图用马赛克遮住下载量并用聚光灯突出峰值"></a>
</p>

<p align="center">
  <img src="docs/images/scroll-pin.zh-CN.svg" width="100%" alt="滚动截图：滚动截取长页面，实时预览拼接效果。 贴图：将截图置顶，切换窗口时也能对照查看。"><br>
  <a href="docs/images/scroll.png"><img src="docs/images/scroll.png" width="50%" alt="滚动截图与侧边拼接预览"></a><a href="docs/images/pin.png"><img src="docs/images/pin.png" width="50%" alt="带有标注的截图悬浮在文档上方"></a>
</p>

<p align="center">
  <img src="docs/images/color-ocr.zh-CN.svg" width="100%" alt="取色器：放大定位像素，复制 HEX 或 RGB 色值。 文字识别：在本机识别图片中的文字，校对后复制。"><br>
  <a href="docs/images/color.png"><img src="docs/images/color.png" width="50%" alt="取色放大镜中的像素网格和色值"></a><a href="docs/images/ocr.png"><img src="docs/images/ocr.png" width="50%" alt="原图与可编辑的识别结果并排显示"></a>
</p>

## 交互细节

<details>
<summary><strong>智能图形识别</strong></summary>

画完直接松手，保留手绘笔迹。收笔前停顿约半秒，Snipr 会尝试将笔迹识别为直线、矩形或椭圆。

![同样的笔迹，左侧为手绘线条，右侧为停顿后识别出的矩形和椭圆](docs/images/pen.svg)

</details>

<details>
<summary><strong>标注后调整选区</strong></summary>

移动或缩放选区时，标注留在原位。越界的线条会半透明显示，拉回边界就能重新看到完整标注。

![收窄选区时红框左侧变淡，扩大选区后红框恢复完整，箭头始终指向原处](docs/images/selection.svg)

</details>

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
> 历史记录和贴图都会保留原图，包括马赛克或模糊效果下方的内容。清空历史记录后，已打开的贴图仍可编辑。
> 如需清空并停用历史记录，请在「设置 → 截图」中将「历史记录最多保留（张）」设为 **0**。

## 参与开发

[开发指南](docs/development.md)介绍了如何从源码构建、测试和打包 Snipr。项目结构和截图流程见[架构说明](docs/architecture.md)。

## 许可证

[MIT](LICENSE) © 2026 xiaojundebug

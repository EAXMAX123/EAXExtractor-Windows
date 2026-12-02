# EAX提取器 Windows 版

EAX提取器可以在电脑上预览链接、识别网页媒体并管理下载。当前提供 Windows x64 公开预览版。

[下载安装包、便携包和对应源码](https://github.com/EAXMAX123/EAXExtractor-Windows/releases)

## 开始使用

1. 安装以 `windows-x64-setup.exe` 结尾的文件，或者完整解压便携包并运行 `EAXExtractor.exe`。
2. 在「预览」里粘贴分享文案、文件链接或磁力链接。导入本地种子也可查看文件列表。选好资源后添加到下载队列。
3. 在「下载记录」里搜索、暂停、恢复任务或打开文件所在目录。在「设置 → 外观与主题」可选择纯黑、纯白或跟随系统。

## 浏览器连接

在「设置 → 连接与工具」打开浏览器连接说明。安装版会注册本机连接，便携版先运行 `register-browser.cmd`。在 Chrome 或 Edge 的扩展管理页开启开发者模式，加载程序目录中的 `browser-extension`。自动接管默认关闭，可按需开启。网页提供多个 HLS 清晰度时，可在扩展中选择；带独立音轨的所选资源可由本机合并。

## 更新与来源

Windows 版从本仓库检查后续正式版本。公开预览版可在 Releases 中下载。每个分发包附有 SHA-256 校验清单和对应源码。应用使用 Flutter、Gopeed、FFmpeg 及文析助手的开源代码，许可说明随源码和程序提供。

[项目网站](https://eaxsite.pages.dev/) · [Android 版](https://github.com/EAXMAX123/EAXExtractor)
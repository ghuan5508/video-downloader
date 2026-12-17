软件及下面文字全由ai生成


# 万能下载 VideoDownloader

iOS 视频下载工具：粘贴视频链接，自动解析标题、封面和清晰度，选一个就下载，完成后保存到相册或文件。

## 功能

- 粘贴链接自动解析，支持分享文案里夹带的链接（自动提取）
- 剪贴板有链接时一键填入
- 清晰度列表可选，显示文件大小
- 下载管理：进度、速度、暂停、继续、重试、删除
- 下载历史，可一键重新解析
- 完成自动保存到相册（或文件，可在设置里改）
- 网页嗅探：任意网站在内置浏览器里打开播放，自动检测视频资源
- 防呆：链接校验、重复下载拦截、空间检查、中文错误提示

## 支持范围（说实话）

- B站：支持，清晰度列表可选。未登录状态下平台只给到 720P 左右，这是 B站的限制。
- 抖音：支持分享链接，尽量取无水印版本。平台风控时可能解析失败，稍后再试。
- 直链：mp4 / mov / m3u8 等视频直链直接下载。
- 其他网站：走网页嗅探，打开页面播放后自动检测 mp4 / m3u8 资源。加密流（DRM、blob）无法下载。
- YouTube：暂不支持。它的解析需要签名破解，iOS 端没有稳定方案，建议用电脑下载。

平台接口随时可能改版，某个站突然解析不了属于正常现象，更新解析逻辑即可。

## 安装

GitHub Actions 自动编译未签名 IPA，发布在 Releases 里。下载 IPA 后，用自己的个人证书签名工具（如 ESign、牛蛙助手、Sideloadly 等）签名安装。

## 构建

推送到 main 分支自动触发 GitHub Actions（macOS）编译：XcodeGen 生成工程 → xcodebuild 未签名构建 → 打包 IPA → 发布 Release。构建结果写在 BUILD_STATUS.md。

本地构建需要 Mac + Xcode + XcodeGen：

```bash
brew install xcodegen
swift scripts/make_icon.swift
xcodegen generate
open VideoDownloader.xcodeproj
```

## 说明

仅供个人学习与自用，请尊重版权与各平台服务条款，不要下载无权保存的内容。

# 摩刻（MotoMoment / MotoTrack）

轻量、零云端依赖、开源免费的 **iOS + Android 双端**摩托车姿态与轨迹记录工具——记下每一次压弯瞬间与骑行记忆。

> **最新版本：`v0.04.001`** ｜ 无广告 · 零登录 · 纯本地记录 · 双端 GPX 1.1 数据完全互通

---

## 核心功能

- **20–30 Hz 姿态与压弯测量**：采用四元数 SLERP 抗震滤波与重力投影车体坐标系，自动识别车把 **竖放 / 横放** 及任意支架倾角（0° / 45° / 90°），精准记录左右压弯角、俯仰角及横向/纵向 G 值。
- **赛级仪表盘 + 低功耗黑屏模式**：支持高刷（30 Hz）/ 省电（10 Hz）独立切换、动态摩擦圆、全屏专注模式、仪表前台防息屏，以及锁屏后台持续保活记录。
- **GPS + 气压计融合海拔**：互补滤波平滑海拔起伏，导航级飞点过滤（隧道/高架防假极速），无气压计机型自动优雅降级。
- **双端统一的增强型 GPX 1.1 导出**：导出时自动选取行驶中的「最长直道巡航段」作为直立基准归零校准（自动排除停车支边撑歪车段），无损保留 `rawQuat`、毫秒级 UTC 时间、精度 `hAcc/vAcc` 与 G 值。
- **9:16 骑行记忆海报（iOS）**：3 点抗颠簸平滑 + 五维加权评分（压弯/爆发/极速/远行/丝滑）、动态 TOP 3 成绩、弯心速度、16 型骑手人格、21 套电影感航拍底图与相册自选底图。

---

## 快速下载与安装

打开仓库右侧 **[Releases (`latest`)](https://github.com/ZicoXXX/MotoTrack/releases/tag/latest)** 页面即可免费下载双端最新安装包：

### Android 安卓版（推荐 · 10 MB 直接安装）
1. 直接下载 **[`MotoTrack-android.apk`](https://github.com/ZicoXXX/MotoTrack/releases/download/latest/MotoTrack-android.apk)**。
2. 手机点击安装即可使用（使用原生定位与传感器服务，**不依赖 Google Play 服务**，国产安卓机直接可用）。
3. 首次录制请授予「精确定位」与「通知」权限（用于锁屏前台服务保活）。

### iOS 苹果版（自签 / 巨魔安装）
1. 下载 **[`MotoTrack.ipa`](https://github.com/ZicoXXX/MotoTrack/releases/download/latest/MotoTrack.ipa)**。
2. 使用 **Sideloadly / SideStore / AltStore / TrollStore** 安装到 iPhone。
3. 首次安装需在 iPhone **设置 → 隐私与安全性 → 开发者模式** 中开启开发者模式，并在 **设置 → 通用 → VPN 与设备管理** 中信任证书。

---

## 目录结构

```text
MotoTrack/
├── MotoTrack/                 # iOS 原生源码（SwiftUI + CoreMotion + CoreLocation）
├── MotoTrack.xcodeproj/       # Xcode 工程文件
├── android/                   # Android 原生源码（Kotlin + Jetpack Compose + ForegroundService）
├── .github/workflows/         # GitHub Actions 双端云端自动构建与 Release 发版
│   ├── build-ipa.yml          # macos-latest 自动打包 iOS IPA
│   └── build-android.yml      # ubuntu-latest 自动打包 Android APK
└── ota-manifest.json          # GitHub 端零服务器 OTA 版本清单
```

## 云端自动构建说明

本项目完全支持 **零本机环境** 通过 GitHub Actions 云端自动出包：
- 修改 `MotoTrack/` 并推送至 `main` → 自动触发 `build-ipa.yml` 构建并更新 `latest` 中的 `MotoTrack.ipa`。
- 修改 `android/` 并推送至 `main` → 自动触发 `build-android.yml` 构建并更新 `latest` 中的 `MotoTrack-android.apk`。

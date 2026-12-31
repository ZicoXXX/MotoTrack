# 摩刻（MotoMoment / MotoTrack）

轻量、零云端依赖、可自签安装的 iOS 摩托车姿态与轨迹记录工具——记下每一次压弯瞬间与骑行记忆。

## 核心功能

- **20 Hz 姿态与压弯测量**：采用四元数 SLERP 抗震滤波，结合重力投影车体坐标系，支持车把 **平放 / 45° 斜放 / 90° 竖立** 任意安装角度，准确记录左右压弯角、俯仰角及横向/纵向 G 值。
- **竖屏防遮挡 + 横屏双栏驾驶舱**：自动适配横竖屏，横置支架秒变赛级驾驶舱仪表；内置低功耗黑屏模式。
- **GPS + 气压计融合海拔**：互补滤波平滑海拔起伏，支持锁屏后台持续记录。
- **导出增强型 GPX 1.1**：自动选取行驶中的「最长直道巡航段」作为直立基准重算倾角，无损保留 `rawQuat`、毫秒级 UTC 时间、精度 `hAcc/vAcc` 与 G 值。
- **App 内一键生成 9:16 骑行记忆海报**：3 点抗颠簸平滑 + 五维多信号加权评分（压弯/爆发/极速/远行/丝滑）、16 型骑手 MBTI 人格、10 套航拍预设底图及相册自选底图，**长按海报直接保存到相册**。

## 目录结构

```text
MotoTrack/
├── MotoTrack/                 # iOS 原生源码（SwiftUI + CoreMotion + CoreLocation + Assets）
├── MotoTrack.xcodeproj/       # Xcode 工程文件
├── .github/workflows/         # GitHub Actions 云端自动打包未签名 IPA 与 Release
└── ota-manifest.json          # GitHub 端 OTA 版本清单
```

## 获取与安装 IPA

1. 打开仓库 **Releases (`latest`)** 页面，下载最新的 **`MotoTrack.ipa`**（每次更新 iOS 代码会自动构建并更新 Release）。
2. 使用 **Sideloadly / SideStore / AltStore** 自签安装到 iPhone。
3. 首次安装需在 iPhone **设置 → 隐私与安全性 → 开发者模式** 中开启开发者模式，并在 **设置 → 通用 → VPN 与设备管理** 中信任证书。

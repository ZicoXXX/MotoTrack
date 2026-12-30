# MotoTrack

轻量、零云端依赖、可自签安装的 iOS 摩托车轨迹与姿态记录工具，配合 Blender 一键还原 3D 骑行路线与压弯动画。

## 核心功能

- **20 Hz 姿态与压弯测量**：采用四元数 SLERP 抗震滤波，结合重力投影车体坐标系，支持车把 **平放 / 45° 斜放 / 90° 竖立** 任意安装角度，准确记录左右压弯角、俯仰角及横向/纵向 G 值。
- **GPS + 气压计融合海拔**：互补滤波平滑海拔起伏，支持锁屏后台持续记录。
- **导出增强型 GPX 1.1**：自动选取行驶中的「最长直道巡航段」作为直立基准重算倾角，同时无损保留原始四元数 `rawQuat`、毫秒级 UTC 时间、精度 `hAcc/vAcc` 与 G 值。
- **App 内一键生成 9:16 骑行人格海报**：本地分析「左弯偏执狂 / 贴地飞行家 / 弹射指挥官」等人格与五维评分，内置 **10 套预设航拍背景**（清晨/早上/中午/下午/日落/夜骑/凌晨/山路/海边/城市）并支持相册照片，**长按海报即可直接保存到相册**。
- **Blender 3D 路线与追尾动画**：`blender/import_mototrack_gpx.py` 一键生成 3D 轨迹带与绑定摩托车的 `Bike_ChaseCam` 压弯动画。

## 目录结构

```text
MotoTrack/
├── MotoTrack/                 # iOS App 源码（SwiftUI + CoreMotion + CoreLocation）
│   └── Backgrounds/           # 内置 10 套 9:16 航拍预设背景
├── blender/                   # Blender 3D 导入与社媒出片脚本
├── assets/backgrounds/        # 预设背景原图
├── .github/workflows/         # GitHub Actions 云端打包未签名 IPA
└── ROADMAP.md                 # 分阶段开发路线图
```

## 获取与安装 IPA

1. 打开仓库 **Releases (`latest`)** 页面，直接下载最新的 **`MotoTrack.ipa`**（每次推送到 `main` 会自动构建并更新 Release；也可在 **Actions** 产物 `MotoTrack-iOS-IPA` 中下载）。
2. 使用 **Sideloadly / SideStore / AltStore** 自签安装到 iPhone。
3. 首次安装需在 iPhone **设置 → 隐私与安全性 → 开发者模式** 中开启开发者模式，并在 **设置 → 通用 → VPN 与设备管理** 中信任证书。

## Blender 3D 导入示例

```bash
blender --background --python blender/import_mototrack_gpx.py -- \
  --gpx "path/to/ride.gpx" \
  --out "output/ride.blend"
```

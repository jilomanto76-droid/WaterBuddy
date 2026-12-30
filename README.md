# WaterBuddy for macOS · 三猫喝水桌宠

原生 Swift + AppKit 打造的轻量 macOS 桌面喝水宠物应用（零第三方依赖，支持 **Apple Silicon M1/M2/M3/M4** 与 **Intel Mac**，系统要求 **macOS 12.0+**）。

## ✨ 功能特色

- **3 只猫咪 × 2 种画风**：
  - 小暹罗（软萌绘本风 / 写实真猫风）
  - 英短蓝猫（软萌绘本风）
  - 小布偶（软萌绘本风 / 写实真猫风）
  - 严格按需懒加载贴图，切换时立即释放旧缓存，低内存占用。
- **不抢焦点的桌面悬浮小猫**：
  - 透明无边框置顶浮窗，点击/拖拽/抚摸不会打断当前输入。
  - 透明区域点击穿透，全屏看视频/玩游戏时自动隐藏。
  - 屏幕右上角菜单栏常驻当前猫咪圆形小图标。
- **完整动画剧场**：
  - **喝水提醒 & 快渴死彩蛋**：随机 `30–50` 分钟（可自定义）提醒，点击小猫后弹出小水壶弧线倒水并自动 `+1 杯`。
  - **久坐提醒**：连续使用电脑 60 分钟提醒起身伸懒腰，离开 10 分钟或锁屏/休眠自动清零（使用原生 `CGEventSource`，无需辅助功能权限）。
  - **敲小键盘发疯剧场（约 30s）**：侧身掏键盘 → 键盘从背后划弧线飞到身前 → 正常敲 → 抓狂 → 狂敲加速 → 砸键盘摆烂 → 反向收进背后！
  - **打盹睡觉剧场（约 30s / 闲置 3 分钟自动睡）**：打哈欠 → 睡着冒 `Zzz` → 伸懒腰醒来。
  - **互动彩蛋**：悬停切换自绘小白手套光标，竖向揉搓 1 秒触发呼噜眯眼；软萌绘本风专属支持**拖拽拎后颈皮阻尼摆动**与**戳肚子**！
- **记录与设置面板**：
  - 双击小猫或点击菜单栏图标打开（暖奶油色系）。
  - 「喝水记录」：今日杯数圆环进度、`+1/-1 杯` 按钮、最近 7 天杯数柱状图与目标虚线。
  - 「设置与预览」：自定义每日目标与每杯容量、猫咪品种/画风/尺寸、随机提醒间隔、免打扰时段、开机自启（`LaunchAgents`），以及即时动作预览按钮。

## 📥 下载与安装（给 Mac 朋友）

1. 前往本仓库右侧 **Releases** 下载最新的 **`WaterBuddy-macOS.dmg`**（推荐）或 **`WaterBuddy-macOS.zip`**。
2. 打开 `.dmg`，将 **`WaterBuddy.app`** 拖入 `Applications`（应用程序）文件夹。

### ⚠️ 首次打开提示（应用未做苹果付费公证签名）

如果双击时 macOS 提示“无法验证开发者”或“已损坏，无法打开”，任选以下一种方法放行即可（仅需一次）：

- **方法一（右键打开，macOS 12–14）**  
  在「应用程序」中找到 `WaterBuddy`，按住 **Control 键点击（或右键点击）** → 选择 **「打开」** → 在弹窗中再点 **「打开」**。
- **方法二（系统设置放行，macOS 15 Sequoia 及以上）**  
  先双击一次并点「完成」→ 打开 **系统设置 → 隐私与安全性** → 向下滚动找到 `WaterBuddy` → 点击 **「仍要打开」** 并确认密码。
- **方法三（终端一行命令）**  
  ```bash
  xattr -cr /Applications/WaterBuddy.app
  ```

## 🛠 本地从源码构建（macOS）

```bash
chmod +x scripts/build_macos.sh
bash scripts/build_macos.sh
```

构建产物位于 `dist/` 目录：
- `dist/WaterBuddy.app`（Universal Binary: `arm64` + `x86_64`）
- `dist/WaterBuddy-macOS.dmg`
- `dist/WaterBuddy-macOS.zip`

## 📁 数据存储位置

- 设置文件：`~/Library/Application Support/WaterBuddy/pet_settings.json`
- 饮水记录：`~/Library/Application Support/WaterBuddy/pet_water_log.json`
- 开机自启：`~/Library/LaunchAgents/com.waterbuddy.desktoppet.plist`

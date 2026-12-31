<p align="center">
  <img src="docs/banner_3cats.png" alt="WaterBuddy 三猫喝水与久坐提醒桌面宠物" width="880" />
</p>

<h1 align="center">WaterBuddy · 三猫喝水与久坐提醒桌面宠物</h1>

<p align="center">
  <strong>超轻量 · 不抢焦点 · 纯本地不联网 · Windows &amp; macOS 双平台原生支持</strong>
</p>

<p align="center">
  <a href="https://github.com/jilomanto76-droid/WaterBuddy/releases/latest"><strong>📥 前往 Releases 下载最新版（Windows / macOS）</strong></a>
</p>

---

## 一、效果预览

### 1. 三只小奶猫 & 特色动作（小暹罗 · 英短蓝猫 · 小布偶）

<p align="center">
  <img src="docs/cats_showcase.png" alt="三猫特色动作预览" width="860" />
</p>

### 2. 喝水记录与设置界面（统一极简圆角风）

<p align="center">
  <img src="docs/ui_overview.png" alt="喝水记录与设置界面" width="860" />
</p>

### 3. 趣味互动体验：1 秒撸猫 · 拖拽拎后颈皮 · 戳肚子怕痒

<p align="center">
  <img src="docs/petting_demo.png" alt="撸猫、拎后颈皮与戳肚子交互展示" width="880" />
</p>

---

## 二、核心特色

- **三只小奶猫 + 双画风一键切换**：内置 **小暹罗**、**英短蓝猫**、**小布偶**，三只猫均完整支持 **软萌绘本风** 与 **写实真猫风** 原地切换（共 108 张高清透明动作帧，切猫时托盘/菜单栏与窗口图标同步联动）。
- **喝水提醒 + 倒水喝水动画 + 「快渴成猫干」彩蛋**：
  - 支持自定义随机提醒间隔（默认每 **30～50 分钟**随机提醒），免打扰时段与离开电脑时静默不打扰；
  - 到点吐舌头配空水盆 + 浅色低透明轻气泡；点一下小猫触发 **倾斜水壶倒水 → 低头咕咚舔水 → 满足舔嘴角**，顺便自动记 `+1 杯`；
  - 若连续错过提醒太久不喝水，会触发软绵绵瘫成一滩猫饼的**「快渴成猫干」彩蛋**！
- **智能久坐检测 + 伸懒腰翻滚动画**：
  - 真实检测系统键鼠活跃时间（Windows 用 `GetLastInputInfo`，macOS 用 `CGEventSource` 无需辅助功能权限）；
  - 累计工作满 **60 分钟**（连续无操作 ≥ 10 分钟或锁屏/休眠才清零）提醒起身活动，点一下表演**大伸懒腰 + 翻肚皮打滚**。
- **两段 ~30 秒日常小剧场**：
  - **打盹剧场**：坐姿 → 打大哈欠 → 趴睡飘淡 `Zzz` → 醒来大伸懒腰 → 坐姿；
  - **打工崩溃剧场**：坐姿 → 从背后弧线掏出小键盘 → 正常敲 → 皱眉抓耳挠腮 → 疯狂拍打 → 一头砸键盘摆烂 → 把键盘甩回背后收工。
- **防误触 1 秒垂直撸猫 + 绘本风专属互动**：
  - 鼠标移上小猫变小手，**上下轻抚满 1 秒**才进入眯眼呼噜冒爱心状态；
  - **软萌绘本风专属**：拖拽换位置变**「拎后颈皮」**悬空随速度荡秋千；轻点肚子触发**「怕痒扭动」**。
- **极致轻量化 & 全屏自动隐身**：
  - 严格按需懒加载单套画风，常驻内存仅约 **30～35 MB**、空闲 CPU `< 1%`、绝不抢焦点；
  - 看视频、玩游戏、放 PPT 全屏时自动隐藏；纯本地保存数据，完全不联网。

---

## 三、下载与使用指南

请前往右侧或上方 [**Releases 页面**](https://github.com/jilomanto76-droid/WaterBuddy/releases/latest) 按你的系统下载：

### Windows 版（`WaterBuddy-Windows.zip`）
1. 下载 `WaterBuddy-Windows.zip` 并解压，**直接双击 `WaterBuddy.exe`** 即可运行（依赖系统自带 .NET Framework 4.8，免安装）。
2. 首次运行若 Windows Defender 弹出蓝框「Windows 已保护你的电脑」，因为个人编译未购置商业证书，点击 **「更多信息」→「仍要运行」** 即可。

### macOS 版（`WaterBuddy-macOS.dmg` 或 `WaterBuddy-macOS.zip`）
支持 **macOS 12.0+**，通用二进制原生兼容 **Apple Silicon（M1～M4）与 Intel Mac**：
1. 推荐下载 **`WaterBuddy-macOS.dmg`**，双击打开后将 `WaterBuddy.app` 拖进 `Applications`（应用程序）文件夹。
2. **首次打开说明**（未购置苹果开发者年度签名证书）：
   - **方法一**：在 `Applications` 中**右键点击 `WaterBuddy.app` → 选择「打开」→ 弹窗中再点「打开」**；
   - **方法二（macOS 15+ 若直接拦截）**：打开 **系统设置 → 隐私与安全性**，向下滚动找到 `WaterBuddy` 点击 **「仍要打开」**；
   - **方法三（终端一步放行）**：
     ```bash
     xattr -cr /Applications/WaterBuddy.app
     ```

---

## 四、仓库目录结构

- `Sources/` — macOS 原生 Swift 5 + AppKit 源码（零第三方依赖）
- `scripts/build_macos.sh` — macOS Universal Binary (`arm64 + x86_64`) 与 DMG/ZIP 一键构建脚本
- `windows/` — Windows 原生 C# WinForms (.NET Framework 4.8) 源码与 `build.ps1` 构建脚本
- `Resources/` — 108 张已去背规范化的透明小猫动作帧（三猫 × 双画风完整版）+ 3 套高清猫头图标
- `.github/workflows/build-macos.yml` — GitHub Actions macOS 自动构建与 Release 发布工作流

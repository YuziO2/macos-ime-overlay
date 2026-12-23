<p align="center">
  <img src="assets/sample-overlay.png" width="140" alt="IMEOverlay Icon" />
</p>

<h1 align="center">macOS IME Overlay</h1>

<p align="center">
  为 <strong>macOS 原生输入法</strong>（简体中文拼音 <code>SCIM</code>、繁体中文 <code>TCIM</code>、日文 <code>Kotoeri</code> 等）在候选栏右侧显示一张<strong>不撑高候选栏、点击穿透、Retina 高分清晰</strong>的透明图片。
</p>

## 特性

- **不占顶栏、不占程序坞**：`LSUIElement = true`，无顶部菜单栏图标、无 Dock 图标，平时在后台完全静默运行。
- **零权限即可运行**：无需关闭 SIP、无需屏幕录制权限、无需辅助功能权限。
- **ViewBridge / 液态玻璃候选窗追踪**：通过比对原生输入法进程（`com.apple.inputmethod.*`）离屏几何与当前宿主 App 的在屏浮窗，精准跟随候选栏出现、移动、伸缩与隐藏。
- **不撑高、不裁剪、不拦截点击**：以独立透明 `NSPanel` 贴合候选栏右外侧底边，向上自然探出；支持全屏应用、多桌面与屏幕边缘自动防裁切。
- **自定义图片目录 & 定时随机切换**：支持 PNG / JPG / WebP / BMP，按长边等比缩放，每 15 分钟无重复随机切换。

## 下载与安装

### 方式一：直接下载预编译版本（推荐）

前往 [Releases](https://github.com/YuziO2/macos-ime-overlay/releases) 下载最新的 Universal 版本（`.dmg` 或 `.zip`，同时支持 Apple Silicon 与 Intel Mac），将 `IMEOverlay.app` 拖入 `/Applications`。

> 由于使用 ad-hoc 签名、未做 Apple Developer 公证，首次打开从浏览器下载的版本如遇系统拦截，在终端执行一次即可：
> ```bash
> xattr -dr com.apple.quarantine /Applications/IMEOverlay.app
> ```

### 方式二：从源码构建安装

```bash
./scripts/install.sh
```

默认会构建并安装到 `~/Applications/IMEOverlay.app`。安装到系统应用目录可执行：

```bash
INSTALL_DIR=/Applications ./scripts/install.sh
```

## 使用与设置

1. **静默启动**：首次打开 `IMEOverlay.app`（`open ~/Applications/IMEOverlay.app`）后会在后台静默运行，直接打中文即可看到效果。
2. **打开设置窗口**：应用运行期间，**再次打开 `IMEOverlay.app`**（聚焦搜索 / 访达双击 / `open ~/Applications/IMEOverlay.app`）会弹出设置窗口，可在界面中：
   - 通过访达选择器自由设置**图片目录**
   - 调整最大尺寸、切换间隔、X/Y 偏移量
   - 立即换一张图片
   - 开启/关闭**登录时自动启动**
   - 退出后台进程
   关闭设置窗口后自动回到后台静默状态。
3. **配置文件热重载**：也可以直接编辑 `~/.config/macos-ime-overlay/config.json`，保存后 2 秒内自动生效：

```json
{
  "enabled" : true,
  "imageDir" : "~/.config/macos-ime-overlay/images",
  "intervalMinutes" : 15,
  "maxSize" : 160,
  "offsetX" : 4,
  "offsetY" : 0
}
```

## 卸载

```bash
./scripts/uninstall.sh
```

## 许可

本项目采用 [MIT License](LICENSE) 开源。

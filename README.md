# UbuntuCursor

一键为 **Ubuntu 24.04 + KDE Plasma** 安装自定义鼠标光标主题的脚本。

主文件：[`Install.sh`](Install.sh) · 效果预览：[`preview.png`](preview.png)

![UbuntuCursor preview](preview.png)

`Install.sh` 是**完全自包含**的：Python 生成器、内置的三套素材（普通箭头 / 等待 / 文本 I-beam）和全部逻辑都在一个文件里，不需要联网、`sudo`、Pillow、ImageMagick 或 `xcursorgen`。运行时仍会优先读取同目录 `Assets/` 中的 PNG。

---

## 先回答：一张母版，还是准备多套分辨率？

**推荐只准备一张高分辨率透明 PNG 母版，由程序生成多档尺寸。**

原因：

1. 鼠标指针在屏幕上通常只占 **24–168 物理像素**，不是显示器分辨率。4K 屏幕不需要一张 3840×2160 的光标图。
2. XCursor 主题本来就把同一图形的多个名义尺寸（nominal size）装在同一个 `.cursor` 文件里；KDE / XCursor 会根据当前缩放自动挑选最接近的尺寸，而不是把 4K 图片整张显示出来。
3. 手工准备多套分辨率容易画风/热点/边缘不一致，而且体积更大。
4. 母版越大，缩小后的边缘越好。建议每个角色准备 **512×512 RGBA**（最低 256×256，最大 1024×1024，透明背景，非交错 PNG）。

每个角色只需一张母版；本工具会为每个角色自动生成 **25 个名义尺寸**：

```text
12, 16, 18, 20, 24, 28, 30, 32, 36, 40, 42, 48, 56,
60, 64, 72, 80, 84, 96, 108, 120, 128, 132, 144, 168
```

同时自动检测当前显示器的物理分辨率和 KDE 缩放，用来选择**初始逻辑光标尺寸**：

| 最大逻辑高度 | 推荐逻辑尺寸 |
| --- | --- |
| ≤ 1200 px | 24 |
| 1201–1600 px | 28 |
| 1601–2200 px | 32 |
| 2201–3200 px | 40 |
| > 3200 px | 48 |

例：3840×2160 @ 200% → 逻辑 1920×1080 → 推荐 24；KDE 在 Wayland 上会请求 24×2 = 48 px 的素材，主题里已有该尺寸。3840×2160 @ 100% → 推荐 32。

可以用 `--size N` 覆盖自动值。

---

## 当前素材的情况

`Assets/` 现在有三张 **100×100 RGBA** 的猫咪主题图片，脚本会自动映射：

| 文件 | XCursor 角色 | 同时生成别名 |
| --- | --- | --- |
| `arrow.png` | `left_ptr` | `default`、`arrow`、`top_left_arrow` |
| `Wait.png` | `wait` | `watch` |
| `ibeam.png` | `text` | `xterm`、`ibeam` |

因此当前安装会替换**普通箭头、等待、文本 I-beam** 三种光标；调整大小、手形等其他角色仍然从安装前的主题继承，不会变成错误形状。

当前素材是彩色猫咪插画，自动衬底检测会跳过它们（因为不是深色细线素材），所以在线稿/白色区域上仍能保持原图颜色。预览在 [preview.png](preview.png)。

**素材分辨率提醒**：100×100 对常见的 24/32/48 px 足够；如果经常使用 96 px 以上的大光标或 3× 缩放，建议把母版换成 256×256 或 512×512，重新运行即可，脚本会自动生成更清晰的版本。

要替换更多角色，把对应文件放进 `Assets/` 后重新运行即可，例如：

```text
Assets/left_ptr.png     普通箭头（default.png 也可以）
Assets/text.png         文本 I-beam
Assets/wait.png         等待
Assets/progress.png     后台处理
Assets/crosshair.png    十字
Assets/help.png         帮助
Assets/not-allowed.png  禁止
Assets/ew-resize.png    水平调整
Assets/ns-resize.png    垂直调整
Assets/nwse-resize.png  对角调整（↘↖）
Assets/nesw-resize.png  对角调整（↙↗）
Assets/pointer.png      手形链接
Assets/openhand.png     张开手
Assets/closedhand.png   抓取
```

也支持这些常见别名：`default`、`arrow`、`top_left_arrow`、`xterm`、`ibeam`、`watch`、`cross`、`question_arrow`、`crossed_circle`、`fleur`、`h_double_arrow`、`v_double_arrow`、`bd_double_arrow`、`fd_double_arrow`、`hand1`、`hand2`、`grab`、`grabbing`。

### 热点

- 箭头/手形默认自动取“最上方可见像素的中间”作为热点；
- 其他角色默认取可见区域的中心；
- 需要精确控制时，在 PNG 旁放同名 `.hotspot` 文件（两个数字，原图像素坐标）：

```text
Assets/text.hotspot
32 32
```

支持 `default.hotspot` 或 `default.png.hotspot`。

---

## 环境要求

- Ubuntu 24.04（Kubuntu / KDE Plasma 5.27，也兼容 Plasma 6）
- KDE Plasma 会话（X11 或 Wayland 均可）
- Python 3.8+（Ubuntu 24.04 默认自带 3.12）
- **普通桌面用户**权限，不需要也不允许 `sudo`
- 约 1 MB 磁盘空间

依赖检测在脚本开头完成；缺 Python 时会给出 `sudo apt install python3` 提示。

---

## 安装

```bash
chmod +x Install.sh
./Install.sh
```

脚本会：

1. 检测显示器分辨率、KDE 全局缩放；
2. 从 `Assets/`（没有则用脚本内置的三套素材）生成多尺寸 XCursor；
3. 安装到 `~/.icons/UbuntuCursor/`；
4. 写入 `~/.config/kcminputrc` 的 `[Mouse] cursorTheme/cursorSize`；
5. 调用 `plasma-apply-cursortheme`（如果存在）并发送 KDE `CursorChanged` D-Bus 信号；
6. 保存原始主题/尺寸到 `~/.config/ubuntucursor/state.env`，供卸载恢复。

立即生效的情况：KWin / 桌面 / 新启动的应用。部分 Firefox、Electron、GTK 应用可能只在重启后刷新；注销再登录一定生效。

### 常用选项

```bash
./Install.sh --size 32            # 指定逻辑尺寸
./Install.sh --no-apply           # 只安装文件，不切换当前 KDE 光标
./Install.sh --dry-run            # 只检测/生成/校验，不写家目录
./Install.sh --self-test          # 内置自动测试
./Install.sh --assets ./MyIcons   # 使用其他素材目录
./Install.sh --no-contrast        # 关闭深色细线素材的白色衬底
```

完整帮助：`./Install.sh --help`。

`--no-apply` 在**卸载**时的含义是：仍然恢复配置（避免配置指向已删除的主题），但不发送实时刷新信号。

---

## 卸载与恢复

```bash
./Install.sh --uninstall
```

行为：

- 只有当前主题仍是 `UbuntuCursor` 时，才恢复安装前的 `cursorTheme`；否则保留你自己后来改的主题；
- 只有当前尺寸仍等于安装时的尺寸时，才恢复原尺寸；
- 如果原主题已被删除，则删除配置键回到 KDE 默认；
- 原来没有 `cursorTheme`/`cursorSize` 键的，会删除这两个键，而不是伪造一个值；
- 删除 `~/.icons/UbuntuCursor` 和 `~/.config/ubuntucursor`；
- 不会删除 `~/.config/kcminputrc` 其他内容（其他组、注释、无关键都保留）。

手动确认：

```bash
kreadconfig5 --file kcminputrc --group Mouse --key cursorTheme
kreadconfig5 --file kcminputrc --group Mouse --key cursorSize
# Plasma 6 把 5 换成 6
```

---

## 测试方法

### 1. 内置自动测试（推荐先跑）

```bash
./Install.sh --self-test
```

期望最后输出：

```text
自检通过 (PASS)
```

它会验证：PNG 解码、缩放、25 尺寸 Xcursor 写入、别名、显示检测、KDE 配置读写。

### 2. 无副作用试运行

```bash
./Install.sh --dry-run
```

会显示检测到的每台显示器和推荐尺寸，并在 `/tmp` 生成、校验完整主题，不写入 `~/.icons` 和 KDE 配置。加 `--keep-temp` 可保留临时主题用于检查。

### 3. 真机 KDE 验收

在 Kubuntu 24.04 的桌面终端中：

```bash
chmod +x Install.sh
./Install.sh
```

逐项检查：

1. **主题出现**：系统设置 → 外观 → 光标，列表中应有 `UbuntuCursor`；尺寸下拉框应能看到 12–168 px 多档。
   ```bash
   plasma-apply-cursortheme --list-themes | grep UbuntuCursor
   ```
2. **配置正确**：
   ```bash
   kreadconfig5 --file kcminputrc --group Mouse --key cursorTheme   # UbuntuCursor
   kreadconfig5 --file kcminputrc --group Mouse --key cursorSize    # 24/28/32/40/48...
   ```
   Plasma 6 使用 `kreadconfig6`。
3. **文件完整**：
   ```bash
   ls -l ~/.icons/UbuntuCursor/cursors/
   file ~/.icons/UbuntuCursor/cursors/left_ptr
   ```
   预期同时存在 `left_ptr`、`default`、`arrow`、`top_left_arrow`、`text`、`xterm`、`ibeam`、`wait`、`watch`；`file` 识别为 X11 cursor 数据。
4. **尺寸数量**（可选，使用 Python 直接数 Xcursor TOC）：
   ```bash
   python3 - <<'PY'
   import pathlib, struct
   p = pathlib.Path.home()/'.icons/UbuntuCursor/cursors/left_ptr'
   b = p.read_bytes()
   n = struct.unpack_from('<I', b, 12)[0]
   sizes = sorted({struct.unpack_from('<I', b, 16+i*12+4)[0] for i in range(n)})
   print(sizes)
   PY
   ```
   预期输出包含 `24, 32, 48, 96, 144, 168` 等 25 档。
5. **视觉/热点**：移动鼠标，粉色挂带的左上端应与指针热点对齐；悬停到文本输入框应看到猫咪 I-beam；等待状态应看到带加载圈猫头；分别换浅色和深色壁纸检查对比度。
6. **缩放自适应**：系统设置 → 显示和监控，依次把缩放改成 100%、125%、150%、200%，光标应保持清晰、不糊、大小合理；主题的物理尺寸会随缩放被 KDE 选择。
7. **尺寸切换**：在系统设置 → 外观 → 光标里选 24、32、48；每次应立刻看到大小变化。
8. **多显示器**：一台 4K@200% + 一台 1080p@100%，光标跨屏拖动时应保持合理大小（个别应用因 toolkit 差异可能延迟刷新）。
9. **卸载恢复**：
   ```bash
   ./Install.sh --uninstall
   kreadconfig5 --file kcminputrc --group Mouse --key cursorTheme  # 应回到安装前
   test ! -e ~/.icons/UbuntuCursor && echo "theme removed"
   ./Install.sh --uninstall   # 再跑一次，应提示“无需卸载”
   ```
10. **失败路径**：
    - `sudo ./Install.sh` 应拒绝；
    - `./Install.sh --size 999` 应拒绝；
    - 预先创建没有 `.ubuntucursor-theme` 标记的 `~/.icons/UbuntuCursor`，安装应拒绝覆盖。

### 4. 当前工作区已完成的测试

| 测试 | 结果 |
| --- | --- |
| `bash -n Install.sh` | 通过 |
| ShellCheck 0.10.0 | 0 warnings |
| `./Install.sh --self-test` | PASS |
| 模拟安装/重装/卸载，临时 `HOME` | PASS |
| 原主题/尺寸备份与恢复、无配置键恢复 | PASS |
| 4K@100% 自动选 32 px、4K@200% 选 24 px | PASS |
| KDE `plasma-apply-cursortheme` + D-Bus 信号调用参数 | PASS |
| 路径含空格、内置素材兜底、非本工具主题拒绝覆盖 | PASS |
| 多角色生成（left_ptr + text + wait）与别名 | PASS |
| 真机 XCursor 解析（独立第三方 `xcursor-format 0.5.1` 提取） | 3 个角色 × 25 帧，75/75 帧成功 |
| 彩色 RGBA / 调色板 PNG、热点映射 | PASS |
| 真实 KDE 桌面视觉验收 | 当前环境无 Linux/KDE 会话，需按上面第 3 节在目标机执行 |

当前执行环境是 Windows，无法启动真实 KDE 合成器；上述“PASS”来自 Linux 脚本仿真、KDE 命令桩和独立 XCursor 解析器验证。`Ubuntu 24.04 + KDE` 的最终视觉验收步骤已完整列出。

---

## 技术细节

- 主题目录：`~/.icons/UbuntuCursor/`（KDE 的 XCursor 搜索路径是 `~/.icons`，不是 `~/.local/share/icons`）。
- 每个 `.cursor` 文件包含 25 个图像帧，图像宽高等于名义尺寸，热点在图像内；ALPHA 预乘、BGRA 小端像素。
- 生成的 `index.theme` 的 `Inherits` 指向安装前的主题（例如 `breeze_cursors`），所以没提供的角色会自然继承。
- 自动衬底仅对“深色、细线、低覆盖率的单色素材”生效，不改变形状和热点；`--no-contrast` 可关闭。
- 静态光标主题，不支持动画多帧 `.ani`；不支持 SVG 直接渲染；PNG 不支持 Adam7 交错。
- 单张素材上限 1024×1024。
- 脚本不依赖网络，不修改系统目录，不写 `/usr`。

## 文件布局

```text
Install.sh                 自包含安装/卸载脚本（内置三套素材）
Assets/arrow.png           普通箭头母版 100×100
Assets/Wait.png            等待母版 100×100
Assets/ibeam.png           文本 I-beam 母版 100×100
default.png                旧版原始素材备份，不再参与生成
preview.png                三种角色的效果预览
README.md                  本文件
```

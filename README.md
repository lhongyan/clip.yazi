# clip.yazi

纯 Lua、零编译的 Yazi 剪贴板与文件搬运插件，提供两条互不干扰的通道：

- **内部临时剪贴板**：只记录文件/目录绝对路径，用系统 `cp -a` / `mv` 搬运，**完全不碰系统剪贴板**。
- **系统剪贴板**：与外部应用互拷文件，还能直接把系统剪贴板里的**图片**（截图等）保存到当前目录。

适配 Yazi 26.9+，无后台定时器，不占用额外资源。

## 命令

`plugin clip -- <action>` 支持以下 5 个 `action`：

| 参数 | 作用 |
| --- | --- |
| `store` | 把选中（或悬停）的文件/目录绝对路径存入插件临时剪贴板，不动系统剪贴板 |
| `cp` | 用 `cp -a` 把临时剪贴板内容复制到当前目录（可重复粘贴，同名自动改名 `name (1).ext`） |
| `mv` | 用 `mv` 把临时剪贴板内容剪切移动到当前目录（已移走的项自动移出临时剪贴板；同名自动改名） |
| `sys-copy` | 把选中（或悬停）的文件/目录以标准 `text/uri-list` 写入系统剪贴板，可在 GUI 文件管理器或其他应用中粘贴 |
| `paste` | 智能粘贴系统剪贴板到当前目录：文件 URI 用 `cp -a` 复制；图片（`image/png`、`image/jpeg`、`image/webp`、`image/bmp`、`image/gif`）直接保存为 `paste-YYYYMMDD-HHMMSS.<ext>` |

说明：

- 所有 `cp`/`mv` 在异步模式执行，不阻塞界面；完成后自动刷新目录并弹出结果通知。
- 内部临时剪贴板仅存在于当前 Yazi 会话内存中，退出 Yazi 即失效。
- 默认按名称冲突时自动编号（如 `report (1).pdf`），不会静默覆盖已有文件。

## 安装

### 使用 ya 包管理器

```sh
ya pkg add lhongyan/clip
```

### 手动安装

```sh
git clone https://github.com/lhongyan/clip.yazi ~/.config/yazi/plugins/clip.yazi
```

依赖：Linux 下 X11 使用 `xclip`，Wayland 使用 `wl-clipboard`（`wl-copy` / `wl-paste`）；内部搬运使用系统 `cp`、`mv` 与 `sh`。

## 快捷键配置（`keymap.toml`）

示例采用 `e c` 分组，并保留 `Ctrl+y` / `Alt+v` 直达键：

```toml
# 内部通道：e c c 暂存 → e c p 复制 / e c m 剪切
[[mgr.prepend_keymap]]
on   = [ "e", "c", "c" ]
run  = "plugin clip --mode=async -- store"
desc = "剪贴板：暂存选中文件路径（内部用）"

[[mgr.prepend_keymap]]
on   = [ "e", "c", "p" ]
run  = "plugin clip --mode=async -- cp"
desc = "剪贴板：复制（cp）暂存文件到当前目录"

[[mgr.prepend_keymap]]
on   = [ "e", "c", "m" ]
run  = "plugin clip --mode=async -- mv"
desc = "剪贴板：移动（mv）暂存文件到当前目录"

# 系统通道：与外部应用互拷
[[mgr.prepend_keymap]]
on   = [ "e", "c", "y" ]
run  = "plugin clip --mode=async -- sys-copy"
desc = "剪贴板：复制文件到系统剪贴板"

[[mgr.prepend_keymap]]
on   = [ "e", "c", "v" ]
run  = "plugin clip --mode=async -- paste"
desc = "剪贴板：粘贴系统剪贴板的文件/图片"

# 直达键
[[mgr.prepend_keymap]]
on   = "<C-y>"
run  = "plugin clip --mode=async -- sys-copy"
desc = "复制文件到系统剪贴板（Ctrl+y）"

[[mgr.prepend_keymap]]
on   = "<A-v>"
run  = "plugin clip --mode=async -- paste"
desc = "粘贴系统剪贴板文件/图片（Alt+v）"

[[mgr.prepend_keymap]]
on   = "<C-V>"
run  = "plugin clip --mode=async -- paste"
desc = "粘贴系统剪贴板文件/图片（Ctrl+Shift+V，需终端不拦截）"
```

### 关于 Ctrl+Shift+V

部分终端（如 Ghostty）默认把 `Ctrl+Shift+V` 绑定为终端自身的「粘贴文本」，按键不会传给 Yazi。若希望它在 Yazi 内触发文件/图片粘贴，需要在终端配置中解绑（例如 Ghostty 的 `~/.config/ghostty/config` 加 `keybind = ctrl+shift+v=unbind`）；不想改终端配置直接用 `Alt+v` 即可。

## License

MIT

# 天翼云电脑 Fedora RPM 重打包脚本

这是一个非官方辅助项目，用于把官方 Linux `.deb` 包在本地重打包成 Fedora 可安装的 RPM，并提供一个 KDE 快捷键接管守护脚本，让云电脑窗口获得焦点时临时屏蔽宿主 KDE 的全局快捷键。

本仓库**不包含**天翼云电脑客户端本体、厂商二进制文件、图标、资源文件、生成的 RPM，或从 Debian 包解压出来的任何 payload。你需要自行从天翼云/中国电信官方渠道下载 Linux `.deb` 安装包，并在本机运行脚本生成 RPM。

## 仓库内容

- `build-fedora-rpm.sh`：从本地官方 `.deb` 解包并重打包为 Fedora RPM。
- `fedora/ctyunclouddeskpublic.spec`：RPM 构建使用的 spec 文件。
- `tools/ctyun-shortcut-guard.sh`：KDE 快捷键守护脚本。云电脑窗口获得焦点时屏蔽 KDE 全局快捷键，切走后恢复。
- `tools/ctyun-shortcut-guard.service`：可选的 systemd 用户服务文件，用于登录后自动运行快捷键守护脚本。

## 仓库不包含的内容

以下文件不应提交到本仓库，也不建议公开再分发：

- 官方 `.deb` 安装包。
- 生成的 `.rpm` 包。
- 解包后的 `data/`、`control/`、`opt/`、`usr/` 等 payload 目录。
- 厂商可执行文件、动态库、图标、Qt 资源、翻译文件和其他捆绑资源。

换句话说：这个仓库只放“工具”，不放“天翼云电脑软件本体”。

## 构建 RPM

安装构建依赖：

```bash
sudo dnf install -y rpm-build python3 binutils tar
```

把官方 `.deb` 放到仓库目录，然后执行：

```bash
./build-fedora-rpm.sh ./CtyunClouddeskPublic-*.deb
```

如果当前目录里只有一个 `.deb` 文件，也可以省略参数：

```bash
./build-fedora-rpm.sh
```

生成的 RPM 位于：

```bash
rpmbuild/RPMS/x86_64/
```

安装：

```bash
sudo dnf install ./rpmbuild/RPMS/x86_64/ctyunclouddeskpublic-*.rpm
```

## 构建说明

- 脚本会从 Debian `control` 元数据读取版本号。
- 脚本只在本地解包和重打包官方 payload，不应把 payload 提交到仓库。
- spec 中禁用了 Fedora 的 RPM RPATH 检查，因为上游二进制 payload 内含厂商提供的 RPATH/RUNPATH，当前项目无法从源码重新构建修复。
- 构建脚本会在本地对解包后的打印机辅助脚本做 Fedora 兼容修补，让其运行时依赖检查支持 `dnf`/`yum` 包名。
- 如果不想修补解包后的辅助脚本，可以这样构建：

```bash
CTYUN_SKIP_PAYLOAD_PATCHES=1 ./build-fedora-rpm.sh ./CtyunClouddeskPublic-*.deb
```

- Fedora 默认仓库可能没有 `p910nd`。如果需要 USB 打印机转发功能，可能还需要第三方仓库或本地 RPM 提供该包。

## KDE 快捷键守护

在 KDE Wayland 下，`Alt+Tab` 这类全局快捷键会先被 KWin 处理，普通应用通常无法直接接管。`ctyun-shortcut-guard.sh` 会监控当前活动窗口：

- 当前窗口是天翼云电脑时：临时屏蔽 KDE 全局快捷键。
- 切到其他窗口时：恢复 KDE 全局快捷键。

这样可以更接近“云电脑窗口获得焦点时接管快捷键，离开时解除接管”的体验。

安装 KDE 窗口辅助工具：

```bash
sudo dnf install -y kdotool
```

手动测试：

```bash
./tools/ctyun-shortcut-guard.sh
```

如果你的云电脑窗口标题或窗口类不同，可以先获取当前窗口信息。执行后 5 秒内切到云电脑窗口：

```bash
sleep 5; echo "name:"; kdotool getactivewindow getwindowname; echo "class:"; kdotool getactivewindow getwindowclassname
```

然后用环境变量覆盖匹配规则，例如：

```bash
CTYUN_SHORTCUT_GUARD_TITLE_MATCH='天翼云电脑|云电脑' \
CTYUN_SHORTCUT_GUARD_CLASS_MATCH='^(CtyunClouddeskPublic|clouddesktop-qml)$' \
./tools/ctyun-shortcut-guard.sh
```

安装为 systemd 用户服务：

```bash
mkdir -p ~/.local/bin ~/.config/systemd/user
install -m 755 tools/ctyun-shortcut-guard.sh ~/.local/bin/ctyun-shortcut-guard
install -m 644 tools/ctyun-shortcut-guard.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now ctyun-shortcut-guard.service
```

查看状态和日志：

```bash
systemctl --user status ctyun-shortcut-guard.service
journalctl --user -u ctyun-shortcut-guard.service -f
```

停用并确保恢复 KDE 全局快捷键：

```bash
systemctl --user disable --now ctyun-shortcut-guard.service
busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel blockGlobalShortcuts b false
```

## 免责声明

这是非官方社区辅助项目，与天翼云、中国电信或相关厂商无关联，也不代表其认可或支持。请仅在你有权下载、安装和使用对应客户端安装包的前提下使用本项目。

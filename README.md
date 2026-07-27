# CTYun Desktop Fedora RPM Repack Scripts

Unofficial helper scripts for building a Fedora RPM from the official CTYun Cloud
Desktop Linux Debian package, plus a KDE shortcut guard for a more comfortable
cloud-desktop workflow.

This repository intentionally does **not** include the CTYun Cloud Desktop
client, vendor binaries, icons, resources, generated RPMs, or extracted Debian
package contents. You must download the Linux `.deb` package yourself from an
official CTYun/China Telecom source and build the RPM locally.

## What This Repo Contains

- `build-fedora-rpm.sh` - extracts a local `.deb` and repackages it as an RPM.
- `fedora/ctyunclouddeskpublic.spec` - Fedora RPM spec used by the build script.
- `tools/ctyun-shortcut-guard.sh` - KDE helper that disables global shortcuts
  while the CTYun window is focused and restores them when focus leaves.
- `tools/ctyun-shortcut-guard.service` - optional systemd user service for the
  shortcut guard.

## What This Repo Does Not Contain

The following files should not be committed or redistributed here:

- Official `.deb` packages.
- Generated `.rpm` packages.
- Extracted `data/`, `control/`, `opt/`, or `usr/` payloads.
- Vendor executables, shared libraries, icons, Qt resources, translations, or
  other bundled assets.

## Build The RPM

Install build tools:

```bash
sudo dnf install -y rpm-build python3 binutils tar
```

Place the official CTYun `.deb` in this directory, then run:

```bash
./build-fedora-rpm.sh ./CtyunClouddeskPublic-*.deb
```

If there is exactly one `.deb` in the repository directory, the argument can be
omitted:

```bash
./build-fedora-rpm.sh
```

The generated RPM will be written under:

```bash
rpmbuild/RPMS/x86_64/
```

Install it with:

```bash
sudo dnf install ./rpmbuild/RPMS/x86_64/ctyunclouddeskpublic-*.rpm
```

## Build Notes

- The script reads the package version from the Debian `control` metadata.
- The script repackages the vendor payload locally; the payload is never meant
  to be committed to this repository.
- Fedora's RPM RPATH check is disabled in the spec because the upstream binary
  payload contains vendor-provided RPATH/RUNPATH entries that cannot be rebuilt
  from source here.
- The build script applies a local compatibility patch to the extracted printer
  helper so its runtime dependency checks can use `dnf`/`yum` package names on
  Fedora. Set `CTYUN_SKIP_PAYLOAD_PATCHES=1` to skip that local patching step.
- Fedora's default repositories may not provide `p910nd`. USB printer forwarding
  may require a third-party repository or a local RPM for that package.

## KDE Shortcut Guard

On KDE Wayland, global shortcuts such as `Alt+Tab` are handled by KWin before a
normal application can receive them. The shortcut guard watches the active KDE
window and temporarily blocks KDE global shortcuts while the CTYun window is
focused. When focus moves away, it restores global shortcuts.

Install the KDE window helper:

```bash
sudo dnf install -y kdotool
```

Test manually:

```bash
./tools/ctyun-shortcut-guard.sh
```

If the CTYun window title or class differs on your system, inspect it with:

```bash
sleep 5; echo "name:"; kdotool getactivewindow getwindowname; echo "class:"; kdotool getactivewindow getwindowclassname
```

Then override the matchers, for example:

```bash
CTYUN_SHORTCUT_GUARD_TITLE_MATCH='天翼云电脑|云电脑' \
CTYUN_SHORTCUT_GUARD_CLASS_MATCH='^(CtyunClouddeskPublic|clouddesktop-qml)$' \
./tools/ctyun-shortcut-guard.sh
```

Install as a user service:

```bash
mkdir -p ~/.local/bin ~/.config/systemd/user
install -m 755 tools/ctyun-shortcut-guard.sh ~/.local/bin/ctyun-shortcut-guard
install -m 644 tools/ctyun-shortcut-guard.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now ctyun-shortcut-guard.service
```

Check status and logs:

```bash
systemctl --user status ctyun-shortcut-guard.service
journalctl --user -u ctyun-shortcut-guard.service -f
```

Disable and restore shortcuts:

```bash
systemctl --user disable --now ctyun-shortcut-guard.service
busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel blockGlobalShortcuts b false
```

## Disclaimer

This is an unofficial community helper. It is not affiliated with, endorsed by,
or supported by CTYun, China Telecom, or any related vendor. Use it only with a
client package you are allowed to download and install.

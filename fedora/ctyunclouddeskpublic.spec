%global app_id CtyunClouddeskPublic
%global service_name ark-update-CtyunClouddeskPublic.service
%global daemon_service clouddesktop-daemon.service
%global debug_package %{nil}
%global __brp_check_rpaths %{nil}
%{!?pkg_version:%global pkg_version 4.0.1.958}
%{!?pkg_release:%global pkg_release 1}
%{!?_unitdir:%global _unitdir /usr/lib/systemd/system}

Name:           ctyunclouddeskpublic
Version:        %{pkg_version}
Release:        %{pkg_release}%{?dist}
Summary:        CTYun cloud desktop client
License:        Proprietary
URL:            https://www.ctyun.cn/
Source0:        %{name}-%{version}-data.tar.gz
ExclusiveArch:  x86_64
AutoReqProv:    no

Requires:       alsa-lib
Requires:       dbus-libs
Requires:       desktop-file-utils
Requires:       dmidecode
Requires:       fontconfig
Requires:       freetype
Requires:       gdk-pixbuf2
Requires:       glib2
Requires:       gtk3
Requires:       initscripts-service
Requires:       libX11
Requires:       libXScrnSaver
Requires:       libXcomposite
Requires:       libXcursor
Requires:       libXdamage
Requires:       libXext
Requires:       libXfixes
Requires:       libXi
Requires:       libXinerama
Requires:       libXrandr
Requires:       libXrender
Requires:       libdrm
Requires:       libgudev
Requires:       libv4l
Requires:       libxcb
Requires:       libxkbcommon
Requires:       libxkbcommon-x11
Requires:       mesa-libEGL
Requires:       mesa-libGL
Requires:       net-tools
Requires:       nspr
Requires:       nss
Requires:       opus
Requires:       pixman
Requires:       pulseaudio-libs
Requires:       shadow-utils
Requires:       sqlite-libs
Requires:       systemd
Requires:       systemd-udev
Requires:       tar
Requires:       xcb-util-image
Requires:       xcb-util-keysyms
Requires:       xcb-util-renderutil
Requires:       xcb-util-wm
Requires:       zlib-ng-compat

%description
Binary CTYun cloud desktop client repackaged from the vendor Debian payload for
Fedora systems.

%prep
%setup -q -c -T

%build

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}
tar -xzf %{SOURCE0} -C %{buildroot}

for unit in %{service_name} %{daemon_service}; do
  src="%{buildroot}/lib/systemd/system/$unit"
  if [ -f "$src" ]; then
    install -D -m 0644 "$src" "%{buildroot}%{_unitdir}/$unit"
    rm -f "$src"
  fi
done
find "%{buildroot}/lib" -depth -type d -empty -delete 2>/dev/null || true

echo '%{_unitdir}/%{service_name}' > systemd.files
if [ -f "%{buildroot}%{_unitdir}/%{daemon_service}" ]; then
  install -d -m 1777 "%{buildroot}%{_sharedstatedir}/%{app_id}"
  echo '%{_unitdir}/%{daemon_service}' >> systemd.files
  echo '%%dir %%attr(1777,root,root) %{_sharedstatedir}/%{app_id}' >> systemd.files
fi

chmod 0755 "%{buildroot}/opt/ctg/%{app_id}/clouddesktop-qml" \
  "%{buildroot}/opt/ctg/%{app_id}/CtyunStart" \
  "%{buildroot}/usr/bin/ark-update-CtyunClouddeskPublic" \
  "%{buildroot}/usr/bin/ark-update-CtyunClouddeskPublicd"

%post
getent group dialout >/dev/null 2>&1 || groupadd -r dialout || :
printf 'SUBSYSTEM=="usb", MODE="0666", GROUP="dialout"\n' > /etc/udev/rules.d/99-clink.rules || :

for home in /home/*; do
  [ -d "${home}" ] || continue
  user="$(basename "${home}")"
  id -u "${user}" >/dev/null 2>&1 || continue
  usermod -a -G dialout "${user}" >/dev/null 2>&1 || :
done

mkdir -p /opt/ctg
{
  echo "[device]"
  if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "OS_NAME=${PRETTY_NAME:-Fedora Linux}"
    echo "OS_VERSION=${VERSION_ID:-unknown}"
  fi
  if command -v dmidecode >/dev/null 2>&1; then
    echo "DEVICE_BRAND=$(dmidecode -s system-manufacturer 2>/dev/null || true)"
    echo "DEVICE_MODEL=$(dmidecode -s system-product-name 2>/dev/null || true)"
    echo "DEVICE_UUID=$(dmidecode -s system-uuid 2>/dev/null || true)"
    echo "DEVICE_SN=$(dmidecode -s system-serial-number 2>/dev/null || true)"
  fi
} > /opt/ctg/deviceinfo.ini || :

udevadm control --reload-rules >/dev/null 2>&1 || :
update-desktop-database /usr/share/applications >/dev/null 2>&1 || :
systemctl daemon-reload >/dev/null 2>&1 || :
systemctl enable --now %{service_name} >/dev/null 2>&1 || :
if [ -f "%{_unitdir}/%{daemon_service}" ]; then
  systemctl enable --now %{daemon_service} >/dev/null 2>&1 || :
fi

%preun
if [ "$1" -eq 0 ]; then
  if [ -f "%{_unitdir}/%{daemon_service}" ]; then
    systemctl disable --now %{daemon_service} >/dev/null 2>&1 || :
  fi
  systemctl disable --now %{service_name} >/dev/null 2>&1 || :
fi

%postun
if [ "$1" -eq 0 ]; then
  rm -f /etc/udev/rules.d/99-clink.rules
  rm -f /opt/ctg/deviceinfo.ini
  rmdir /opt/ctg >/dev/null 2>&1 || :
fi
udevadm control --reload-rules >/dev/null 2>&1 || :
update-desktop-database /usr/share/applications >/dev/null 2>&1 || :
systemctl daemon-reload >/dev/null 2>&1 || :

%files -f systemd.files
%dir /opt/ctg
/opt/ctg/%{app_id}
/usr/bin/ark-update-CtyunClouddeskPublic
/usr/bin/ark-update-CtyunClouddeskPublicd
/usr/share/applications/%{app_id}.desktop
%ghost /etc/udev/rules.d/99-clink.rules

%changelog
* Sun Jul 26 2026 Robert Jones <builder@localhost> - 4.0.1.958-1
- Repackage vendor Debian binary payload for Fedora.

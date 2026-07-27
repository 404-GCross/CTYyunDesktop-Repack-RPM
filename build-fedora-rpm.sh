#!/usr/bin/env bash
set -euo pipefail

APP_ID="ctyunclouddeskpublic"

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TOPDIR="${ROOT_DIR}/rpmbuild"
SPEC_FILE="${ROOT_DIR}/fedora/${APP_ID}.spec"
WORKDIR=""

usage() {
  cat <<EOF
Usage: $0 [path/to/CtyunClouddeskPublic.deb]

Build a Fedora RPM from the official CTYun Debian package.

If no .deb path is provided, the script looks for exactly one *.deb in the
current repository directory.

Environment:
  CTYUN_SKIP_PAYLOAD_PATCHES=1  Do not patch extracted helper scripts
EOF
}

log() {
  printf '[ctyun-rpm] %s\n' "$*"
}

die() {
  printf '[ctyun-rpm][error] %s\n' "$*" >&2
  exit 1
}

need() {
  command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

cleanup() {
  if [ -n "${WORKDIR}" ] && [ -d "${WORKDIR}" ]; then
    rm -rf -- "${WORKDIR}"
  fi
}

find_deb() {
  if [ "$#" -gt 1 ]; then
    usage >&2
    exit 2
  fi

  if [ "$#" -eq 1 ]; then
    printf '%s\n' "$1"
    return
  fi

  local debs=()
  shopt -s nullglob
  debs=("${ROOT_DIR}"/*.deb)
  shopt -u nullglob

  if [ "${#debs[@]}" -eq 0 ]; then
    die "no .deb path provided and no *.deb found in ${ROOT_DIR}"
  fi
  if [ "${#debs[@]}" -gt 1 ]; then
    printf '[ctyun-rpm][error] multiple .deb files found; pass one explicitly:\n' >&2
    printf '  %s\n' "${debs[@]}" >&2
    exit 2
  fi

  printf '%s\n' "${debs[0]}"
}

read_control_field() {
  local file="$1"
  local field="$2"
  awk -F': ' -v field="${field}" '$1 == field { print $2; exit }' "${file}"
}

rpm_safe_release() {
  local deb_version="$1"
  local upstream="${deb_version%%-*}"

  if [ "${deb_version}" = "${upstream}" ]; then
    printf '1\n'
  else
    local deb_revision="${deb_version#${upstream}-}"
    deb_revision="${deb_revision//[^A-Za-z0-9._+]/.}"
    printf '1.deb%s\n' "${deb_revision}"
  fi
}

extract_deb() {
  local deb="$1"
  local ar_dir="${WORKDIR}/ar"
  local control_dir="${WORKDIR}/control"
  local data_dir="${WORKDIR}/data"

  mkdir -p "${ar_dir}" "${control_dir}" "${data_dir}"
  (cd "${ar_dir}" && ar x "${deb}")

  local control_tar data_tar
  control_tar="$(find "${ar_dir}" -maxdepth 1 -type f -name 'control.tar.*' | head -n 1)"
  data_tar="$(find "${ar_dir}" -maxdepth 1 -type f -name 'data.tar.*' | head -n 1)"

  [ -n "${control_tar}" ] || die "control.tar.* not found in ${deb}"
  [ -n "${data_tar}" ] || die "data.tar.* not found in ${deb}"

  tar -xf "${control_tar}" -C "${control_dir}"
  tar -xf "${data_tar}" -C "${data_dir}"

  printf '%s\n' "${control_dir}" "${data_dir}"
}

patch_printer_helper() {
  local data_dir="$1"
  local helper="${data_dir}/opt/ctg/CtyunClouddeskPublic/common/printerusb2net.sh"

  if [ "${CTYUN_SKIP_PAYLOAD_PATCHES:-0}" = "1" ]; then
    log "Skipping extracted helper script patches"
    return
  fi
  if [ ! -f "${helper}" ]; then
    return
  fi

  log "Patching printer helper for Fedora package-manager compatibility"
  python3 - "${helper}" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()

if "function detect_pkg_manager" in text:
    sys.exit(0)

text = text.replace(
    "iptables_conf=/etc/iptables/rules.v4\n",
    "iptables_conf=/etc/iptables/rules.v4\n"
    "if [ -f /etc/sysconfig/p910nd ] && [ ! -f \"${p910nd_conf}\" ]; then\n"
    "    p910nd_conf=/etc/sysconfig/p910nd\n"
    "fi\n"
    "if [ -f /etc/sysconfig/iptables ] && [ ! -f \"${iptables_conf}\" ]; then\n"
    "    iptables_conf=/etc/sysconfig/iptables\n"
    "fi\n",
    1,
)

helpers = r'''config_snmp=0
pkg_manager=""


function detect_pkg_manager {
    if [ -n "${pkg_manager}" ]; then
        return 0
    fi

    if command -v apt >/dev/null 2>&1; then
        pkg_manager=apt
    elif command -v dnf >/dev/null 2>&1; then
        pkg_manager=dnf
    elif command -v yum >/dev/null 2>&1; then
        pkg_manager=yum
    else
        echo "[$(date +'%Y-%m-%d %H:%M:%S')][ERROR] No supported package manager found." >> ${log_file}
        return 1
    fi
}


function map_package_name {
    detect_pkg_manager || return 1
    if [ "${pkg_manager}" = "apt" ]; then
        echo "$1"
        return 0
    fi

    case "$1" in
        udev) echo "systemd-udev" ;;
        snmpd) echo "net-snmp" ;;
        snmp) echo "net-snmp-utils" ;;
        iptables) echo "iptables-nft" ;;
        iptables-persistent) echo "iptables-services" ;;
        *) echo "$1" ;;
    esac
}


function package_installed {
    local package_name
    package_name=$(map_package_name "$1") || return 1

    case "${pkg_manager}" in
        apt)
            apt list --installed 2>/dev/null | grep -q "^${package_name}/"
            ;;
        dnf|yum)
            rpm -q "${package_name}" >/dev/null 2>&1
            ;;
        *)
            return 1
            ;;
    esac
}


function install_package {
    local package_name
    package_name=$(map_package_name "$1") || return 1

    case "${pkg_manager}" in
        apt)
            DEBIAN_FRONTEND=noninteractive apt install -y "${package_name}" >> ${log_file}
            ;;
        dnf|yum)
            "${pkg_manager}" install -y "${package_name}" >> ${log_file}
            ;;
        *)
            return 1
            ;;
    esac
}


function refresh_package_metadata {
    detect_pkg_manager || return 1
    case "${pkg_manager}" in
        apt)
            apt update -y >> ${log_file}
            ;;
        dnf)
            dnf makecache -y >> ${log_file}
            ;;
        yum)
            yum makecache -y >> ${log_file}
            ;;
    esac
}


function persist_iptables_rules {
    if [ -d /etc/iptables ]; then
        iptables-save > /etc/iptables/rules.v4
    elif [ -d /etc/sysconfig ]; then
        iptables-save > /etc/sysconfig/iptables
    else
        echo "[$(date +'%Y-%m-%d %H:%M:%S')][WARNING] No known iptables persistence path found." >> ${log_file}
    fi
}
'''
text = text.replace("config_snmp=0\n", helpers, 1)

start = text.find("function check_pkg_install {")
end_marker = "\n\n#param1: service name"
end = text.find(end_marker, start)
if start == -1 or end == -1:
    raise SystemExit("could not locate check_pkg_install function")

replacement = r'''function check_pkg_install {
    local install_name
    install_name=$(map_package_name "$1") || exit ${2}
    echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Start checking package ${1} (${install_name})..." >> ${log_file}
    if package_installed "$1"; then
        echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Package ${install_name} exist." >> ${log_file}
    else
        echo "[$(date +'%Y-%m-%d %H:%M:%S')][WARNING] Package ${install_name} not found." >> ${log_file}

        if [ "${pre_install_check}" -eq 0 ]; then
            echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Start updating package list..." >> ${log_file}
            refresh_package_metadata
            if [ $? -eq 0 ]; then
                echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Update success." >> ${log_file}
            else
                echo "[$(date +'%Y-%m-%d %H:%M:%S')][ERROR] Update failed." >> ${log_file}
                if [ ! "${2}" = "-1" ]; then
                    exit ${2}
                fi
            fi

            if [ "${pkg_manager}" = "apt" ] && apt list --installed 2>/dev/null | grep -q "libip4tc"; then
                echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Package libip4tcx exist." >> ${log_file}
            elif [ "${pkg_manager}" = "apt" ]; then
                echo "[$(date +'%Y-%m-%d %H:%M:%S')][WARNING] Package libip4tcx not found." >> ${log_file}
                echo "[$(date +'%Y-%m-%d %H:%M:%S')][WARNING] Start installing libip4tc0..." >> ${log_file}
                DEBIAN_FRONTEND=noninteractive apt install -y libip4tc0 >> ${log_file}
                if apt list --installed | grep -q "libip4tc0"; then
                    echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Install success." >> ${log_file}
                else
                    echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Install failed." >> ${log_file}
                    echo "[$(date +'%Y-%m-%d %H:%M:%S')][WARNING] Start installing libip4tc2..." >> ${log_file}
                    DEBIAN_FRONTEND=noninteractive apt install -y libip4tc2 >> ${log_file}
                    if apt list --installed | grep -q "libip4tc2"; then
                        echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Install success." >> ${log_file}
                    else
                        echo "[$(date +'%Y-%m-%d %H:%M:%S')][ERROR] Install failed." >> ${log_file}
                        exit ${2}
                    fi
                fi
            fi
            pre_install_check=1
        fi

        echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] Start installing package ${install_name}..." >> ${log_file}
        install_package "$1"
        if [ $? -eq 0 ]; then
            echo "[$(date +'%Y-%m-%d %H:%M:%S')][INFO] ${install_name} installed." >> ${log_file}
        else
            echo "[$(date +'%Y-%m-%d %H:%M:%S')][ERROR] Install ${install_name} failed." >> ${log_file}
            if [ ! "${2}" = "-1" ]; then
                exit ${2}
            fi
        fi
    fi
}
'''
text = text[:start] + replacement + text[end:]

text = text.replace("iptables-save > /etc/iptables/rules.v4  ", "persist_iptables_rules")
text = text.replace("iptables-save > /etc/iptables/rules.v4", "persist_iptables_rules")
text = text.replace(
    "check_pkg_install net-tools 4\n",
    "check_pkg_install net-tools 4\n"
    "if [ -f /etc/sysconfig/p910nd ] && [ ! -f \"${p910nd_conf}\" ]; then\n"
    "    p910nd_conf=/etc/sysconfig/p910nd\n"
    "fi\n"
    "if [ -f /etc/sysconfig/iptables ] && [ ! -f \"${iptables_conf}\" ]; then\n"
    "    iptables_conf=/etc/sysconfig/iptables\n"
    "fi\n",
    1,
)

path.write_text(text)
PY
}

validate_payload() {
  local data_dir="$1"

  [ -x "${data_dir}/opt/ctg/CtyunClouddeskPublic/clouddesktop-qml" ] || \
    die "main executable not found in Debian payload"
  [ -f "${data_dir}/usr/share/applications/CtyunClouddeskPublic.desktop" ] || \
    die "desktop file not found in Debian payload"
}

main() {
  if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    usage
    exit 0
  fi

  need ar
  need find
  need python3
  need rpmbuild
  need tar

  [ -f "${SPEC_FILE}" ] || die "spec file not found: ${SPEC_FILE}"

  local deb
  deb="$(find_deb "$@")"
  deb="$(readlink -f "${deb}")"
  [ -f "${deb}" ] || die "deb file not found: ${deb}"

  WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/ctyun-rpm.XXXXXX")"
  trap cleanup EXIT

  log "Extracting ${deb}"
  local extracted control_dir data_dir
  extracted="$(extract_deb "${deb}")"
  control_dir="$(printf '%s\n' "${extracted}" | sed -n '1p')"
  data_dir="$(printf '%s\n' "${extracted}" | sed -n '2p')"

  local control_file="${control_dir}/control"
  [ -f "${control_file}" ] || die "Debian control file not found"

  local package deb_version arch rpm_version rpm_release
  package="$(read_control_field "${control_file}" Package)"
  deb_version="$(read_control_field "${control_file}" Version)"
  arch="$(read_control_field "${control_file}" Architecture)"

  [ -n "${deb_version}" ] || die "Version field missing from Debian control file"
  rpm_version="${deb_version%%-*}"
  rpm_release="$(rpm_safe_release "${deb_version}")"

  if [ -n "${package}" ] && [ "${package}" != "${APP_ID}" ]; then
    log "Warning: Debian package is ${package}, RPM name remains ${APP_ID}"
  fi
  if [ "${arch}" != "amd64" ]; then
    log "Warning: Debian architecture is ${arch}; RPM spec is x86_64 only"
  fi

  validate_payload "${data_dir}"
  patch_printer_helper "${data_dir}"

  mkdir -p "${TOPDIR}"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
  local source_archive="${TOPDIR}/SOURCES/${APP_ID}-${rpm_version}-data.tar.gz"

  log "Creating RPM source archive ${source_archive}"
  tar -C "${data_dir}" -czf "${source_archive}" .

  log "Building RPM version=${rpm_version} release=${rpm_release}"
  rpmbuild -bb "${SPEC_FILE}" \
    --define "_topdir ${TOPDIR}" \
    --define "_sourcedir ${TOPDIR}/SOURCES" \
    --define "pkg_version ${rpm_version}" \
    --define "pkg_release ${rpm_release}"

  find "${TOPDIR}/RPMS" -type f -name "${APP_ID}-${rpm_version}-${rpm_release}"'*.rpm' -print
}

main "$@"

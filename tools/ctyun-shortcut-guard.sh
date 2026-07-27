#!/usr/bin/env bash
set -euo pipefail

# Match the visible window title loosely, but match the KDE window class tightly.
# Avoid broad strings like "CTYun" because terminals/editors opened in this repo
# may include CTYunDesktrop-fedora in their title and would be false positives.
MATCH_TITLE_REGEX="${CTYUN_SHORTCUT_GUARD_TITLE_MATCH:-天翼云电脑}"
MATCH_CLASS_REGEX="${CTYUN_SHORTCUT_GUARD_CLASS_MATCH:-^(CtyunClouddeskPublic|clouddesktop-qml)$}"
INTERVAL="${CTYUN_SHORTCUT_GUARD_INTERVAL:-0.5}"
DEBUG="${CTYUN_SHORTCUT_GUARD_DEBUG:-0}"
STATE="unknown"
LAST_WINDOW=""

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "missing command: $1" >&2
    exit 1
  }
}

set_blocked() {
  local enabled="$1"
  busctl --user call \
    org.kde.kglobalaccel \
    /kglobalaccel \
    org.kde.KGlobalAccel \
    blockGlobalShortcuts \
    b "${enabled}" >/dev/null
}

restore() {
  set_blocked false || true
}

active_window_info() {
  local name class
  name="$(kdotool getactivewindow getwindowname 2>/dev/null || true)"
  class="$(kdotool getactivewindow getwindowclassname 2>/dev/null || true)"
  printf '%s\t%s\n' "${name}" "${class}"
}

is_ctyun_window() {
  local name="$1"
  local class="$2"

  printf '%s\n' "${name}" | grep -Eiq "${MATCH_TITLE_REGEX}" && return 0
  printf '%s\n' "${class}" | grep -Eiq "${MATCH_CLASS_REGEX}" && return 0
  return 1
}

need busctl
need kdotool

trap restore EXIT INT TERM

while true; do
  IFS=$'\t' read -r window_name window_class < <(active_window_info)

  if [ "${DEBUG}" = "1" ]; then
    current_window="${window_name}|${window_class}"
    if [ "${current_window}" != "${LAST_WINDOW}" ]; then
      echo "active window: name='${window_name}' class='${window_class}'"
      LAST_WINDOW="${current_window}"
    fi
  fi

  if is_ctyun_window "${window_name}" "${window_class}"; then
    if [ "${STATE}" != "blocked" ]; then
      set_blocked true
      STATE="blocked"
      echo "KDE global shortcuts blocked for CTYun window"
    fi
  else
    if [ "${STATE}" != "unblocked" ]; then
      set_blocked false
      STATE="unblocked"
      echo "KDE global shortcuts restored"
    fi
  fi

  sleep "${INTERVAL}"
done

#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

CRON_FILE="/etc/cron.d/fragment-ads-feed-update"
CRON_DIR="/etc/cron.d"
LEGACY_TIMER="fragment-ads-feed-update.timer"
UPDATER="/usr/local/sbin/fragment-ads-update-feed"
TEMP_FILE=""

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

cleanup() {
    [[ -z "${TEMP_FILE}" || ! -e "${TEMP_FILE}" ]] || rm -f -- "${TEMP_FILE}"
}
trap cleanup EXIT

[[ "${EUID}" -eq 0 ]] || die "Run this utility as root (sudo)."
[[ -x "${UPDATER}" ]] || die "Run install.sh before scheduling the feed updater."
[[ -d /run/systemd/system ]] || die "A running systemd installation is required."
command -v systemctl >/dev/null || die "systemctl is required."

if systemctl cat "${LEGACY_TIMER}" >/dev/null 2>&1; then
    systemctl disable --now "${LEGACY_TIMER}" \
        || die "Could not disable the legacy feed timer."
    if systemctl is-active --quiet "${LEGACY_TIMER}"; then
        die "The legacy feed timer is still active; refusing to add a cron schedule."
    fi
fi

if ! command -v cron >/dev/null || ! command -v crontab >/dev/null; then
    command -v apt-get >/dev/null || die "apt-get is required to install cron."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update || die "Could not update Ubuntu package indexes for cron."
    apt-get install -y --no-install-recommends cron \
        || die "Could not install the cron scheduler."
fi

command -v cron >/dev/null || die "The cron daemon executable is missing."
command -v crontab >/dev/null || die "The crontab utility is missing."
systemctl enable --now cron || die "Could not enable and start cron."
systemctl is-active --quiet cron || die "The cron service is not active."

install -d -o root -g root -m 0755 "${CRON_DIR}"
TEMP_FILE="$(mktemp "${CRON_DIR}/.fragment-ads-feed-update.XXXXXX")"
cat >"${TEMP_FILE}" <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
*/2 * * * * root /usr/local/sbin/fragment-ads-update-feed >>/var/log/fragment-ads-feed-update.log 2>&1
EOF
chown root:root "${TEMP_FILE}"
chmod 0644 "${TEMP_FILE}"
mv -f -- "${TEMP_FILE}" "${CRON_FILE}"
TEMP_FILE=""

if systemctl cat "${LEGACY_TIMER}" >/dev/null 2>&1; then
    systemctl daemon-reload || die "Could not reload systemd after disabling the legacy feed timer."
fi
if systemctl is-active --quiet "${LEGACY_TIMER}"; then
    die "The legacy feed timer became active; cron is installed but scheduling is not verified."
fi

printf 'Cron is active; the only scheduled feed command is fragment-ads-update-feed every two minutes.\n'
printf 'Run an immediate manual update with: sudo fragment-ads-update-feed\n'

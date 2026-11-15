#!/usr/bin/env bash
#
# Weekly security self-check for Omarchy.
#
#   - Weekly scan: rkhunter, arch-audit, pacman file integrity (pacman -Qkk)
#   - Linux Audit rule that logs every program opening a keyboard/mouse
#     device (/dev/input/*, /dev/uinput), reviewed by the weekly scan
#   - rkhunter whitelist for the known false positives on Arch
#   - Report in /var/log/security-weekly.log and a desktop notification
#
# The lists of expected findings (PACMAN_EXPECTED, INPUT_EXPECTED) live at the
# top of the installed checker. Edit them there when a legitimate entry is
# flagged.
#
# Usage: sudo bash weekly_check.sh

set -Eeuo pipefail

readonly CHECKER="/usr/local/bin/security-weekly"
readonly SERVICE="/etc/systemd/system/security-weekly.service"
readonly TIMER="/etc/systemd/system/security-weekly.timer"
readonly RKHUNTER_LOCAL="/etc/rkhunter.conf.local"
readonly AUDIT_RULES="/etc/audit/rules.d/20-input-devices.rules"
readonly TIMESTAMP="$(date +%Y%m%d-%H%M%S)"

if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run with sudo."
    exit 1
fi


# --------------------------------------------------
# 1. Install packages
# --------------------------------------------------

echo "[1/6] Installing packages..."

pacman -S --needed --noconfirm rkhunter arch-audit audit libnotify

for cmd in rkhunter arch-audit auditctl augenrules ausearch notify-send runuser; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Missing required command: $cmd"
        exit 1
    fi
done


# --------------------------------------------------
# 2. Weekly checker
# --------------------------------------------------

echo "[2/6] Installing $CHECKER..."

install -m 755 /dev/stdin "$CHECKER" <<'CHECKER_EOF'
#!/bin/bash
# Weekly security self-check: rkhunter, arch-audit, pacman file integrity, and
# which programs opened keyboard/mouse devices. Writes a report to
# /var/log/security-weekly.log and sends a desktop notification with the result.
set -u
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin

REPORT=/var/log/security-weekly.log

# pacman -Qkk warnings that are expected on this machine (exact lines).
# Anything else, including a checksum mismatch on these same files, is reported.
PACMAN_EXPECTED=(
  'warning: 1password: /opt/1Password/1Password-BrowserSupport (GID mismatch)'
  'warning: 1password: /opt/1Password/1Password-BrowserSupport (Permissions mismatch)'
  'warning: 1password: /usr/share/polkit-1/actions/com.1password.1Password.policy (Size mismatch)'
  'warning: 1password: /usr/share/polkit-1/actions/com.1password.1Password.policy (SHA256 checksum mismatch)'
  'warning: 1password-cli: /usr/bin/op (GID mismatch)'
  'warning: 1password-cli: /usr/bin/op (Permissions mismatch)'
  'warning: filesystem: /root (Permissions mismatch)'
  'warning: intel-ucode: /boot/intel-ucode.img (Permissions mismatch)'
  'warning: libutempter: /usr/lib/utempter/utempter (Permissions mismatch)'
  'warning: rkhunter: /var/lib/rkhunter/db/mirrors.dat (SHA256 checksum mismatch)'
  'warning: passim: /var/lib/passim (GID mismatch)'
  'warning: passim: /var/lib/passim/data (UID mismatch)'
  'warning: passim: /var/lib/passim/data (GID mismatch)'
)

# Programs expected to open /dev/input/* or /dev/uinput (audit key: input_access).
INPUT_EXPECTED=(
  /usr/lib/systemd/systemd
  /usr/lib/systemd/systemd-logind
  /usr/lib/systemd/systemd-udevd
  /usr/bin/udevadm
  /usr/bin/Hyprland
  /usr/bin/thermald
  /usr/lib/upowerd
  /usr/bin/auditctl   # loading the audit rule itself is logged under the same key
)

rootkit=$(rkhunter --check --sk --nocolors --rwo 2>/dev/null)

vulnerable=$(arch-audit -u 2>/dev/null)

integrity=$(pacman -Qkk 2>&1 \
  | grep -E '^warning' \
  | grep -vE '/etc/|Modification time' \
  | grep -vxFf <(printf '%s\n' "${PACMAN_EXPECTED[@]}"))

input=$(ausearch -k input_access -ts week-ago --raw 2>/dev/null \
  | grep -o 'exe="[^"]*"' \
  | sort | uniq -c | sort -rn \
  | grep -vFf <(printf 'exe="%s"\n' "${INPUT_EXPECTED[@]}"))

count() { [ -n "$1" ] && printf '%s\n' "$1" | grep -c . || echo 0; }
n_rootkit=$(count "$rootkit")
n_vulnerable=$(count "$vulnerable")
n_integrity=$(count "$integrity")
n_input=$(count "$input")

umask 027
{
  echo "Security self-check: $(date '+%F %T')"
  echo
  echo "== rkhunter warnings ($n_rootkit lines)"
  echo "${rootkit:-none}"
  echo
  echo "== Unexpected changes to packaged files ($n_integrity)"
  echo "${integrity:-none}"
  echo
  echo "== Unexpected programs opening input devices, last 7 days ($n_input)"
  echo "${input:-none}"
  echo
  echo "== Packages with a security fix available ($n_vulnerable)"
  echo "${vulnerable:-none}"
} > "$REPORT"
chgrp wheel "$REPORT" 2>/dev/null

# Print the report so it also lands in the journal.
cat "$REPORT"

# Desktop notification. Findings are critical; pending updates alone are normal.
if [ $((n_rootkit + n_integrity + n_input)) -gt 0 ]; then
  urgency=critical
  title="Security check: needs a look"
  body="rkhunter: $n_rootkit, changed files: $n_integrity, input-device access: $n_input. See $REPORT"
elif [ "$n_vulnerable" -gt 0 ]; then
  urgency=normal
  title="Security check: updates available"
  body="$n_vulnerable package(s) have a security fix available. See $REPORT"
else
  urgency=low
  title="Security check: clean"
  body="No findings this week."
fi

# The timer can fire before anyone has logged in; wait up to 10 minutes for a session.
for _ in $(seq 60); do
  compgen -G '/run/user/[1-9][0-9][0-9][0-9]*/bus' > /dev/null && break
  sleep 10
done
sleep 20

for bus in /run/user/[1-9][0-9][0-9][0-9]*/bus; do
  [ -S "$bus" ] || continue
  uid=${bus#/run/user/}; uid=${uid%/bus}
  user=$(id -nu "$uid" 2>/dev/null) || continue
  runuser -u "$user" -- env DBUS_SESSION_BUS_ADDRESS="unix:path=$bus" \
    notify-send -u "$urgency" -a "Security check" "$title" "$body" || true
done

exit 0
CHECKER_EOF


# --------------------------------------------------
# 3. rkhunter whitelist
# --------------------------------------------------

echo "[3/6] Writing $RKHUNTER_LOCAL..."

if [[ -e "$RKHUNTER_LOCAL" ]]; then
    cp -a "$RKHUNTER_LOCAL" "$RKHUNTER_LOCAL.backup-$TIMESTAMP"
fi

install -m 600 /dev/stdin "$RKHUNTER_LOCAL" <<'RKHUNTER_EOF'
# Local overrides, read after /etc/rkhunter.conf.

# These ship as shell scripts in the official Arch packages (grep, glibc).
SCRIPTWHITELIST=/usr/bin/egrep
SCRIPTWHITELIST=/usr/bin/fgrep
SCRIPTWHITELIST=/usr/bin/ldd

# Match the SSH configuration (PermitRootLogin no).
ALLOW_SSH_ROOT_USER=no
RKHUNTER_EOF

rkhunter --config-check 2>/dev/null
echo "rkhunter configuration is valid."


# --------------------------------------------------
# 4. Audit rule for input devices
# --------------------------------------------------

echo "[4/6] Installing $AUDIT_RULES..."

install -m 640 /dev/stdin "$AUDIT_RULES" <<'RULES_EOF'
# Log every program that opens a keyboard/mouse event device or creates a
# virtual input device. Reviewed weekly by /usr/local/bin/security-weekly.
-w /dev/input/ -p r -k input_access
-w /dev/uinput -p rwa -k input_access
RULES_EOF

# Reloading on a running system fails with "Rule exists" unless the loaded
# rules are cleared first.
if ! augenrules --load >/dev/null 2>&1; then
    auditctl -D >/dev/null 2>&1 || true
    augenrules --load >/dev/null 2>&1 || true
fi

if auditctl -l | grep -q input_access; then
    echo "Audit rule is active."
else
    echo "WARNING: audit rule is not active yet. It will load at the next boot."
fi


# --------------------------------------------------
# 5. systemd service and timer
# --------------------------------------------------

echo "[5/6] Installing the weekly timer..."

install -m 644 /dev/stdin "$SERVICE" <<'UNIT_EOF'
[Unit]
Description=Weekly security self-check (rkhunter, arch-audit, pacman -Qkk, input-device access)
[Service]
Type=oneshot
ExecStart=/usr/local/bin/security-weekly
UNIT_EOF

install -m 644 /dev/stdin "$TIMER" <<'UNIT_EOF'
[Unit]
Description=Run weekly security self-check
[Timer]
OnCalendar=weekly
Persistent=true
[Install]
WantedBy=timers.target
UNIT_EOF

systemctl daemon-reload
systemctl enable --now security-weekly.timer >/dev/null


# --------------------------------------------------
# 6. Summary
# --------------------------------------------------

echo "[6/6] Done."
echo
systemctl list-timers security-weekly.timer --no-pager | head -2
echo
echo "Run it now:   sudo systemctl start security-weekly.service"
echo "Read report:  cat /var/log/security-weekly.log"

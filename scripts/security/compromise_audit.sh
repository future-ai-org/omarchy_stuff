#!/bin/bash
# Read-only root audit for indicators of compromise on an Omarchy/Arch box. Changes nothing.
# Usage: sudo bash compromise_audit.sh 2>&1 | tee ~/compromise-audit-$(date +%F).txt
set -u
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
h(){ printf '\n\e[1m== %s ==\e[0m\n' "$*"; }

h "failed logins (btmp)"; lastb -n 30 2>/dev/null || echo "none"
h "sudoers.d"; ls -la /etc/sudoers.d; cat /etc/sudoers.d/* 2>/dev/null; visudo -c
h "polkit rules"; ls -la /etc/polkit-1/rules.d; cat /etc/polkit-1/rules.d/*.rules 2>/dev/null
h "root dotfiles / ssh / cron"; ls -la /root; cat /root/.bashrc /root/.profile 2>/dev/null | grep -vE '^\s*(#|$)'; ls -la /root/.ssh 2>/dev/null; cat /root/.ssh/authorized_keys 2>/dev/null
h "ufw"; ufw status verbose
h "nft ruleset summary"; nft list ruleset 2>/dev/null | grep -cE '^\s+' ; nft list ruleset 2>/dev/null | grep -E 'chain|policy' | head -30
h "apparmor"; aa-status --json >/dev/null 2>&1 && aa-status | head -12
h "auditd status and rules"; auditctl -s; auditctl -l | head -40
h "audit log size (aureport is skipped: it crawls on multi-hundred-MB logs)"; du -sh /var/log/audit; ls -la /var/log/audit | head -5
h "journal: sudo/su/polkit auth (7d)"; journalctl -q --since '7 days ago' -g 'authentication failure|FAILED|Invalid user|Accepted|COMMAND=' --no-pager | tail -40
h "journal: kernel warnings, module/sig issues"; journalctl -k -b --no-pager -p warning | grep -iE 'taint|module|signature|lockdown|oops|segfault' | head -20
h "package integrity (full, root sees everything)"; pacman -Qkk 2>&1 | grep -E '^warning' | grep -vE '(/etc/|backup file|Modification time)' | grep -vE '^warning: (1password|1password-cli|libutempter|nvidia|linux)' 
h "files with no owner"; find / -xdev \( -nouser -o -nogroup \) -not -path '/proc/*' 2>/dev/null | head
h "setuid/setgid not owned by a package"; for f in $(find / -xdev -type f \( -perm -4000 -o -perm -2000 \) 2>/dev/null); do pacman -Qo "$f" >/dev/null 2>&1 || echo "UNOWNED: $f"; done
h "world-writable files outside tmp"; find / -xdev -type f -perm -0002 2>/dev/null | grep -vE '^/(proc|sys|dev|tmp|run)' | head
h "systemd units not from packages"; for u in /etc/systemd/system/*.service /etc/systemd/system/*.timer; do [ -f "$u" ] && { pacman -Qo "$u" >/dev/null 2>&1 || echo "custom: $u"; }; done
h "recently changed files in /etc, /usr/local, /opt (14d)"; find /etc /usr/local /opt -xdev -type f -mtime -14 2>/dev/null | grep -vE '/etc/(ld.so.cache|mtab|resolv.conf|machine-id|pacman.d/gnupg|ssl/certs|ca-certificates)' | head -60
h "kernel modules not from installed packages"; for m in $(lsmod | awk 'NR>1{print $1}'); do f=$(modinfo -n "$m" 2>/dev/null); [ -n "$f" ] && { pacman -Qo "$f" >/dev/null 2>&1 || echo "unpackaged: $m $f"; }; done
h "rkhunter"; if command -v rkhunter >/dev/null; then rkhunter --update --nocolors >/dev/null 2>&1; rkhunter --check --sk --nocolors --rwo 2>&1 | tail -40; else echo "not installed (pacman -S rkhunter)"; fi
h "secure boot / lockdown"; bootctl status 2>/dev/null | grep -iE 'secure boot|tpm'; cat /sys/kernel/security/lockdown
h "done"

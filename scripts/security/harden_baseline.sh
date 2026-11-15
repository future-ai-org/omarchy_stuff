#!/bin/bash
# Idempotent hardening pass for an Omarchy/Arch desktop. Each block says what it does; comment out any you do not want.
# Usage: sudo bash harden_baseline.sh
set -eu
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
h(){ printf '\n\e[1m== %s ==\e[0m\n' "$*"; }

h "1. Kernel/network sysctl hardening (writes /etc/sysctl.d/99-security-hardening.conf)"
cat > /etc/sysctl.d/99-security-hardening.conf <<'SYS'
# Kernel
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.kexec_load_disabled = 1
kernel.sysrq = 0
kernel.perf_event_paranoid = 3
kernel.unprivileged_bpf_disabled = 1
kernel.yama.ptrace_scope = 1
net.core.bpf_jit_harden = 2
dev.tty.ldisc_autoload = 0
vm.unprivileged_userfaultfd = 0
fs.suid_dumpable = 0
fs.protected_fifos = 2
fs.protected_regular = 2
fs.protected_symlinks = 1
fs.protected_hardlinks = 1
# Network (IPv4 only; add the net.ipv6.conf.* equivalents if IPv6 is enabled)
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.default.secure_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.icmp_ignore_bogus_error_responses = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_rfc1337 = 1
net.ipv4.tcp_timestamps = 0
SYS
sysctl -q --system >/dev/null && echo "applied"

h "2. Blacklist rarely-used, attack-surface kernel modules (uncommon filesystems/protocols, firewire, thunderbolt stays)"
cat > /etc/modprobe.d/99-security-blacklist.conf <<'MOD'
# Network protocols almost never needed on a laptop
install dccp /bin/false
install sctp /bin/false
install rds /bin/false
install tipc /bin/false
install n-hdlc /bin/false
install ax25 /bin/false
install netrom /bin/false
install x25 /bin/false
install rose /bin/false
install decnet /bin/false
install econet /bin/false
install af_802154 /bin/false
install ipx /bin/false
install appletalk /bin/false
install psnap /bin/false
install p8023 /bin/false
install p8022 /bin/false
install can /bin/false
install atm /bin/false
# Filesystems you are unlikely to mount (remove a line if you need it)
install cramfs /bin/false
install freevxfs /bin/false
install jffs2 /bin/false
install hfs /bin/false
install hfsplus /bin/false
install squashfs /bin/false
install udf /bin/false
# DMA-capable legacy bus
install firewire-core /bin/false
MOD
echo "written (takes effect on next module load; no reboot needed for unloaded modules)"

h "3. Tighter login lockout: 5 failures, 10 min lock"
sed -i -E 's/^#?\s*deny\s*=.*/deny = 5/; s/^#?\s*unlock_time\s*=.*/unlock_time = 600/; s/^#?\s*fail_interval\s*=.*/fail_interval = 900/' /etc/security/faillock.conf
grep -qE '^deny' /etc/security/faillock.conf || echo 'deny = 5' >> /etc/security/faillock.conf
grep -qE '^unlock_time' /etc/security/faillock.conf || echo 'unlock_time = 600' >> /etc/security/faillock.conf
grep -E '^(deny|unlock_time|fail_interval)' /etc/security/faillock.conf

h "4. sudo: shorter cached-credential window, log every command (zz- prefix so it sorts after Omarchy drop-ins)"
cat > /etc/sudoers.d/zz-hardening <<'SUDO'
Defaults timestamp_timeout=5
Defaults passwd_tries=3
Defaults use_pty
Defaults logfile="/var/log/sudo.log"
Defaults log_input, log_output
Defaults iolog_dir="/var/log/sudo-io"
SUDO
chmod 0440 /etc/sudoers.d/zz-hardening
visudo -cf /etc/sudoers.d/zz-hardening

h "5. Core dumps off (they can leak secrets from crashed browsers/agents)"
mkdir -p /etc/systemd/coredump.conf.d
printf '[Coredump]\nStorage=none\nProcessSizeMax=0\n' > /etc/systemd/coredump.conf.d/99-disable.conf
mkdir -p /etc/security/limits.d; printf '* hard core 0\n' > /etc/security/limits.d/99-no-core.conf
systemctl daemon-reload; echo "done"

h "6. Lock down permissions on sensitive files"
chmod 700 /root /boot 2>/dev/null || true
chmod 600 /etc/ssh/sshd_config 2>/dev/null || true
chmod 750 /etc/sudoers.d; chmod 640 /etc/audit/rules.d/*.rules 2>/dev/null || true
chmod 640 /var/log/btmp /var/log/wtmp 2>/dev/null || true
echo "done"

h "7. rkhunter: install if missing, then store a clean baseline for future comparisons"
pacman -Q rkhunter >/dev/null 2>&1 || pacman -S --noconfirm --needed rkhunter
rkhunter --update --nocolors >/dev/null 2>&1 || true
rkhunter --propupd --nocolors >/dev/null && echo "baseline stored; run 'sudo rkhunter --check --sk' weekly"

h "8. Weekly automated integrity + CVE + input-device check (systemd timer, report in /var/log/security-weekly.log)"
bash "$(dirname "$(readlink -f "$0")")/weekly_check.sh"

h "9. Firewall: confirm default deny inbound, enable logging (ufw re-applies its own sysctl file on enable, so align log_martians there too)"
sed -i -E "s#^(net/ipv4/conf/(all|default)/log_martians)=0#\1=1#" /etc/ufw/sysctl.conf; ufw --force enable >/dev/null; ufw default deny incoming >/dev/null; ufw default allow outgoing >/dev/null; ufw logging low >/dev/null; ufw status verbose | head -6

h "10. System update (Omarchy may refuse direct pacman; if so run: sudo env OMARCHY_ALLOW_DIRECT_PACMAN=1 pacman -Syu)"
pacman -Syu --noconfirm

h "DONE. Reboot to pick up the kernel update and the sysrq/kexec settings cleanly."

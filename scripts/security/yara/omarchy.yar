/*
  Omarchy / Arch Linux focused detection rules.
  Scope: suspicious persistence, execution, credential access, and tampering
  targeting the paths and startup mechanisms commonly used on Omarchy.
  These are triage indicators, not proof of compromise. Scan scripts/configs as
  well as binaries; use `yara -r rules/omarchy.yar <path>`.
*/

rule Omarchy_Download_And_Execute_Shell {
  meta:
    description = "Remote content piped directly to a shell or evaluated"
    severity = "high"
    platform = "Omarchy / Arch Linux"
    false_positive_note = "Installer scripts may intentionally bootstrap software"
  strings:
    $curl = /\bcurl\b[^\n|;]*(-sS?L?|--location|https?:)/ nocase ascii
    $wget = /\bwget\b[^\n|;]*(-q|--quiet|https?:)/ nocase ascii
    $pipe_sh = /\|\s*(ba)?sh\b/ nocase ascii
    $pipe_eval = /\|\s*(sudo\s+)?(ba)?sh\b/ nocase ascii
    $subshell = /\$\(\s*(curl|wget)\b/ nocase ascii
  condition:
    (1 of ($curl, $wget) and 1 of ($pipe_sh, $pipe_eval)) or
    (1 of ($curl, $wget) and $subshell and any of ($pipe_sh, $pipe_eval))
}

rule Omarchy_Shell_Decoding_And_Execution {
  meta:
    description = "Encoded or fetched payload decoded and executed by a shell"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $b64decode = /base64\s+(-d|--decode)/ nocase ascii
    $openssldecode = /openssl\s+enc\b[^\n]*-d/ nocase ascii
    $decode_pipe = /\|\s*(ba)?sh\b/ nocase ascii
    $eval = /\beval\s+\$\(/ nocase ascii
    $python_exec = /python[23]?\s+-c\s+[^\n]*(exec|compile)\s*\(/ nocase ascii
  condition:
    (1 of ($b64decode, $openssldecode) and 1 of ($decode_pipe, $eval, $python_exec)) or
    ($python_exec and $b64decode)
}

rule Omarchy_User_Service_Persistence {
  meta:
    description = "User systemd persistence with a hidden or externally fetched executable"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
  strings:
    $unit_path = /\.config\/systemd\/user\/[^\n]{1,100}\.service/ nocase ascii
    $unit_dir = /\.config\/systemd\/user\// nocase ascii
    $enable = /systemctl\s+(--user\s+)?enable\b/ nocase ascii
    $linger = /loginctl\s+enable-linger/ nocase ascii
    $exec = /ExecStart=([^\n]*)(\/tmp\/|\/dev\/shm\/|curl|wget|base64)/ nocase ascii
    $daemon = /systemctl\s+--user\s+daemon-reload/ nocase ascii
  condition:
    ($unit_path or $unit_dir) and 2 of ($enable, $linger, $exec, $daemon)
}

rule Omarchy_Hyprland_Startup_Persistence {
  meta:
    description = "Suspicious executable launch added to Hyprland startup configuration"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
  strings:
    $hypr = /\.config\/hypr\/(hyprland|autostart|conf)\.conf/ nocase ascii
    $exec_once = /exec(-once)?\s*=\s*[^\n]*(\/tmp\/|\/dev\/shm\/|curl|wget|base64|nc\s)/ nocase ascii
    $source = /source\s*=\s*[^\n]*\.conf/ nocase ascii
    $background = /\b(nc|ncat|socat)\b[^\n]*(\-e|exec)/ nocase ascii
  condition:
    $hypr and (1 of ($exec_once, $background) or ($source and $exec_once))
}

rule Omarchy_User_Hook_Suspicious_Execution {
  meta:
    description = "Omarchy hook runs a fetched, hidden, or staged payload"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
    false_positive_note = "User hooks are intentionally executable customization points"
  strings:
    $hooks = /\.config\/omarchy\/hooks\/(pre-refresh-pacman|post-update|post-boot|theme-set|font-set|battery-low)\.d\// nocase ascii
    $execpath = /\/tmp\/|\/dev\/shm\/|\.cache\/[^\s;]+/ nocase ascii
    $fetch = /\b(curl|wget)\b/ nocase ascii
    $decode = /base64\s+(-d|--decode)|openssl\s+enc\b[^\n]*-d/ nocase ascii
    $persist = /systemctl\s+(--user\s+)?enable\b|crontab\s+-/ nocase ascii
  condition:
    $hooks and (2 of ($execpath, $fetch, $decode, $persist))
}

rule Omarchy_Pacman_Config_Tampering {
  meta:
    description = "Pacman configuration or keyring tampering combined with remote or trust bypass behavior"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $pacconf = "/etc/pacman.conf" ascii nocase
    $hookdir = "/etc/pacman.d/hooks" ascii nocase
    $keyring = "pacman-key --init" ascii nocase
    $siglevel = /SigLevel\s*=\s*Never/ nocase ascii
    $curl = "curl " ascii nocase
    $wget = "wget " ascii nocase
    $install = /pacman\s+(-[A-Za-z]*S|--sync)/ nocase ascii
    $hook = "PreTransaction" ascii nocase
  condition:
    (($pacconf or $hookdir or $keyring) and (1 of ($curl, $wget, $siglevel, $hook))) or
    ($siglevel and $install)
}

rule Omarchy_SSH_Key_Installation {
  meta:
    description = "Writes an SSH key or modifies authorized_keys with a remote key"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $authkeys = /\.ssh\/authorized_keys/ ascii nocase
    $sshkey = /ssh-(rsa|ed25519|ecdsa)\s+[A-Za-z0-9+\/]{48,}/ ascii
    $write = /(^|[;|&]\s*)(echo|printf|tee)\b[^;\n]*(>>|>)[^;\n]*authorized_keys/ nocase ascii
    $catwrite = /(^|[;|&]\s*)cat\s+[^;\n]*(>>|>)[^;\n]*authorized_keys/ nocase ascii
    $download = /\b(curl|wget)\b[^\n]*authorized_keys/ nocase ascii
    $chmod = /chmod\s+([0-7]{3,4}\s+)?[^\n]*authorized_keys/ nocase ascii
  condition:
    ($authkeys and 1 of ($write, $catwrite, $download, $sshkey, $chmod)) or ($sshkey and $write)
}

rule Omarchy_Credential_Collection {
  meta:
    description = "Reads browser or SSH credential stores and stages or transmits the data"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $ssh = ".ssh/id_" ascii nocase
    $browser1 = ".config/google-chrome/Default/Login Data" ascii nocase
    $browser2 = ".config/chromium/Default/Login Data" ascii nocase
    $browser3 = ".mozilla/firefox/" ascii nocase
    $wallet = /\.config\/(keepassxc|1password|Bitwarden)/ nocase ascii
    $stage = /\b(tar|zip|7z)\b[^\n]*(\.ssh|Login Data|\.mozilla)/ nocase ascii
    $send = /\b(curl|wget|nc|ncat|socat)\b[^\n]*(upload|POST|https?:\/\/)/ nocase ascii
    $copy = /\b(cp|cat|sqlite3)\b[^\n]*(Login Data|key[345]|\.ssh\/id_)/ nocase ascii
  condition:
    1 of ($ssh, $browser1, $browser2, $browser3, $wallet) and
    1 of ($stage, $send, $copy)
}

rule Omarchy_Cron_And_Timer_Persistence {
  meta:
    description = "Cron or systemd timer persistence launches a concealed or fetched payload"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
  strings:
    $cron = /\/etc\/cron\.(d|daily|hourly|weekly|monthly)\/|\/var\/spool\/cron\// ascii nocase
    $crontab = /crontab\s+(-e|[^\n]*\|)/ ascii nocase
    $timer = /\.config\/systemd\/user\/[^\n]*\.timer/ ascii nocase
    $timer_unit = /OnCalendar=|OnBootSec=|OnUnitActiveSec=/ ascii nocase
    $payload = /\/tmp\/|\/dev\/shm\/|curl|wget|base64|nc\s/ ascii nocase
    $exec = /ExecStart=/ ascii nocase
  condition:
    (($cron or $crontab) and $payload) or (($timer or $timer_unit) and $exec and $payload)
}

rule Omarchy_Shell_Profile_Persistence {
  meta:
    description = "Shell startup file injects a hidden or remote command"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
  strings:
    $profile = /\.(bashrc|bash_profile|profile|zshrc|zprofile|config\/fish\/config\.fish)/ ascii nocase
    $source = /(^|\n)\s*(source|\.)\s+[^\n]*(\.cache|\/tmp\/|\/dev\/shm\/)/ ascii nocase
    $fetch = /\b(curl|wget)\b[^\n]*(\||bash|sh\b)/ ascii nocase
    $eval = /eval\s+\$\(/ ascii nocase
    $pty = /\b(nc|ncat|socat)\b[^\n]*(\/bin\/(ba)?sh|-e)/ ascii nocase
  condition:
    $profile and 1 of ($source, $fetch, $eval, $pty)
}

rule Omarchy_Sudoers_And_PAM_Backdoor {
  meta:
    description = "Adds privileged access through sudoers or PAM configuration"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $sudoers = "/etc/sudoers" ascii nocase
    $sudoersd = "/etc/sudoers.d/" ascii nocase
    $nopasswd = /NOPASSWD\s*:/ ascii nocase
    $pam = /\/etc\/pam\.d\// ascii nocase
    $pam_exec = /pam_exec\.so[^\n]*(\/tmp\/|\/dev\/shm\/|\.cache)/ ascii nocase
    $write = /(echo|printf|tee|sed\s+-i)[^\n]*(sudoers|pam\.d)/ ascii nocase
  condition:
    (($sudoers or $sudoersd) and ($nopasswd or $write)) or ($pam and ($pam_exec or $write))
}

rule Omarchy_Reverse_Shell {
  meta:
    description = "Common reverse shell command pattern"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $bash_tcp = /\/dev\/tcp\/[0-9A-Za-z.:-]+\/[0-9]+/ ascii nocase
    $nc_exec = /\b(nc|ncat|netcat)\b[^\n]*\s-e\s*\/bin\/(ba)?sh/ ascii nocase
    $socat = /socat\s+[^\n]*(exec:\/bin\/(ba)?sh|tcp-connect:)/ ascii nocase
    $python = /python[23]?\s+-c\s+[^\n]*(socket|pty\.spawn|dup2)/ ascii nocase
    $perl = /perl\s+-e\s+[^\n]*(Socket|exec\s*\()/ ascii nocase
  condition:
    1 of them
}

rule Omarchy_Linux_Integrity_Disabling {
  meta:
    description = "Disables security controls, auditing, or package signature checks"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $audit = /systemctl\s+(disable|stop|mask)\s+(auditd|apparmor|firewalld)/ ascii nocase
    $immutable = /chattr\s+-i\s+\/etc\/(passwd|shadow|sudoers)/ ascii nocase
    $history = /HISTFILE\s*=\s*\/dev\/null|history\s+-c/ ascii nocase
    $siglevel = /SigLevel\s*=\s*Never/ ascii nocase
    $logclear = /journalctl\s+--vacuum|rm\s+-rf\s+\/var\/log/ ascii nocase
  condition:
    1 of them
}

rule Omarchy_Suspicious_Polkit_Rule {
  meta:
    description = "Polkit rule grants broad privilege or executes a custom helper"
    severity = "high"
    platform = "Omarchy / Arch Linux"
  strings:
    $polkit = /\/etc\/polkit-1\/rules\.d\/|\/usr\/share\/polkit-1\/rules\.d\// ascii nocase
    $allow = /polkit\.Result\.YES|return\s+polkit\.Result\.YES/ ascii nocase
    $all = /subject\.user\s*==\s*['"](root|[^'"]+)['"]/ ascii nocase
    $spawn = /spawn|exec|system\s*\(/ ascii nocase
    $temp = /\/tmp\/|\/dev\/shm\// ascii nocase
  condition:
    $polkit and $allow and (1 of ($spawn, $temp) or $all)
}

rule Omarchy_Fileless_Staging_Path {
  meta:
    description = "Script launches an executable from a volatile or user cache path"
    severity = "medium"
    platform = "Omarchy / Arch Linux"
  strings:
    $volatile = /\/(tmp|dev\/shm)\/[A-Za-z0-9_.-]+/ ascii nocase
    $cache = /\.cache\/[A-Za-z0-9_.-]+\/(bin|payload|update|agent)/ ascii nocase
    $execute = /(^|[;&|]\s*)(bash|sh|chmod\s+\+x|\.\/|exec\s)/ ascii nocase
    $download = /\b(curl|wget)\b/ ascii nocase
  condition:
    (1 of ($volatile, $cache) and 1 of ($execute, $download))
}

#!/bin/bash
# ufw re-applies /etc/ufw/sysctl.conf on every enable and that file turns martian logging off; align it and re-apply.
set -e
sed -i -E 's#^(net/ipv4/conf/(all|default)/log_martians)=0#\1=1#' /etc/ufw/sysctl.conf
sysctl -w net.ipv4.conf.all.log_martians=1 net.ipv4.conf.default.log_martians=1

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Port 53 open to the whole Internet makes an open resolver, abused for DNS amplification.
# Only the networks that cannot be routed on the Internet reach it.
PRIVATE_NETWORKS = [
    ("ipv4", "10.0.0.0/8"),
    ("ipv4", "172.16.0.0/12"),
    ("ipv4", "192.168.0.0/16"),
    ("ipv4", "100.64.0.0/10"),
    ("ipv6", "fc00::/7"),
    ("ipv6", "fe80::/10"),
]


def dns_rich_rules():
    return [f'rule family="{family}" source address="{network}" port port="53" protocol="{protocol}" accept'
            for family, network in PRIVATE_NETWORKS
            for protocol in ("udp", "tcp")]

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import pathlib
import subprocess

import pytest

CONF = pathlib.Path(__file__).resolve().parents[3] / "unbound/unbound.conf"


# Three values are Unbound defaults: a version bump must not change them unnoticed
@pytest.mark.parametrize("option,value", [
    ("serve-expired", "yes"),
    ("serve-expired-ttl", "86400"),
    ("serve-expired-client-timeout", "1800"),
    ("serve-expired-reply-ttl", "30"),
])
def test_serve_expired(option, value):
    result = subprocess.run(["unbound-checkconf", "-o", option, str(CONF)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    assert result.stdout.strip() == value

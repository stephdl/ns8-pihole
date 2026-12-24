#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

"""A call that a test did not fake must fail it, even where the module catches every Exception."""

import os
import socket
import subprocess
import urllib.request

import agent
import agent.tasks
import pytest


def test_agent_call_not_faked():
    with pytest.raises(pytest.fail.Exception, match="agent call not faked"):
        agent.resolve_agent_id("traefik@node")
    with pytest.raises(pytest.fail.Exception, match="agent call not faked"):
        agent.tasks.run(agent_id="module/traefik1", action="list-certificates")


def test_dunder_names_stay_attribute_errors():
    assert not hasattr(agent, "__wrapped__")
    assert not hasattr(agent.tasks, "__wrapped__")


@pytest.mark.parametrize("call", [
    lambda: subprocess.run(["true"]),
    lambda: subprocess.Popen(["true"]),
    lambda: os.system("true"),
    lambda: urllib.request.urlopen("http://127.0.0.1/"),
    lambda: socket.getaddrinfo("localhost", 80),
    lambda: socket.socket().connect(("127.0.0.1", 80)),
    lambda: socket.socket().connect_ex(("127.0.0.1", 80)),
    lambda: socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(b"x", ("127.0.0.1", 80)),
    lambda: socket.socket().bind(("0.0.0.0", 853)),
], ids=["run", "popen", "system", "urlopen", "getaddrinfo", "connect", "connect_ex", "sendto", "bind"])
def test_real_call_blocked(call):
    with pytest.raises(pytest.fail.Exception, match="not faked"):
        call()


def test_step_with_unfaked_traefik_fails(node, capsys, monkeypatch):
    # The step catches Exception around the Traefik call, a test failure must pass through
    monkeypatch.setattr(agent.tasks, "run", agent._not_faked)
    with pytest.raises(pytest.fail.Exception, match="agent call not faked"):
        node.execute({"host": "pihole.example.com", "dot_enabled": True}, capsys)

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import io
import json
import os
import pathlib
import runpy
import socket
import subprocess
import sys
import urllib.request

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path[:0] = [str(ROOT / "tests/unit/stubs")]

import agent  # noqa: E402
import agent.tasks  # noqa: E402

STEP = ROOT / "imageroot/actions/configure-module/03dns_over_tls_validation"


@pytest.fixture(autouse=True)
def no_real_calls(monkeypatch):
    """A test cannot reach a real command, URL or network, even if it forgets a fake."""

    def blocked(name):
        def fail(*args, **kwargs):
            pytest.fail(f"{name} not faked by this test: {args}")
        return fail

    monkeypatch.setattr(subprocess, "run", blocked("subprocess.run"))
    monkeypatch.setattr(subprocess, "Popen", blocked("subprocess.Popen"))
    monkeypatch.setattr(os, "system", blocked("os.system"))
    monkeypatch.setattr(urllib.request, "urlopen", blocked("urlopen"))
    monkeypatch.setattr(socket, "getaddrinfo", blocked("getaddrinfo"))
    for method in ("connect", "connect_ex", "sendto", "bind"):
        monkeypatch.setattr(socket.socket, method, blocked("socket." + method))


class FakeSocket:
    """Stands in for socket.socket. The class attributes are set by the test."""
    bind_error = None
    instances = []

    def __init__(self, *args, **kwargs):
        self.args = args
        self.options = []
        self.bound = None
        self.closed = False
        FakeSocket.instances.append(self)

    def setsockopt(self, level, option, value):
        self.options.append((level, option, value))

    def bind(self, address):
        self.bound = address
        if FakeSocket.bind_error is not None:
            raise FakeSocket.bind_error

    def close(self):
        self.closed = True


class Node:
    """The fake world around the step: Traefik, the port 853 and the agent calls."""

    def __init__(self):
        self.certificates = []
        self.run_result = None
        self.resolve_error = None
        self.run_error = None
        self.resolved = []
        self.runs = []
        self.statuses = []
        self.weights = []

    def traefik_run(self, **kwargs):
        self.runs.append(kwargs)
        if self.run_error is not None:
            raise self.run_error
        if self.run_result is not None:
            return self.run_result
        return {"exit_code": 0, "output": {"certificates": self.certificates}}

    def resolve_agent_id(self, name):
        self.resolved.append(name)
        if self.resolve_error is not None:
            raise self.resolve_error
        return "module/traefik1"

    def execute(self, data, capsys):
        """Run the whole step with data as JSON on stdin. Returns (exit code, stdout, stderr)."""
        sys.stdin = io.StringIO(json.dumps(data))
        code = 0
        try:
            runpy.run_path(str(STEP), run_name="__main__")
        except SystemExit as ex:
            code = ex.code
        out = capsys.readouterr()
        return code, out.out, out.err


@pytest.fixture
def node(monkeypatch):
    n = Node()
    FakeSocket.bind_error = None
    FakeSocket.instances = []
    monkeypatch.setattr(sys, "stdin", sys.stdin)
    monkeypatch.delenv("DOT_ENABLED", raising=False)
    monkeypatch.setattr(agent, "set_weight", lambda *args: n.weights.append(args), raising=False)
    monkeypatch.setattr(agent, "set_status", lambda status: n.statuses.append(status), raising=False)
    monkeypatch.setattr(agent, "resolve_agent_id", n.resolve_agent_id, raising=False)
    monkeypatch.setattr(agent.tasks, "run", n.traefik_run, raising=False)
    monkeypatch.setattr(socket, "socket", FakeSocket)
    n.sockets = FakeSocket
    return n

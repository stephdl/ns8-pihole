#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

"""update-module.d/30refill_gravity, run whole against a fake pihole-app container and a fake clock."""

import pathlib
import runpy
import subprocess
import time

import pytest

SCRIPT = pathlib.Path(__file__).resolve().parents[3] / "imageroot/update-module.d/30refill_gravity"

EMPTY = (0, "0|1\n")
FILLED = (0, "1|1\n")
MISSING = (125, 'Error: no container with name or ID "pihole-app" found: no such container\n')
HANGS = "hangs"


class World:
    """The fake node. Each command answers from its list, and the last answer stays."""

    def __init__(self):
        self.now = 1000.0
        self.service = (0, "active\n")
        self.states = [FILLED]
        self.dns = [(0, "")]
        self.refill = (0, "[i] Number of gravity domains: 91975\n")
        self.calls = []

    def sleep(self, seconds):
        self.now += seconds

    def answer(self, args):
        if args[0] == "systemctl":
            return "is-active", self.service
        if args[:3] != ("podman", "exec", "pihole-app"):
            pytest.fail(f"unexpected command {args}")
        if "sqlite3" in args:
            return "state", self.states.pop(0) if len(self.states) > 1 else self.states[0]
        if "dig" in args:
            return "dig", self.dns.pop(0) if len(self.dns) > 1 else self.dns[0]
        if args[-2:] == ("pihole", "-g"):
            return "refill", self.refill
        pytest.fail(f"unexpected command {args}")

    def subprocess_run(self, args, timeout=None, **kwargs):
        args = tuple(args)
        name, result = self.answer(args)
        self.calls.append((name, args, timeout))
        assert timeout is not None, f"no time limit on {args}"
        if result == HANGS:
            self.now += timeout
            raise subprocess.TimeoutExpired(args, timeout)
        return subprocess.CompletedProcess(args, result[0], stdout=result[1])

    def names(self):
        return [call[0] for call in self.calls]

    def run(self, capsys):
        """Run the whole hook. Returns (stderr lines, warning lines)."""
        code = 0
        try:
            runpy.run_path(str(SCRIPT), run_name="__main__")
        except SystemExit as ex:
            code = ex.code
        out = capsys.readouterr()
        assert code in (0, None)
        assert out.out == ""
        lines = out.err.splitlines()
        return lines, [line for line in lines if line.startswith("<4>")]


@pytest.fixture
def world(monkeypatch):
    w = World()
    monkeypatch.setattr(subprocess, "run", w.subprocess_run)
    monkeypatch.setattr(time, "monotonic", lambda: w.now)
    monkeypatch.setattr(time, "sleep", w.sleep)
    return w


def test_hook_is_executable():
    # The core skips a hook that is not executable
    assert SCRIPT.stat().st_mode & 0o111 == 0o111


@pytest.mark.parametrize("service", ["inactive", "failed"])
def test_stopped_service_is_left_alone(world, capsys, service):
    world.service = (3, service + "\n")
    world.states = [EMPTY]
    assert world.run(capsys) == ([], [])
    assert world.names() == ["is-active"]


@pytest.mark.parametrize("state", ["1|1\n", "1|0\n", "0|0\n"],
                         ids=["filled", "filled-no-list", "no-enabled-blocklist"])
def test_nothing_to_refill(world, capsys, state):
    world.states = [(0, state)]
    assert world.run(capsys) == ([], [])
    assert world.names() == ["is-active", "state"]


def test_refill(world, capsys):
    world.states = [EMPTY, FILLED]
    lines, warnings = world.run(capsys)
    assert world.names() == ["is-active", "state", "dig", "refill", "state"]
    assert lines[-1] == "Block lists downloaded"
    assert warnings == []


def test_refill_has_a_limit_in_the_container_and_a_longer_one_outside(world, capsys):
    world.states = [EMPTY, FILLED]
    world.run(capsys)
    _, args, timeout = world.calls[3]
    assert args[3:] == ("timeout", "-s", "INT", "-k", "10", "300", "pihole", "-g")
    assert timeout > 310


def test_waits_for_the_container_and_for_dns(world, capsys):
    world.states = [MISSING, MISSING, EMPTY, FILLED]
    world.dns = [(9, ""), (0, "")]
    _, warnings = world.run(capsys)
    assert world.names() == ["is-active", "state", "state", "state", "dig", "dig", "refill", "state"]
    assert warnings == []


@pytest.mark.parametrize("state", [MISSING, HANGS, (0, "unexpected\n"), (1, "1|1\n")],
                         ids=["missing", "hangs", "garbage", "error"])
def test_state_never_readable(world, capsys, state):
    world.states = [state]
    _, warnings = world.run(capsys)
    assert "refill" not in world.names()
    assert len(warnings) == 1
    assert "not readable within 120 seconds" in warnings[0]
    assert 120 <= world.now - 1000 <= 131


def test_dns_never_answers(world, capsys):
    world.states = [EMPTY]
    world.dns = [(9, "")]
    _, warnings = world.run(capsys)
    assert "refill" not in world.names()
    assert len(warnings) == 1
    assert "did not answer DNS" in warnings[0]
    assert 120 <= world.now - 1000 <= 131


@pytest.mark.parametrize("refill, expected", [
    ((0, "\r\x1b[K  [✗] List download failed: no cached list available\n\n  [✓] Done.\n"),
     "exit code 0: [✗] List download failed: no cached list available | [✓] Done."),
    ((124, "[i] Waiting for DNS\n"), "exit code 124: [i] Waiting for DNS"),
    (HANGS, "exit code None: "),
], ids=["exit-0", "time-limit", "podman-hangs"])
def test_still_empty_after_refill(world, capsys, refill, expected):
    world.states = [EMPTY]
    world.refill = refill
    lines, warnings = world.run(capsys)
    assert world.names().count("refill") == 1
    assert len(warnings) == 1
    assert expected in warnings[0]
    # One plain line, then the warning alone: no stack trace, no raw output
    assert len(lines) == 2


def test_no_list_url_in_the_journal(world, capsys):
    world.states = [EMPTY]
    world.refill = (124, "  [i] Target: https://user:secret1@lists.example.com/a\n"
                         "  [i] Target: lists.example.com/b?key=secret2\n"
                         "\r\x1b[K  [✗] Other text https://lists.example.com/c?key=secret3\n"
                         "  [i] Status: Pending...\n")
    lines, warnings = world.run(capsys)
    assert "secret" not in "".join(lines)
    assert warnings[0].endswith("exit code 124: [i] Status: Pending...")


def test_state_not_readable_after_refill(world, capsys):
    world.states = [EMPTY, MISSING]
    _, warnings = world.run(capsys)
    assert len(warnings) == 1


def test_systemctl_hangs(world, capsys):
    world.service = HANGS
    _, warnings = world.run(capsys)
    assert world.names() == ["is-active"]
    assert len(warnings) == 1

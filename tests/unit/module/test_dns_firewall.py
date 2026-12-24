#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

"""bin/apply-dns-firewall, run whole against a real environment file and a record of the agent calls."""

import pathlib
import runpy
import sys

import agent
import agent.tasks
import pytest

SCRIPT = pathlib.Path(__file__).resolve().parents[3] / "imageroot/bin/apply-dns-firewall"

# Written by hand: a wrong network in the script must not hide in a shared list
PRIVATE_RULES = [
    'rule family="ipv4" source address="10.0.0.0/8" port port="53" protocol="tcp" accept',
    'rule family="ipv4" source address="10.0.0.0/8" port port="53" protocol="udp" accept',
    'rule family="ipv4" source address="172.16.0.0/12" port port="53" protocol="tcp" accept',
    'rule family="ipv4" source address="172.16.0.0/12" port port="53" protocol="udp" accept',
    'rule family="ipv4" source address="192.168.0.0/16" port port="53" protocol="tcp" accept',
    'rule family="ipv4" source address="192.168.0.0/16" port port="53" protocol="udp" accept',
    'rule family="ipv4" source address="100.64.0.0/10" port port="53" protocol="tcp" accept',
    'rule family="ipv4" source address="100.64.0.0/10" port port="53" protocol="udp" accept',
    'rule family="ipv6" source address="fc00::/7" port port="53" protocol="tcp" accept',
    'rule family="ipv6" source address="fc00::/7" port port="53" protocol="udp" accept',
    'rule family="ipv6" source address="fe80::/10" port port="53" protocol="tcp" accept',
    'rule family="ipv6" source address="fe80::/10" port port="53" protocol="udp" accept',
]

ADD_RICH = ("add_rich_rules", sorted(PRIVATE_RULES))
REMOVE_RICH = ("remove_rich_rules", sorted(PRIVATE_RULES))
REMOVE_SERVICE = ("tasks.run", "node/7", "remove-public-service", {"service": "pihole1"})


def add_public(*ports):
    return ("add_public_service", "pihole1", list(ports), True)


def set_env(value):
    return ("set_env", "DNS_FW_PORTS", value)


class World:
    """The fake core and node. Every agent call goes into one list, in call order."""

    def __init__(self, state_dir):
        self.state_dir = state_dir
        self.calls = []
        self.failing = set()
        self.remove_service_response = {"exit_code": 0}

    def envfile(self, **values):
        lines = [f"{key}={value}" for key, value in values.items()]
        (self.state_dir / "environment").write_text("\n".join(lines) + "\n")

    # The signatures are the ones of the core helpers, a wrong argument fails the test
    def add_public_service(self, name, ports, replace_ports=False):
        self.calls.append(("add_public_service", name, list(ports), replace_ports))
        return "add_public_service" not in self.failing

    def add_rich_rules(self, rich_rules):
        self.calls.append(("add_rich_rules", sorted(rich_rules)))
        return "add_rich_rules" not in self.failing

    def remove_rich_rules(self, rich_rules):
        self.calls.append(("remove_rich_rules", sorted(rich_rules)))
        return True

    def tasks_run(self, agent_id, action, data=None):
        self.calls.append(("tasks.run", agent_id, action, data))
        if action != "remove-public-service":
            pytest.fail(f"unexpected task {action}")
        return self.remove_service_response

    def set_env(self, var_name, var_value):
        self.calls.append(("set_env", var_name, var_value))

    def run(self, capsys, *args):
        sys.argv = [str(SCRIPT), *args]
        code = 0
        try:
            runpy.run_path(str(SCRIPT), run_name="__main__")
        except SystemExit as ex:
            code = ex.code
        return code, capsys.readouterr().err


@pytest.fixture
def world(monkeypatch, tmp_path):
    w = World(tmp_path)
    monkeypatch.setattr(sys, "argv", sys.argv)
    for name in ("DNS_ANY_NETWORK", "DOT_ENABLED", "DNS_FW_PORTS"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("AGENT_STATE_DIR", str(tmp_path))
    monkeypatch.setenv("MODULE_ID", "pihole1")
    monkeypatch.setenv("NODE_ID", "7")

    def assert_exp(exp, message="Assertion failed"):
        # SystemExit like the core, so a bare except Exception in the script does not catch it
        if not exp:
            raise SystemExit(2)

    monkeypatch.setattr(agent, "assert_exp", assert_exp, raising=False)
    monkeypatch.setattr(agent, "add_public_service", w.add_public_service, raising=False)
    monkeypatch.setattr(agent, "add_rich_rules", w.add_rich_rules, raising=False)
    monkeypatch.setattr(agent, "remove_rich_rules", w.remove_rich_rules, raising=False)
    monkeypatch.setattr(agent, "set_env", w.set_env, raising=False)
    monkeypatch.setattr(agent.tasks, "run", w.tasks_run, raising=False)
    return w


# Each row has the file and the exact ordered calls. Old ports "53/tcp 53/udp" were saved before.
@pytest.mark.parametrize("settings, calls", [
    ({"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "False", "DNS_FW_PORTS": "53/tcp 53/udp"},
     [ADD_RICH, REMOVE_SERVICE, set_env("")]),
    ({"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "True", "DNS_FW_PORTS": "53/tcp 53/udp"},
     [ADD_RICH, add_public("853/tcp"), set_env("853/tcp")]),
    ({"DNS_ANY_NETWORK": "True", "DOT_ENABLED": "False", "DNS_FW_PORTS": ""},
     [add_public("53/tcp", "53/udp"), REMOVE_RICH, set_env("53/tcp 53/udp")]),
    ({"DNS_ANY_NETWORK": "True", "DOT_ENABLED": "True", "DNS_FW_PORTS": ""},
     [add_public("53/tcp", "53/udp", "853/tcp"), REMOVE_RICH, set_env("53/tcp 53/udp 853/tcp")]),
], ids=["private", "private-dot", "any", "any-dot"])
def test_calls_and_their_order(world, capsys, settings, calls):
    world.envfile(**settings)
    code, _ = world.run(capsys)
    assert code == 0
    assert world.calls == calls


def test_private_only_opens_no_public_port(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="")
    world.run(capsys)
    assert [call[0] for call in world.calls] == ["add_rich_rules", "set_env"]


def test_private_rules_are_twelve_distinct(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="")
    world.run(capsys)
    assert len(set(world.calls[0][1])) == 12


@pytest.mark.parametrize("any_network", ["", "false", "true", "0", "no"])
def test_any_network_needs_exactly_true(world, capsys, any_network):
    world.envfile(DNS_ANY_NETWORK=any_network, DNS_FW_PORTS="")
    world.run(capsys)
    assert world.calls == [ADD_RICH, set_env("")]


def test_settings_missing_mean_private_without_dot(world, capsys):
    world.envfile(DNS_FW_PORTS="")
    world.run(capsys)
    assert world.calls == [ADD_RICH, set_env("")]


@pytest.mark.parametrize("dot", ["", "false", "true", "1"])
def test_dot_needs_exactly_true(world, capsys, dot):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED=dot, DNS_FW_PORTS="")
    world.run(capsys)
    assert world.calls == [ADD_RICH, set_env("")]


def test_switch_to_any_adds_public_before_removing_private(world, capsys):
    world.envfile(DNS_ANY_NETWORK="True", DOT_ENABLED="False", DNS_FW_PORTS="853/tcp")
    world.run(capsys)
    assert [call[0] for call in world.calls] == ["add_public_service", "remove_rich_rules", "set_env"]


def test_switch_to_private_adds_private_before_removing_public(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="53/tcp 53/udp")
    world.run(capsys)
    assert [call[0] for call in world.calls] == ["add_rich_rules", "tasks.run", "set_env"]


# The file says one thing and the process environment says the opposite
def test_file_wins_over_environment_private(world, capsys, monkeypatch):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="")
    monkeypatch.setenv("DNS_ANY_NETWORK", "True")
    monkeypatch.setenv("DOT_ENABLED", "True")
    monkeypatch.setenv("DNS_FW_PORTS", "53/tcp 53/udp")
    world.run(capsys)
    assert world.calls == [ADD_RICH, set_env("")]


def test_file_wins_over_environment_any(world, capsys, monkeypatch):
    world.envfile(DNS_ANY_NETWORK="True", DOT_ENABLED="True", DNS_FW_PORTS="853/tcp")
    monkeypatch.setenv("DNS_ANY_NETWORK", "False")
    monkeypatch.setenv("DOT_ENABLED", "False")
    monkeypatch.setenv("DNS_FW_PORTS", "")
    world.run(capsys)
    assert world.calls == [add_public("53/tcp", "53/udp", "853/tcp"), REMOVE_RICH, set_env("53/tcp 53/udp 853/tcp")]


def test_previous_ports_from_the_file_not_the_environment(world, capsys, monkeypatch):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="53/tcp")
    monkeypatch.setenv("DNS_FW_PORTS", "")
    world.run(capsys)
    assert REMOVE_SERVICE in world.calls


# The public service is removed unless the file says it was already emptied
@pytest.mark.parametrize("saved, removed", [
    (None, True),
    ("", False),
    ("53/tcp 53/udp", True),
    ("853/tcp", True),
], ids=["missing", "empty", "set", "dot-only"])
def test_public_service_removal_depends_on_saved_ports(world, capsys, saved, removed):
    values = {"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "False"}
    if saved is not None:
        values["DNS_FW_PORTS"] = saved
    world.envfile(**values)
    code, _ = world.run(capsys)
    assert code == 0
    assert (REMOVE_SERVICE in world.calls) is removed
    assert world.calls[-1] == set_env("")


def test_no_removal_when_a_port_stays_public(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="True", DNS_FW_PORTS="53/tcp 53/udp")
    world.run(capsys)
    assert all(call[0] != "tasks.run" for call in world.calls)


def test_service_already_gone_is_accepted_with_a_warning(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="53/tcp")
    world.remove_service_response = {"exit_code": 2, "error": "Error: INVALID_SERVICE: pihole1"}
    code, err = world.run(capsys)
    assert code == 0
    assert world.calls == [ADD_RICH, REMOVE_SERVICE, set_env("")]
    assert "<4>Public service pihole1 was already removed" in err


def test_no_warning_when_the_removal_works(world, capsys):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="53/tcp")
    _, err = world.run(capsys)
    assert "already removed" not in err


@pytest.mark.parametrize("response", [
    {"exit_code": 1, "error": "firewalld is not running"},
    {"exit_code": 1, "error": "invalid_service"},
    {"exit_code": 1, "error": ""},
    {"exit_code": 1, "error": None},
    {"exit_code": 1},
], ids=["other-error", "lower-case", "empty-text", "no-text", "no-key"])
def test_other_removal_error_stops_the_action(world, capsys, response):
    world.envfile(DNS_ANY_NETWORK="False", DOT_ENABLED="False", DNS_FW_PORTS="53/tcp")
    world.remove_service_response = response
    code, _ = world.run(capsys)
    assert code == 2
    assert world.calls == [ADD_RICH, REMOVE_SERVICE]


@pytest.mark.parametrize("settings, failing, calls", [
    ({"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "False", "DNS_FW_PORTS": ""},
     "add_rich_rules", [ADD_RICH]),
    ({"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "True", "DNS_FW_PORTS": ""},
     "add_rich_rules", [ADD_RICH]),
    ({"DNS_ANY_NETWORK": "False", "DOT_ENABLED": "True", "DNS_FW_PORTS": ""},
     "add_public_service", [ADD_RICH, add_public("853/tcp")]),
    ({"DNS_ANY_NETWORK": "True", "DOT_ENABLED": "False", "DNS_FW_PORTS": ""},
     "add_public_service", [add_public("53/tcp", "53/udp")]),
    ({"DNS_ANY_NETWORK": "True", "DOT_ENABLED": "True", "DNS_FW_PORTS": ""},
     "add_public_service", [add_public("53/tcp", "53/udp", "853/tcp")]),
], ids=["private-rich", "private-dot-rich", "private-dot-public", "any-public", "any-dot-public"])
def test_failed_call_stops_before_the_next_and_the_save(world, capsys, settings, failing, calls):
    world.envfile(**settings)
    world.failing.add(failing)
    code, _ = world.run(capsys)
    assert code == 2
    assert world.calls == calls


def test_remove_all_removes_private_rules_only(world, capsys, monkeypatch):
    # No environment file and no module variables: the script must not need them
    monkeypatch.delenv("MODULE_ID")
    monkeypatch.delenv("AGENT_STATE_DIR")
    code, _ = world.run(capsys, "--remove-all")
    assert code == 0
    assert world.calls == [REMOVE_RICH]


def test_remove_all_ignores_the_environment_file(world, capsys):
    world.envfile(DNS_ANY_NETWORK="True", DOT_ENABLED="True", DNS_FW_PORTS="53/tcp 53/udp 853/tcp")
    world.run(capsys, "--remove-all")
    assert world.calls == [REMOVE_RICH]

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

"""The step 03dns_over_tls_validation, run whole with a prepared request."""

import errno
import json
import socket

import pytest

NO_CERT = json.dumps([{"field": "dot_enabled", "parameter": "dot_enabled", "value": True,
                       "error": "dot_requires_certificate"}])
PORT_BUSY = json.dumps([{"field": "dot_enabled", "parameter": "dot_enabled", "value": True,
                         "error": "dot_port_in_use"}])


def custom(*names):
    return {"type": "custom", "names": list(names)}


def request(**fields):
    data = {"host": "pihole.example.com", "dot_enabled": True, "lets_encrypt": False}
    data.update(fields)
    return data


def test_module_registers_without_weight(node, capsys):
    node.certificates = [custom("pihole.example.com")]
    node.execute(request(), capsys)
    assert node.weights == [("03dns_over_tls_validation", 0)]


# Each row has a certificate list and a host, and the answer of the step
@pytest.mark.parametrize("host, certificates, accepted", [
    ("pihole.example.com", [custom("pihole.example.com")], True),
    ("pihole.example.com", [custom("*.example.com")], True),
    ("PiHole.Example.COM", [custom("pihole.example.com")], True),
    ("pihole.example.com", [custom("PIHOLE.EXAMPLE.COM")], True),
    ("PIHOLE.example.com", [custom("*.Example.Com")], True),
    ("pihole.example.com", [custom("*.EXAMPLE.COM")], True),
    ("pihole.EXAMPLE.Com", [custom("*.example.com")], True),
    # A list with several entries: the match is the second one, and the second name
    ("pihole.example.com", [custom("other.example.org"), custom("x.example.com", "pihole.example.com")], True),
    ("pihole.example.com", [custom("other.example.org"), custom("a.example.net", "*.example.com")], True),
    # Wildcards of another level
    ("a.pihole.example.com", [custom("*.example.com")], False),
    ("pihole.example.com", [custom("*.pihole.example.com")], False),
    ("example.com", [custom("*.example.com")], False),
    ("pihole.example.com", [custom("*.*.com")], False),
    ("pihole.example.com", [custom("*")], False),
    # Another name, or a name that is only a part of ours
    ("pihole.example.com", [custom("other.example.com")], False),
    ("pihole.example.com", [custom("*.example.org")], False),
    ("pihole.example.com", [custom("xpihole.example.com")], False),
    ("pihole.example.com", [custom("pihole.example.co")], False),
    # A line break at the end of the host
    ("pihole.example.com\n", [custom("pihole.example.com")], False),
    ("pihole.example.com\n", [custom("*.example.com")], False),
    # A certificate that was not uploaded
    ("pihole.example.com", [{"type": "internal", "names": ["pihole.example.com"]}], False),
    ("pihole.example.com", [{"type": "internal", "names": ["*.example.com"]}], False),
    ("pihole.example.com", [{"type": "letsencrypt", "names": ["pihole.example.com"]}], False),
    ("pihole.example.com", [{"names": ["pihole.example.com"]}], False),
    # No names, or no certificate at all
    ("pihole.example.com", [{"type": "custom"}], False),
    ("pihole.example.com", [custom()], False),
    ("pihole.example.com", [], False),
    # The refused certificate is first, the accepted is not wanted
    ("pihole.example.com", [{"type": "internal", "names": ["pihole.example.com"]}, custom("other.example.org")], False),
])
def test_certificate_match(node, capsys, host, certificates, accepted):
    node.certificates = certificates
    code, out, err = node.execute(request(host=host), capsys)
    if accepted:
        assert (code, out) == (0, "")
        assert node.statuses == []
    else:
        assert (code, out) == (2, NO_CERT)
        assert node.statuses == ["validation-failed"]


@pytest.mark.parametrize("data", [
    {"dot_enabled": True, "lets_encrypt": False},
    {"host": "", "dot_enabled": True, "lets_encrypt": False},
    {"host": None, "dot_enabled": True, "lets_encrypt": False},
])
def test_no_host_is_refused(node, capsys, data):
    # A certificate for the empty name or a wildcard must not match a missing host
    node.certificates = [custom("", "*.", "*")]
    assert node.execute(data, capsys)[:2] == (2, NO_CERT)


def test_host_without_dot_matches_only_exact_name(node, capsys):
    node.certificates = [custom("localhost")]
    assert node.execute(request(host="LocalHost"), capsys)[:2] == (0, "")
    node.certificates = [custom("*.localhost", "*")]
    assert node.execute(request(host="localhost"), capsys)[:2] == (2, NO_CERT)


def test_traefik_is_asked_for_its_certificates(node, capsys):
    node.certificates = [custom("pihole.example.com")]
    node.execute(request(), capsys)
    assert node.resolved == ["traefik@node"]
    assert node.runs == [{"agent_id": "module/traefik1", "action": "list-certificates"}]


@pytest.mark.parametrize("failure", [
    {"run_error": RuntimeError("no answer")},
    {"run_error": OSError("socket closed")},
    {"run_error": TimeoutError("slow")},
    {"resolve_error": KeyError("traefik@node")},
    {"resolve_error": RuntimeError("no route")},
    {"run_result": {"exit_code": 1, "output": {"certificates": [custom("pihole.example.com")]}}},
    {"run_result": {"exit_code": 2, "output": {"certificates": [custom("pihole.example.com")]}}},
    {"run_result": {"exit_code": 0, "output": {}}},
    {"run_result": {"exit_code": 0, "output": None}},
    {"run_result": {"exit_code": 0}},
    {"run_result": {"output": {"certificates": [custom("pihole.example.com")]}}},
    {"run_result": {}},
])
def test_traefik_failure_counts_as_no_certificate(node, capsys, failure):
    # The certificate is valid in every row where the answer is readable, so only the failure refuses
    for name, value in failure.items():
        setattr(node, name, value)
    code, out, err = node.execute(request(), capsys)
    assert (code, out) == (2, NO_CERT)
    assert "list-certificates failed, no uploaded certificate assumed" in err
    assert node.statuses == ["validation-failed"]


def test_traefik_failure_is_reported_before_busy_port(node, capsys):
    # The certificate refusal comes first, the busy port is not reported with it
    node.run_error = RuntimeError("down")
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "in use")
    assert node.execute(request(), capsys)[:2] == (2, NO_CERT)
    assert node.sockets.instances == []


def test_lets_encrypt_does_not_ask_traefik(node, capsys):
    node.run_error = RuntimeError("must not be called")
    code, out, err = node.execute(request(lets_encrypt=True), capsys)
    assert (code, out, err) == (0, "", "")
    assert node.resolved == [] and node.runs == []


def test_lets_encrypt_missing_means_off(node, capsys):
    data = request()
    del data["lets_encrypt"]
    assert node.execute(data, capsys)[:2] == (2, NO_CERT)
    assert len(node.runs) == 1


@pytest.mark.parametrize("env", [None, "True", "False"])
def test_dot_off_does_not_ask_traefik(node, capsys, monkeypatch, env):
    if env:
        monkeypatch.setenv("DOT_ENABLED", env)
    node.run_error = RuntimeError("must not be called")
    code, out, err = node.execute(request(dot_enabled=False), capsys)
    assert (code, out, err) == (0, "", "")
    assert node.resolved == [] and node.runs == []
    assert node.sockets.instances == []
    assert node.statuses == []


@pytest.mark.parametrize("env, asked", [("True", True), ("False", False), (None, False), ("true", False), ("", False)])
def test_missing_field_uses_current_choice(node, capsys, monkeypatch, env, asked):
    if env is not None:
        monkeypatch.setenv("DOT_ENABLED", env)
    data = request()
    del data["dot_enabled"]
    code, out, err = node.execute(data, capsys)
    assert len(node.runs) == (1 if asked else 0)
    # With an empty list, a question to Traefik always ends in a refusal
    assert (code, out) == ((2, NO_CERT) if asked else (0, ""))


def test_missing_field_current_choice_accepts_covered_host(node, capsys, monkeypatch):
    monkeypatch.setenv("DOT_ENABLED", "True")
    node.certificates = [custom("*.example.com")]
    data = request()
    del data["dot_enabled"]
    assert node.execute(data, capsys)[:2] == (0, "")


def test_port_busy_is_refused(node, capsys):
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    node.certificates = [custom("pihole.example.com")]
    code, out, err = node.execute(request(), capsys)
    assert (code, out) == (2, PORT_BUSY)
    assert node.statuses == ["validation-failed"]


def test_port_busy_with_lets_encrypt_is_refused(node, capsys):
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    assert node.execute(request(lets_encrypt=True), capsys)[:2] == (2, PORT_BUSY)


def test_port_is_tried_the_way_the_pod_binds_it(node, capsys):
    node.certificates = [custom("pihole.example.com")]
    node.execute(request(), capsys)
    (probe,) = node.sockets.instances
    assert probe.args == (socket.AF_INET, socket.SOCK_STREAM)
    assert probe.bound == ("0.0.0.0", 853)
    # A socket in TIME_WAIT must not count as a listener
    assert probe.options == [(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)]
    assert probe.closed


def test_port_free_is_accepted_and_closed(node, capsys):
    node.certificates = [custom("pihole.example.com")]
    assert node.execute(request(), capsys)[:2] == (0, "")
    assert [s.closed for s in node.sockets.instances] == [True]


def test_port_busy_socket_is_closed(node, capsys):
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    node.execute(request(lets_encrypt=True), capsys)
    assert [s.closed for s in node.sockets.instances] == [True]


@pytest.mark.parametrize("error", [errno.EACCES, errno.EADDRNOTAVAIL, errno.EINVAL, errno.EPERM, None])
def test_other_bind_error_is_not_reported(node, capsys, error):
    node.sockets.bind_error = OSError(error, "other") if error else OSError("no errno")
    node.certificates = [custom("pihole.example.com")]
    code, out, err = node.execute(request(), capsys)
    assert (code, out) == (0, "")
    assert node.statuses == []


def test_port_not_checked_when_dot_is_already_on(node, capsys, monkeypatch):
    monkeypatch.setenv("DOT_ENABLED", "True")
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    node.certificates = [custom("pihole.example.com")]
    assert node.execute(request(), capsys)[:2] == (0, "")
    assert node.sockets.instances == []


@pytest.mark.parametrize("env", [None, "False", "true", ""])
def test_port_checked_when_dot_is_not_on(node, capsys, monkeypatch, env):
    if env is not None:
        monkeypatch.setenv("DOT_ENABLED", env)
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    node.certificates = [custom("pihole.example.com")]
    assert node.execute(request(), capsys)[:2] == (2, PORT_BUSY)


def test_port_not_checked_when_dot_is_off(node, capsys):
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    assert node.execute(request(dot_enabled=False), capsys)[:2] == (0, "")
    assert node.sockets.instances == []


def test_certificate_refusal_comes_before_port(node, capsys):
    node.sockets.bind_error = OSError(errno.EADDRINUSE, "Address already in use")
    assert node.execute(request(), capsys)[:2] == (2, NO_CERT)
    assert node.sockets.instances == []

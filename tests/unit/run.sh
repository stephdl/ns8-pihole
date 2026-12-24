#!/bin/bash

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Run the unit tests in containers: only podman is needed.
#   tests/unit/run.sh          every Python version of the NS8 core, then unbound.conf
#   tests/unit/run.sh 3.11     this version only
#   tests/unit/run.sh unbound  unbound.conf only, read by the Unbound of the image

set -e

root=$(cd "$(dirname "$0")/../.." && pwd)
# 3.11 on Rocky Linux 9, 3.13 on Debian 13
versions=("$@")
if [ ${#versions[@]} -eq 0 ]; then
    versions=(3.11 3.13 unbound)
fi

for version in "${versions[@]}"; do
    if [ "${version}" = unbound ]; then
        # The versions of the image, written only in build-images.sh
        alpine_version=$(sed -n 's/^alpine_version=//p' "${root}/build-images.sh")
        unbound_version=$(sed -n 's/^unbound_version=//p' "${root}/build-images.sh")
        echo "== Unbound ${unbound_version}"
        podman run --rm --security-opt label=disable --volume "${root}:/src:ro" --workdir /src \
            --env PYTHONDONTWRITEBYTECODE=1 "docker.io/library/alpine:${alpine_version}" \
            sh -c "apk add -q --no-cache py3-pytest unbound~${unbound_version} &&
                exec python3 -m pytest -q -p no:cacheprovider tests/unit/unbound"
        continue
    fi
    echo "== Python ${version}"
    # Read-only and no bytecode: a __pycache__ in imageroot would enter a local image build
    podman run --rm --security-opt label=disable --volume "${root}:/src:ro" --workdir /src \
        --env PYTHONDONTWRITEBYTECODE=1 "docker.io/library/python:${version}-slim" \
        sh -c 'pip install -q --root-user-action=ignore --disable-pip-version-check -r tests/unit/pythonreq.txt &&
            exec python -m pytest -q -p no:cacheprovider tests/unit/module'
done

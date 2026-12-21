#!/bin/bash

#
# Copyright (C) 2023 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Terminate on error
set -e

# Prepare variables for later use
images=()
# The image will be pushed to GitHub container registry
repobase="${REPOBASE:-ghcr.io/stephdl}"
# Configure the image name
reponame="pihole"
# Node.js 25+ no longer ships Corepack, install it from npm
# renovate: datasource=npm packageName=corepack
corepack_version=0.37.0
# Pi-hole image, pulled by the module at install time
# renovate: datasource=docker packageName=docker.io/pihole/pihole
pihole_version=2026.11.0
# Base image of the Unbound recursive resolver
# renovate: datasource=docker packageName=docker.io/library/alpine
alpine_version=3.25.1
# Bump the alpine_3_25 repository by hand when alpine_version moves to a new branch
# renovate: datasource=repology packageName=alpine_3_25/unbound
unbound_version=1.26.3
# Bump the alpine_3_25 repository by hand when alpine_version moves to a new branch
# renovate: datasource=repology packageName=alpine_3_25/stunnel
stunnel_version=5.82

# Create a new empty container image
container=$(buildah from scratch)

# Reuse existing nodebuilder-pihole container, to speed up builds
if ! buildah containers --format "{{.ContainerName}}" | grep -q nodebuilder-pihole; then
    echo "Pulling NodeJS runtime..."
    buildah from --name nodebuilder-pihole -v "${PWD}:/usr/src:Z" docker.io/library/node:26-slim
    buildah run nodebuilder-pihole sh -c "npm install -g corepack@${corepack_version} && corepack enable"
fi

# Write the versions in metadata.json for the About page, put the file back on exit
metadata_backup=$(mktemp)
cp ui/public/metadata.json "${metadata_backup}"
trap 'cp "${metadata_backup}" ui/public/metadata.json; rm -f "${metadata_backup}"' EXIT
metadata_tmp=$(mktemp)
jq --arg p "${pihole_version}" --arg u "${unbound_version}" \
    '.upstream_name = "Pi-hole \($p), Unbound \($u)"' \
    ui/public/metadata.json > "${metadata_tmp}"
mv "${metadata_tmp}" ui/public/metadata.json

echo "Build static UI files with node..."
buildah run \
    --workingdir=/usr/src/ui \
    --env="NODE_OPTIONS=--openssl-legacy-provider" \
    nodebuilder-pihole \
    sh -c "yarn install && yarn build"

# Add imageroot directory to the container image
buildah add "${container}" imageroot /imageroot
buildah add "${container}" ui/dist /ui

buildah config --entrypoint=/ \
    --label="org.nethserver.authorizations=traefik@node:routeadm traefik@node:fulladm node:fwadm" \
    --label="org.nethserver.max-per-node=1" \
    --label="org.nethserver.tcp-ports-demand=1" \
    --label="org.nethserver.rootfull=0" \
    --label="org.nethserver.images=docker.io/pihole/pihole:${pihole_version} ${repobase}/pihole-unbound:${IMAGETAG:-latest} ${repobase}/pihole-dot:${IMAGETAG:-latest}" \
    --label="org.nethserver.min-core=3.20.1" \
    "${container}"
# Commit the image
buildah commit "${container}" "${repobase}/${reponame}"

# Append the image URL to the images array
images+=("${repobase}/${reponame}")

# Unbound recursive resolver, run in the pihole pod on 127.0.0.1:5335
echo "Building the pihole-unbound image..."
container=$(buildah from "docker.io/library/alpine:${alpine_version}")
# The ~ pin accepts any Alpine -rN revision, old revisions are dropped from the mirrors
buildah run "${container}" sh -c "apk add --no-cache unbound~${unbound_version} drill"
buildah add "${container}" unbound/unbound.conf /etc/unbound/unbound.conf
buildah add --chmod 0755 "${container}" unbound/entrypoint.sh /usr/local/bin/entrypoint.sh
buildah config --entrypoint='["/usr/local/bin/entrypoint.sh"]' --cmd='[]' "${container}"
buildah commit "${container}" "${repobase}/pihole-unbound"
images+=("${repobase}/pihole-unbound")

# stunnel, run in the pihole pod, terminates DNS over TLS on 853 and forwards to Pi-hole on 127.0.0.1:53
echo "Building the pihole-dot image..."
container=$(buildah from "docker.io/library/alpine:${alpine_version}")
buildah run "${container}" sh -c "apk add --no-cache stunnel~${stunnel_version}"
buildah add "${container}" stunnel/stunnel.conf /etc/stunnel/stunnel.conf
buildah config --entrypoint='["stunnel", "/etc/stunnel/stunnel.conf"]' --cmd='[]' "${container}"
buildah commit "${container}" "${repobase}/pihole-dot"
images+=("${repobase}/pihole-dot")

#
# NOTICE:
#
# It is possible to build and publish multiple images.
#
# 1. create another buildah container
# 2. add things to it and commit it
# 3. append the image url to the images array
#

#
# Setup CI when pushing to Github. 
# Warning! docker::// protocol expects lowercase letters (,,)
if [[ -n "${CI}" ]]; then
    # Set output value for Github Actions
    printf "images=%s\n" "${images[*],,}" >> "${GITHUB_OUTPUT}"
else
    # Just print info for manual push
    printf "Publish the images with:\n\n"
    for image in "${images[@],,}"; do printf "  buildah push %s docker://%s:%s\n" "${image}" "${image}" "${IMAGETAG:-latest}" ; done
    printf "\n"
fi

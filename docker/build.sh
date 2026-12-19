#!/usr/bin/env bash
# Build and publish the OpenHack app image for both supported architectures.
#
# Usage:  ./build.sh [version]          (default 2.1.1)
#         REGISTRY=ghcr.io/abidals ./build.sh 2.1.1
#
# Steps (the image-readiness gate):
#   1. download + checksum-verify the official release binaries
#   2. build one image per arch with an explicit --platform, assert the arch
#   3. push each arch tag
#   4. combine them into a multi-arch manifest list
#   5. prove anonymous (credential-less) pull works
set -euo pipefail

VERSION="${1:-2.1.1}"
REGISTRY="${REGISTRY:-ghcr.io/abidals}"
IMAGE="${REGISTRY}/openhack"
UPSTREAM="openhackai/OpenHack"
HERE="$(cd "$(dirname "$0")" && pwd)"
CTX="${HERE}/ctx"

cd "${HERE}"
rm -rf "${CTX}"
mkdir -p "${CTX}"
cp Dockerfile "${CTX}/"

for pair in x64:amd64 arm64:arm64; do
  suffix="${pair%%:*}"
  arch="${pair##*:}"
  tarball="openhack-${VERSION}-linux-${suffix}.tar.gz"
  echo ">> fetching ${tarball}"
  curl -fsSL -o "${CTX}/${tarball}" \
    "https://github.com/${UPSTREAM}/releases/download/v${VERSION}/${tarball}"
  curl -fsSL -o "${CTX}/${tarball}.sha256" \
    "https://github.com/${UPSTREAM}/releases/download/v${VERSION}/${tarball}.sha256"
  ( cd "${CTX}" && shasum -a 256 -c "${tarball}.sha256" )
  tar -xzf "${CTX}/${tarball}" -C "${CTX}" \
    "openhack-${VERSION}-linux-${suffix}/openhack"
  mv "${CTX}/openhack-${VERSION}-linux-${suffix}/openhack" \
     "${CTX}/openhack-linux-${arch}"
  rm -rf "${CTX}/${tarball}" "${CTX}/${tarball}.sha256" \
         "${CTX}/openhack-${VERSION}-linux-${suffix}"
done

for arch in amd64 arm64; do
  echo ">> building ${IMAGE}:${VERSION}-${arch} (linux/${arch})"
  docker buildx build --platform "linux/${arch}" --load \
    -t "${IMAGE}:${VERSION}-${arch}" "${CTX}"
  built="$(docker image inspect "${IMAGE}:${VERSION}-${arch}" --format '{{.Architecture}}')"
  if [ "${built}" != "${arch}" ]; then
    echo "arch mismatch: built ${built}, expected ${arch}" >&2
    exit 1
  fi
  echo ">> pushing ${IMAGE}:${VERSION}-${arch}"
  docker push "${IMAGE}:${VERSION}-${arch}"
done

echo ">> creating multi-arch manifest ${IMAGE}:${VERSION}"
docker buildx imagetools create -t "${IMAGE}:${VERSION}" \
  "${IMAGE}:${VERSION}-amd64" "${IMAGE}:${VERSION}-arm64"

echo ">> anonymous pull check"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
DOCKER_CONFIG="${tmp}" docker manifest inspect "${IMAGE}:${VERSION}" >/dev/null

echo "OK: ${IMAGE}:${VERSION} is publicly pullable (amd64 + arm64)"
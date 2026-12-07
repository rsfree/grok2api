#!/usr/bin/env bash
# 构建本地补丁镜像：官方镜像打底 + 当前源码交叉编译出的后端二进制。
#
# 用法：
#   ./deploy/build.sh                    # 默认 linux/amd64、标签按 VERSION 自动生成
#   IMAGE_TAG=foo BASE_IMAGE=... ./deploy/build.sh
#
# 前置：本机可执行 go 与 docker（docker 需能拉取 ghcr.io 基础镜像）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "${ROOT}/VERSION")"          # 例：v3.1.8
BUILD_DATE="$(date +%Y%m%d)"
TARGET_OS="${TARGET_OS:-linux}"
TARGET_ARCH="${TARGET_ARCH:-amd64}"
BASE_IMAGE="${BASE_IMAGE:-ghcr.io/chenyme/grok2api:${VERSION}}"
VERSION_SUFFIX="${VERSION_SUFFIX:-rsfree.1}"
IMAGE_TAG="${IMAGE_TAG:-grok2api-patched:${BUILD_DATE}-${VERSION//./}}"

echo "[1/3] 交叉编译后端 ${TARGET_OS}/${TARGET_ARCH}  version=${VERSION}"
mkdir -p "${ROOT}/deploy/out"
(
  cd "${ROOT}/backend"
  CGO_ENABLED=0 GOOS="${TARGET_OS}" GOARCH="${TARGET_ARCH}" \
    go build -buildvcs=false -trimpath -ldflags="-s -w" \
    -o "${ROOT}/deploy/out/grok2api" ./cmd/grok2api
)

echo "[2/3] 构建镜像 ${IMAGE_TAG}  (base=${BASE_IMAGE})"
docker build \
  --platform "${TARGET_OS}/${TARGET_ARCH}" \
  -f "${ROOT}/deploy/Dockerfile.patched" \
  --build-arg BASE_IMAGE="${BASE_IMAGE}" \
  --build-arg APP_VERSION="${VERSION}" \
  --build-arg VERSION_SUFFIX="${VERSION_SUFFIX}" \
  -t "${IMAGE_TAG}" \
  "${ROOT}/deploy"

echo "[3/3] 完成：${IMAGE_TAG}"
docker image inspect "${IMAGE_TAG}" --format '  digest={{.Id}}  size={{.Size}}'
echo
echo "部署时把 override 里的 image 指向 ${IMAGE_TAG}，然后："
echo "  docker compose up -d --no-deps grok2api"
echo "校验："
echo "  docker exec <container> cat /app/VERSION   # 期望 ${VERSION}+${VERSION_SUFFIX}"

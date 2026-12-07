# deploy —— 自建部署基线

本目录承载「上游代码 + 本地补丁」到线上实例的可复现路径。仅放构建脚本与编排配置，
**任何含密钥的文件（`config.yaml`、`.env`）都不得入库**。

## 线上形态

| 项 | 值 |
|---|---|
| 主机 | `ai-prod`（x86_64） |
| 域名 | `grok.1task.cn`（nginx 反代） |
| 容器 | `grok2api-up`，镜像 `grok2api-patched:<日期>-<版本>` |
| 端口 | `127.0.0.1:39061 -> 8000`（仅回环，公网只走 nginx） |
| 配置 | 宿主 `config.yaml` 只读挂载到 `/run/grok2api/config.yaml` |
| 数据 | 卷 `grok2api_grok2api-data` → `/app/data` |
| 伴生 | `flaresolverr`（刷新 Cloudflare Clearance）、`grok2api-egress-quality-guard` |

## 构建

```bash
./deploy/build.sh
# 产物标签形如 grok2api-patched:20261207-v318
```

脚本做两件事：交叉编译 `linux/amd64` 后端二进制 → 以官方 tag 镜像为底替换 `/app/grok2api`。
前端 `dist` 直接复用官方镜像产物，不在本地重建。

可覆盖的变量：

| 变量 | 默认 |
|---|---|
| `BASE_IMAGE` | `ghcr.io/chenyme/grok2api:$(cat VERSION)` |
| `VERSION_SUFFIX` | `rsfree.1` |
| `IMAGE_TAG` | `grok2api-patched:$(date +%Y%m%d)-${VERSION//./}` |
| `TARGET_ARCH` | `amd64` |

## 部署

```bash
# 服务器上，仓库根目录
export GROK2API_IMAGE=grok2api-patched:20261207-v318
docker compose -f docker-compose.yml -f deploy/docker-compose.override.yml \
  up -d --no-deps grok2api
```

## 偏离上游的原因（勿随意合并掉）

1. **容器名后缀** `-up`：与宿主机上其它实例共存，便于灰度切换。
2. **端口绑回环**：宿主机 ufw 放行 39000-40000 整段，绑 `0.0.0.0` 会把管理面板直接暴露公网。
   `ports: !override` 必须保留——compose 对 ports 是拼接语义，不加会同时监听两个绑定。
3. **quality-guard 用预构建镜像**：部署目录无源码，不能走 `build:`。
4. **FlareSolverr 常驻**：base 里是注释状态；`shm_size: 1gb` 是 2026-10-29 OOM 事故后的硬性要求。
5. **补丁镜像**：见仓库根 `PATCHES.md`。

## 回滚

把 override 的 `image` 改回官方 tag，再 `up -d --no-deps grok2api` 即可；
数据库与卷不受影响。

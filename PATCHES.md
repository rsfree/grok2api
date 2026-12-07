# 本地补丁台账

上游：<https://github.com/chenyme/grok2api>（`origin`，只读跟踪）
基线：`v3.1.8`（2026-10-22，main 其后仅两个 README 提交）

本仓库在 `main` 之上叠加了下列本地提交，`git log --oneline` 可见。
**升级上游时必须逐条判断补丁是否仍然必需，不可无脑 rebase。**

---

## L1 — 图编辑 payload 对齐浏览器真实请求

- 提交：`fix(web): 图编辑 payload 对齐浏览器真实请求（kind + responseMetadata）`
- 来源：`rsfree/grok2api@89262a1f`（2026-10-28）
- 文件：`backend/internal/infra/provider/web/image.go` → `buildImageEditPayload()`
- 配套测试：`backend/internal/infra/provider/web/protocol_test.go`
  → `TestBuildImageEditPayloadMatchesCapturedMediaGenInputShape`
- 增补字段：

  | 字段 | 值 |
  |---|---|
  | `kind` | `CONVERSATION_KIND_IMAGINE` |
  | `responseMetadata.modelConfigOverride.modelMap.imageEditModel` | `imagine` |

- 缺字段的后果：上游不认 `mediaGenInput.imageToImage`，退化成与输入图/prompt 均无关的默认出图。
- **必要非充分条件**：Web 图编辑要求账号为 **Super 档**。Basic 账号即使 payload 完整，
  仍会被上游静默降级成默认出图（2026-10-14 在 ai-prod 取证）。
- 上游状态：v3.1.8 仍未包含，也无相关 open PR。

### 上游自身的旁证

这不是猜的字段，上游自己在别的分支上已经用了同一形态：

| 位置 | 内容 |
|---|---|
| `web/video.go:567` | `"kind": "CONVERSATION_KIND_IMAGINE"` |
| `web/protocol_test.go` → `TestTextToVideoPayloadMatchesCapturedMediaGenInputShape` | 按真实抓包断言 video payload 必须含 `kind` 与 `responseMetadata.modelConfigOverride.modelMap` |

也就是说，上游对着「浏览器真实请求」的 shape 只补了 video 分支，`buildImageEditPayload`
这一支被漏掉。补丁只是把同一形态补齐，并未引入上游不认识的新协议。

### 配套测试为何被改

上游 `TestBuildImageEditPayloadMatchesCapturedMediaGenInputShape` 原本断言
`len(payload) == 6`，并把 `kind` / `responseMetadata` 列入「禁止泄漏的 legacy 字段」。
这与补丁直接冲突，补丁上线后该测试必然失败。

判断依据（按证据强度排序）：

1. 实测行为优先：缺这两个字段时上游退回默认出图，补上后图编辑正常（ai-prod 两轮取证）。
2. 上游自身一致：video 分支同样带 `kind` + `responseMetadata`，且其抓包测试要求必须存在。
3. 因此 image edit 测试里的「禁止」断言属于过时假设，而非协议约束。

测试改为断言 `kind` 与 `modelMap.imageEditModel` 存在，其余 legacy 字段（`temporary`、
`enableImageGeneration`、`imageGenerationCount`、`config`、`parentPostId`）仍保持禁止。

### 何时可以移除

升级前检查上游是否已修：

```bash
grep -n "CONVERSATION_KIND_IMAGINE\|imageEditModel" \
  backend/internal/infra/provider/web/image.go
```

两条都出现即可删除本补丁并回归官方镜像。

---

## 升级流程

```bash
# 1. 取上游
git fetch origin
git log --oneline HEAD..origin/main          # 先看上游改了什么

# 2. 重放本地补丁到新基线
git rebase origin/main                        # 冲突时按 PATCHES.md 逐条判断

# 3. 验证
cd backend && go build ./...                  # 必须通过
```

镜像与部署：

```bash
./deploy/build.sh                             # 产出 grok2api-patched:<日期>-<版本>
# 在服务器上改 deploy/docker-compose.override.yml 的 image，然后
docker compose -f docker-compose.yml -f deploy/docker-compose.override.yml \
  up -d --no-deps grok2api
docker exec grok2api-up cat /app/VERSION      # 期望 vX.Y.Z+rsfree.N
```

升级后必须验证的实际行为：

1. `GET /readyz` —— `billing_ledger` / `grok_build` / `model_routes` 应为 `ready`
2. Web 图生图（image edit）用 **Super 档账号** 实测一次，确认不是默认出图
3. 管理端版本号显示与 `/app/VERSION` 一致

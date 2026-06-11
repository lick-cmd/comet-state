---
name: comet-state
description: "Comet 状态回退。用 /comet-state 调用。只能将 .comet.yaml 阶段倒退（如 archive→verify、build→design、archive→open），禁止跨阶段前进（如 open→archive）。用户说回退 comet 阶段、撤销归档、重新做设计/构建/验证时必须使用本 skill。"
---

# Comet 状态回退（State Rollback）

本 skill **只做状态倒退**，不做阶段前进。正常推进流程请用 `/comet` 及各阶段 skill。

## 核心约束

1. **只能回退**：目标阶段必须早于当前阶段（open < design < build < verify < archive）
2. **禁止前进**：不能用本 skill 从 open 跳到 archive、design 或 build
3. **禁止用 transition 回退**：`comet-state.sh transition` 只有前进事件；回退用 `set` 或 bundled `comet-rollback.sh`
4. **必须确认**：执行前向用户说明当前阶段、目标阶段、将清空的字段，获得明确同意

## 何时触发

- 用户要求回退 Comet / OpenSpec change 的阶段
- 归档后想重新验证、继续开发或完全重来
- build 阶段发现设计有误，需回到 design
- verify 阶段想回到 build（用户主动回退，区别于 verify-fail 阻塞点）
- 误操作推进了 phase，需修正 `.comet.yaml`

## 阶段顺序

```
full:    open → design → build → verify → archive
hotfix:  open ─────────→ build → verify → archive
tweak:   open ─────────→ build → verify → archive
```

## 快速执行

### Step 0: 定位脚本

```bash
COMET_ENV="${COMET_ENV:-$(find . "$HOME"/.*/skills "$HOME/.config" "$HOME/.gemini" -path '*/comet/scripts/comet-env.sh' -type f -print -quit 2>/dev/null)}"
if [ -z "$COMET_ENV" ]; then
  echo "ERROR: comet-env.sh not found. Ensure the comet skill is installed." >&2
  return 1
fi
. "$COMET_ENV"
```

`COMET_STATE` 指向 `comet/scripts/comet-state.sh`。本 skill 的 rollback 脚本位于同级 `comet-state/scripts/comet-rollback.sh`。

### Step 1: 读取当前状态

```bash
CHANGE=<change-name>
bash "$COMET_STATE" get "$CHANGE" phase
bash "$COMET_STATE" get "$CHANGE" workflow
bash "$COMET_STATE" get "$CHANGE" archived
```

若 change 已归档，目录可能在 `openspec/changes/archive/YYYY-MM-DD-<name>/`。

### Step 2: 确认目标阶段

向用户确认目标（只能是以下之一）：

| 目标 | 适用 workflow | 之后调用 |
|------|---------------|----------|
| open | 全部 | `/comet-open` 或 `/comet` |
| design | 仅 full | `/comet-design` |
| build | 全部 | `/comet-build` |
| verify | 全部 | `/comet-verify` |

**校验规则**：
- 目标阶段必须 **严格早于** 当前 phase
- hotfix/tweak 不能回退到 design（无此阶段）
- archive 不是回退目标，只是可回退的**来源**阶段

详细字段重置见 `references/rollback-matrix.md`。

### Step 3: 预览（推荐）

```bash
ROLLBACK="${ROLLBACK:-$(find . "$HOME"/.*/skills -path '*/comet-state/scripts/comet-rollback.sh' -type f -print -quit 2>/dev/null)}"
bash "$ROLLBACK" "$CHANGE" <target-phase> --dry-run
```

### Step 4: 执行回退

**推荐**：使用 bundled 脚本（含阶段校验、字段重置、归档目录还原）：

```bash
bash "$ROLLBACK" "$CHANGE" <target-phase>
```

**手动**（仅当脚本不可用时）：按矩阵逐字段 `set`：

```bash
# 示例：archive → open
bash "$COMET_STATE" set "$CHANGE" phase open
bash "$COMET_STATE" set "$CHANGE" archived false
bash "$COMET_STATE" set "$CHANGE" design_doc null
bash "$COMET_STATE" set "$CHANGE" plan null
bash "$COMET_STATE" set "$CHANGE" build_mode null
bash "$COMET_STATE" set "$CHANGE" isolation null
bash "$COMET_STATE" set "$CHANGE" verify_mode null
bash "$COMET_STATE" set "$CHANGE" verify_result pending
bash "$COMET_STATE" set "$CHANGE" verification_report null
bash "$COMET_STATE" set "$CHANGE" branch_status pending
bash "$COMET_STATE" set "$CHANGE" verified_at null
bash "$COMET_STATE" set "$CHANGE" handoff_context null
bash "$COMET_STATE" set "$CHANGE" handoff_hash null
bash "$COMET_STATE" set "$CHANGE" direct_override false
```

若 change 在 archive 目录，需先将目录移回活跃位置：

```bash
mv openspec/changes/archive/YYYY-MM-DD-"$CHANGE" openspec/changes/"$CHANGE"
```

### Step 5: 验证入口条件

```bash
bash "$COMET_STATE" check "$CHANGE" <target-phase>
```

若有 FAIL 项，告知用户哪些文件/字段需补齐或手动处理。`.comet.yaml` 回退成功但 entry check 失败是预期情况（例如回退到 design 但 design_doc 仍指向旧文件）。

### Step 6: 引导下一阶段

回退完成后，调用对应 Comet 阶段 skill 继续工作，**不要**用本 skill 再次操作。

## 禁止事项

- 不要用 `transition` 尝试回退（无对应事件）
- 不要从 open 直接 set phase archive（跨阶段前进）
- 不要在用户未确认时执行回退
- 不要删除 proposal.md / tasks.md 等文件，除非用户明确要求
- 回退已归档 change 时，不要假设主 spec 已自动还原——提醒用户检查 git 历史

## 与 verify-fail 的关系

`/comet-verify` 中的 `verify-fail` 是 verify→build 的**官方前进状态机**路径，需用户在验证失败阻塞点确认。

本 skill 的 verify→build 回退是用户**主动**发起的通用回退，语义相同但入口不同。其他回退路径（如 build→design、archive→open）只有本 skill 提供。

## 参考

- 字段重置矩阵：`references/rollback-matrix.md`
- 状态读写接口：`.claude/skills/comet/scripts/comet-state.sh`
- 正常流程：`/comet` 及各阶段 skill

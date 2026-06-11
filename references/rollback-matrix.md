# Comet 状态回退矩阵

本文件定义各目标阶段的字段重置规则。回退**只能倒退**，不能跳跃前进。

## 阶段顺序

```
open → design → build → verify → archive
         ↑ hotfix/tweak 跳过 design，open 后直接 build
```

阶段权重（用于校验）：open=1, design=2, build=3, verify=4, archive=5

**允许**：target_rank < current_rank  
**禁止**：target_rank >= current_rank（含 open→archive 等跨阶段前进）

## 回退目标与字段重置

### → open

从任意更晚阶段回到开启阶段，清空后续阶段产物引用：

| 字段 | 值 |
|------|-----|
| phase | open |
| archived | false |
| design_doc | null |
| plan | null |
| build_mode | null |
| isolation | null |
| verify_mode | null |
| verify_result | pending |
| verification_report | null |
| branch_status | pending |
| verified_at | null |
| handoff_context | null |
| handoff_hash | null |
| direct_override | false |

**不删除**磁盘上的 proposal.md、design.md、tasks.md、plan 文件、design doc 文件——只清空 `.comet.yaml` 中的引用。用户如需重做，手动编辑或删除对应文件。

完成后调用 `/comet-open` 或 `/comet`。

### → design（仅 workflow=full）

| 字段 | 值 |
|------|-----|
| phase | design |
| archived | false |
| plan | null |
| build_mode | null |
| isolation | null |
| verify_mode | null |
| verify_result | pending |
| verification_report | null |
| branch_status | pending |
| verified_at | null |
| direct_override | false |

**保留** design_doc、handoff 字段（design 阶段产物仍在）。

hotfix/tweak **不能**回退到 design（该 workflow 无 design 阶段），应回退到 open。

完成后调用 `/comet-design`。

### → build

| 字段 | 值 |
|------|-----|
| phase | build |
| archived | false |
| verify_result | pending |
| verification_report | null |
| branch_status | pending |
| verified_at | null |

**保留** design_doc、plan、build_mode、isolation（若需重新选择执行方式，可额外清空 build_mode/isolation）。

完成后调用 `/comet-build`。

### → verify

| 字段 | 值 |
|------|-----|
| phase | verify |
| archived | false |
| verify_result | pending |
| verification_report | null |
| branch_status | pending |
| verified_at | null |

完成后调用 `/comet-verify`。

## 从 archive 回退

归档后 change 位于 `openspec/changes/archive/YYYY-MM-DD-<name>/`，且 `archived: true`。

回退步骤（`comet-rollback.sh` 自动处理）：

1. 将目录移回 `openspec/changes/<name>/`
2. 设置 `archived: false` 及目标 phase 相关字段

**警告**：回退不会自动撤销 delta spec 同步到主 spec 的内容，也不会撤销 design doc / plan 上的 archived 元数据标注。若已同步主 spec，需人工评估是否 revert git 提交。

## 常用场景速查

| 当前 | 目标 | 典型意图 |
|------|------|----------|
| archive | verify | 归档后想重新验证 |
| archive | build | 归档后想继续改代码 |
| archive | open | 完全重来（保留 change 目录） |
| verify | build | 验证失败，回到构建（等同 verify-fail 的语义，但由用户主动触发） |
| build | design | 计划/实现方向错了，重做设计 |
| build | open | hotfix/tweak 想重做 proposal |
| design | open | 提案阶段重来 |

## 与 transition 的区别

| 机制 | 方向 | 用途 |
|------|------|------|
| `comet-state.sh transition` | 仅前进 | 正常 Comet 流程 |
| `comet-state.sh set` / `comet-rollback.sh` | 仅后退 | 本 skill |

`verify-fail` 事件是唯一的「官方」后退转换（verify→build），但仍需用户决策。本 skill 提供更灵活的多阶段回退。

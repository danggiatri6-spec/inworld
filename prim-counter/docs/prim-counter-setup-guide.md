# InRealm Parcel Prim Counter（超 Prim 自动切换 No-Rez 角色）部署指南

## 工作原理
1. **每块地放置 1 个 Prim Counter**：定时调用 `llGetParcelPrimOwners(llGetPos())` 统计地块上每个 Avatar 名下的 Prim 占用，并签名上报给后端 `POST /api/v1/sl/prim-report`。
2. **租客 + 朋友合并计费**：后端自动把每个活跃租约的**主租客（`tenant_uuid`）+ 所有受邀朋友（`co_tenants`）**的 Prim 占用相加，与该房源的 `prim_allowance` 比对。
3. **超限自动禁 Rez**：一旦合计超过 `prim_allowance`，后端立即通知 Group Bot 将主租客与所有朋友移入**禁止 Rez 物品的 Group Role（`no_rez_role_uuid`）**，同时由 Prim Counter 向他们发送 IM 警告。
4. **清理后自动恢复**：当租客或朋友删除多余物品、合计 Prim 降回 `prim_allowance` 以内时，下一次扫描会自动通知 Group Bot 将他们移回正常 Tenant Role 并发送恢复通知。

## 部署步骤
1. 在 SL 群组（Group）中新建一个名为 `No-Rez (Over Limit)` 的 Role，取消勾选 **Create Objects / Rez Objects** 权限，复制该 Role 的 UUID 填入 Web 后台 `6. Group Bot` 的「默认超 Prim 禁 Rez Role UUID」（或按房源单独填写）。
2. 在目标地块上 Rez 一个 Prim，放入 `inrealm_prim_counter_config` Notecard（填写 `API_BASE` 与 `SHARED_SECRET`）和 `inrealm_prim_counter.lsl`。
3. **重要**：如果地块归属 Group（组群地），必须将该 Prim Counter **Deed 给土地组群**，否则 SL 引擎不会返回 `llGetParcelPrimOwners` 数据。

## 租约期满立即 Return 全部物品
- 当租约期满（超过房源设定的 `grace_hours`，若设为 `0` 则到点立刻生效）或房东在后台点击 **退租·踢群·Return** 时：
  1. 后端同时触发 **Group Bot 全员踢出群** 与 **ObjectReturnTask 立即入队**（包含主租客与所有受邀朋友）。
  2. 地块上的 `inrealm_prim_counter.lsl` 在下一次轮询（默认 15 秒）收到 `pending_returns` 后，立即对列表中的每个 Avatar 执行 `llReturnObjectsByOwner(targetAv, OBJECT_RETURN_PARCEL)` 并发送 IM 通知。
  3. **防误删保护**：如果某位租客或朋友在**同一块地（相同 `parcel_uuid`）**上还持有另一份有效租约，后端会自动将该成员标记为 `skipped` 不执行 Return。

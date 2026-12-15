# InRealm Skybox Scene Rezzer Box + InRealm2 配套联动部署指南

## 核心特性
- **精确 3D 立方体 Skybox 感应（AABB）**：仅当 Avatar 处于 `BOX_HALF_SIZE` 定义的精确 Skybox 范围内时才 Rez 场景，无人超过 `DEREZ_DELAY`（默认 30 秒）自动 Derezz 省 Prim。
- **与 InRealm2 云端场景双向配套联动**：
  1. 在 **Owner 前端管理系统**（`5. Gateways & Regions` -> `Rezz Box ↔ InRealm Scene 配套映射`）中配置每条 `Rezz Box 场景物体名` 对应的 `InRealm2 云端 Scene`。
  2. **网页端切换 → SL 自动换物体**：在前端点击某条配套映射的 **Activate 切换**，后端切换 `RegionBinding.scene_id`，SL Rezz Box 在下一次轮询（默认 15 秒内）自动切换并 Rez 对应物体。
  3. **SL 内切换 → 云端自动换场景**：玩家在 SL 点击 Rezz Box 选择场景后，LSL 自动调用 `POST /api/v1/sl/rezzer-sync`，后端立刻将对应 `RegionBinding` 切换为配套云端场景，SL Hybrid Viewer 热刷新同步呈现。

## 搭建步骤
1. 给每个 SL 场景根物体放入 `inrealm_scene_anchor.lsl` 后收回背包，全部拖入 Rezz Box。
2. 在 Rezz Box 放入 `inrealm_rezzer_config` Notecard，填入 `INREALM_API_BASE`、`INREALM_GATEWAY_TOKEN` 与 `INREALM_BINDING_ID`（留 0 则按 Region/Parcel 自动匹配）。
3. 放入 `inrealm_scene_rezzer.lsl`，在 Owner 控制台配置好配套映射即可双向联动。

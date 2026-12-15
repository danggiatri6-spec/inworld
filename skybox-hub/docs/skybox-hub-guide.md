# InRealm All-in-One Skybox Hub（Sensor + Rezzer + Security 三合一）部署指南

本模块将 **3D 范围感应器（Sensor）**、**多场景生成盒（Rezzer）** 与 **安保球（Security Orb）** 合并为**单个 Prim / 单个核心脚本**，共享同一次 `llGetAgentList` 空间扫描，零重复消耗且天然联动。

## 核心联动机制
1. **共享精确 3D AABB 立方体边界**：以 `BOX_CENTER_OFFSET` 为中心、`BOX_HALF_SIZE` 为半长宽高，避免上下层 Skybox 互相误触或误踢邻居。
2. **安保优先拦截 + 省 Prim 防误触**：
   - 未授权访客进入 Skybox 范围时，立刻触发倒计时警告（默认 15 秒），超时执行 `teleport_home` / `eject`。
   - 开启 `REZ_FOR_AUTHORIZED_ONLY=1` 时，未授权闯入者**不会**触发场景 Rez；只有房东、RentalBox 租客/合租人或白名单访客进入才会自动 Rez 场景，离开 30 秒后自动 Derezz。
3. **双云端自动同步**：
   - **RentalBox 联动**：定时拉取 `/api/v1/sl/access-list`，租客付款即自动获得安保白名单 + 场景切换与加访客权限，到期退租自动撤销。
   - **InRealm2 配套联动**：与 `/api/v1/sl/rezzer-sync` 双向同步，SL 内切场景或 Owner 网页端点击 `Activate` 均自动联动另一端。

## 搭建步骤
1. 给每个要生成的场景根物体放入 `inrealm_scene_anchor.lsl` 后收回背包。
2. Rez 一个控制台 Prim（如墙面面板或水晶球），将所有场景物体拖入 Contents。
3. 新建 Notecard 命名为 `inrealm_skybox_hub_config`，粘贴 `inrealm_skybox_hub_config.notecard` 内容并按需填写范围与云端参数。
4. 放入 `inrealm_skybox_hub.lsl` 即可运行。
   - **注意**：若土地归属 Group（组群地），需将该控制台物体 `Deed` 给对应土地组群或确保房东拥有土地驱离权限，否则 SL 引擎会限制 `llTeleportAgentHome` / `llEjectFromLand`。

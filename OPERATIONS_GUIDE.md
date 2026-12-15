# InRealm2 × Second Life In-World 全流程操作手册

本手册涵盖 **InRealm2 云端系统 + 出租系统（RentalBox）+ 群组机器人（Group Bot）+ 地块配额监控（Prim Counter）+ 三合一天空盒中枢（Skybox Hub：Sensor + Rezzer + Security）** 的完整搭建、配置、日常运营与故障排查流程。

---

## 目录

1. [系统全景与仓库分工](#1-系统全景与仓库分工)
2. [阶段一：Second Life 群组与云端服务初始化](#2-阶段一second-life-群组与云端服务初始化)
3. [阶段二：配置 Group Bot 群组机器人](#3-阶段二配置-group-bot-群组机器人)
4. [阶段三：房源建档与 Rental Box（出租盒）部署](#4-阶段三房源建档与-rental-box出租盒部署)
5. [阶段四：每块地部署 Prim Counter（超限限权 + 24h 返还 + 到期全返）](#5-阶段四每块地部署-prim-counter超限限权--24h-返还--到期全返)
6. [阶段五：部署 Skybox Hub（Sensor + Rezzer + Security 三合一）与 InRealm2 场景联动](#6-阶段五部署-skybox-hubsensor--rezzer--security-三合一与-inrealm2-场景联动)
7. [阶段六：租客日常全生命周期操作流](#7-阶段六租客日常全生命周期操作流)
8. [阶段七：端到端验收清单与常见排障](#8-阶段七端到端验收清单与常见排障)

---

## 1. 系统全景与仓库分工

| 仓库 / 目录 | 核心职责 | 默认端口 / 运行位置 |
|---|---|---|
| `inrealm2back`（根目录） | InRealm2 云端场景、Gateway 心跳监控、RegionBinding 热更新、Rezz Box 配套映射 | `uvicorn`（默认 `8000`） |
| `inrealm2back/rentalbox/backend` | 出租系统后端：房源、租约、L$ 幂等账本、Extra Prims 按小时报价、Group Bot 调度、Return 任务队列 | `uvicorn`（默认 `8010`） |
| `inrealm2front`（`web/owner` & `web/viewer`） | InRealm2 创作者控制台（心跳监控、多图层编辑、Rezz Box 配套切换）与 Web 3D 预览器 | 静态托管 / `serve_local.py` |
| `inrealm2front/rentalbox/frontend` | 房东出租管理后台（仪表盘、房源、租约、流水、SL 模拟器、Group Bot 配置、Return 队列） | `serve_local.py`（默认 `5178`） |
| `inworld`（本仓库） | SL 实机全部 LSL 脚本与 Notecard：`rentalbox/`、`prim-counter/`、`skybox-hub/`、`rezzbox/` | Second Life 实机 Prim 内 |
| `sl-hybrid-viewer` | 支持 InRealm Parcel 模式的定制版 SL 客户端 | 本地 Windows / macOS |

---

## 2. 阶段一：Second Life 群组与云端服务初始化

### 2.1 在 Second Life 中准备土地群组与角色（Group & Roles）
1. 创建一个专门用于出租地块的 SL Group（例如 `InRealm Skybox Tenants`），并将你的出租地块设为该 Group 所有（或关联至该 Group）。
2. 在该 Group 内创建两个关键角色（Role），并记录各自 UUID：
   * **正常租客角色（`Tenant`）**：勾选 **Create Objects / Rez Objects**、**Set Home** 等正常居住权限。
   * **超限禁 Rez 角色（`No-Rez Over Limit`）**：**取消勾选 Create Objects / Rez Objects**，用于租客及朋友 Prim 超限时临时降权限制继续放物品。
3. 将你的 Group Bot 账号（如 PikkuBot / SmartBots / Corrade 机器人账号）加入该 Group，并赋予其 **Invite People**、**Eject Members**、**Assign/Remove Roles** 权限。

### 2.2 启动云端后端与前端服务
> **注意**：Second Life 的 `llHTTPRequest` 必须访问公网可达的 HTTPS 地址。本地联调请使用 Cloudflare Tunnel / ngrok 将 `8000` 与 `8010` 端口映射为公网 HTTPS。

```bash
# 1. 启动 InRealm2 主后端（端口 8000）
cd inrealm2back
alembic upgrade head
uvicorn backend.app.main:app --host 0.0.0.0 --port 8000

# 2. 启动 RentalBox 出租后端（端口 8010）
cd inrealm2back/rentalbox/backend
cp .env.example .env   # 修改 RENTAL_ADMIN_API_KEY 与 RENTAL_SL_SHARED_SECRET
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8010

# 3. 启动前端控制台
cd inrealm2front/rentalbox/frontend
python serve_local.py  # 访问 http://127.0.0.1:5178
```

---

## 3. 阶段二：配置 Group Bot 群组机器人

1. 打开 RentalBox 管理后台（`http://127.0.0.1:5178`），在左侧输入 `Backend API Base` 与 `Admin API Key` 点击 **连接并同步**。
2. 进入 **`6. Group Bot 群组机器人`** 页面，填写以下配置：
   * **Provider**：选择 `pikkubot` / `smartbots` / `corrade` / `webhook`（本地无实机联调可先用 `mock`）。
   * **Bot HTTP Endpoint URL** & **Bot Name**：填入对应机器人服务的接口地址与名称。
   * **API Key / Bot Secret**：填入机器人鉴权密钥。
   * **默认 SL Group UUID**：填入第 2.1 步准备的土地群组 UUID。
   * **默认正常 Tenant Role UUID**：填入允许 Rez 的角色 UUID。
   * **默认超 Prim 禁 Rez Role UUID**：填入禁止 Rez 的角色 UUID。
   * 勾选 **启用 Group Bot 自动邀请与到期踢群**，点击 **保存 Group Bot 配置**。
3. 点击 **发送测试入群邀请**，输入你自己的 Avatar UUID，确认 SL 客户端收到群组邀请弹窗且下方任务日志显示 `sent`。

---

## 4. 阶段三：房源建档与 Rental Box（出租盒）部署

### 4.1 提取地块元数据（可选助手）
在目标地块上 Rez 一个临时 Prim，放入 `rentalbox/sl-inworld/inrealm_landlord_hud_helper.lsl`，点击它即可在聊天栏输出当前 **Region Name**、**Parcel UUID**、**Prim 上限** 与 **SLURL**。

### 4.2 在 Web 后台新建房源
进入 **`2. 房源与 Rental Box`**，填写：
* **Unit Code**：唯一编码（如 `SKY-101`）。
* **周租金（L$）**、**基础 Prim 配额（`prim_allowance`）**。
* **逾期宽限期（`grace_hours`）**：填 `0` 表示**租约一到点立刻踢群并 Return 全部物品**；填 `24` 表示给 24 小时续费宽限。
* **SL Group UUID / Normal Role / No-Rez Role**：留空则自动继承 Group Bot 默认配置。
* **租客最多邀请朋友数（`max_co_tenants`）**：例如 `5`。
* **Extra Prim 单价（L$/个/周）**：例如 `1.0` 或 `2.0`。
* **超限自动 Return 宽限（小时）**：默认 `24`。

点击 **创建房源** 后，在房源列表中点击 **复制 Notecard**。

### 4.3 在 SL 中部署 Rental Box
1. 在房源门口或大厅 Rez 一个出租盒 Prim。
2. 新建 Notecard 命名为 `inrealm_rental_config`，粘贴刚才复制的配置（确保 `API_BASE` 为公网 HTTPS、`SHARED_SECRET` 与后端一致），拖入盒内。
3. 拖入 `rentalbox/sl-inworld/inrealm_rental_box.lsl`。
4. 弹出 **`PERMISSION_DEBIT`** 权限提示时点击 **Grant**（仅用于在无效付款或房源已被占时自动退款）。
5. **验收**：盒子上方出现绿色浮字 `FOR RENT: ...`，且 Web 后台该房源的 Box 状态变为绿点 **在线**。

---

## 5. 阶段四：每块地部署 Prim Counter（超限限权 + 24h 返还 + 到期全返）

**每块独立 Parcel 只需放置 1 个 Prim Counter**，即可同时监控该地块上所有出租房源。

### 5.1 部署步骤
1. 在目标地块角落（或地下隐藏处）Rez 一个 Prim。
2. 新建 Notecard 命名为 `inrealm_prim_counter_config`，参考 `prim-counter/sl-inworld/inrealm_prim_counter_config.notecard` 填入：
   ```text
   API_BASE=https://your-rental-api.example.com
   SHARED_SECRET=你的密钥
   SCAN_INTERVAL=15.0
   ```
3. 将 Notecard 与 `prim-counter/sl-inworld/inrealm_prim_counter.lsl` 拖入该 Prim。
4. **关键步骤（组群地必做）**：如果地块归属 Group，必须打开物体编辑窗 → General → 设为对应土地 Group 并点击 **Deed**，否则 SL 引擎不会授权 `llGetParcelPrimOwners` 与 `llReturnObjectsByOwner`。

### 5.2 自动执行规则说明
* **合并计费**：每 15 秒扫描一次地块上所有 Avatar 的 Prim 占用，后端将每个活跃租约的 **主租客 + 所有受邀朋友** 的 Prim 相加，对比 `基础配额 + 已购 Extra Prims`。
* **超限立即禁 Rez**：一旦超出限额，后端立刻通知 Group Bot 将主租客与所有朋友移入 **No-Rez Role**，同时由 Prim Counter 发送 IM 警告。
* **超限 24 小时优先 Return 朋友物品**：若持续超限达到 `prim_return_grace_hours`（默认 24 小时），后端计算超出量 `excess`，**优先按占用从高到低筛选受邀朋友**加入 `return_targets` 执行 `llReturnObjectsByOwner`；仅当所有朋友物品返还后仍不足以覆盖超限量时，才返还主租客物品。
* **降回限额自动恢复**：租客删除多余物品或购买 Extra Prims 使占用 ≤ 限额后，下一次扫描（或付款瞬间）自动通知 Group Bot 恢复正常 Tenant Role。
* **租约期满立即 Return 所有物品**：租约到期（超过 `grace_hours`）或房东点击 **退租·踢群·Return** 时：
  1. Group Bot 立刻将主租客与所有朋友踢出群；
  2. 后端写入 `ObjectReturnTask` 队列，Prim Counter 在下一次扫描（≤15 秒）立即执行 `llReturnObjectsByOwner` 返还主租客及全部朋友在该地块的所有物品；
  3. **防误删保护**：若某人在同一块地还租有其他有效房源，系统会自动跳过该成员不误踢、不误 Return。

---

## 6. 阶段五：部署 Skybox Hub（Sensor + Rezzer + Security 三合一）与 InRealm2 场景联动

每个 Skybox 放置 1 个三合一中枢 Prim，即可同时实现 **3D 感应省 Prim + 多场景切换 + 安保球防闯入 + InRealm2 云端场景配套联动**。

### 6.1 准备可自动销毁的 SL 场景物体
1. 将每个要放进 Rezz Box 的 SL 场景（Linkset）拖出地面。
2. 将 `skybox-hub/sl-inworld/inrealm_scene_anchor.lsl` 放入该场景的 **根物体（Root Prim）** 中。
3. 收回背包（Take），注意记录准确的物体名称（如 `SL_Island_Base`、`SL_Starry_Loft`）。

### 6.2 在 Skybox 内搭建三合一中枢
1. 在 Skybox 内 Rez 一个控制台 Prim，将所有打包好的场景物体拖入 Contents。
2. 新建 Notecard 命名为 `inrealm_skybox_hub_config`，复制 `skybox-hub/sl-inworld/inrealm_skybox_hub_config.notecard` 并按实际填写：
   * **Sensor 范围**：`BOX_HALF_SIZE=<24.0, 24.0, 15.0>`（半长/半宽/半高）、`BOX_CENTER_OFFSET`、`DEREZ_DELAY=30.0`、`REZ_FOR_AUTHORIZED_ONLY=1`。
   * **InRealm2 云端联动**：`INREALM_API_BASE`、`INREALM_GATEWAY_TOKEN`、`INREALM_BINDING_ID`（填 0 则按 Region + Parcel 自动匹配）。
   * **Security 与 RentalBox 联动**：`SECURITY_ENABLED=1`、`SECURITY_ACTION=teleport_home`、`SECURITY_WARN_SECONDS=15`，并填入 `RENTAL_API_BASE`、`RENTAL_UNIT_CODE`、`RENTAL_SHARED_SECRET`。
3. 放入 `skybox-hub/sl-inworld/inrealm_skybox_hub.lsl`。
4. **组群地提醒**：若需启用 `teleport_home` / `eject` 驱离功能，组群地需将该控制台 Deed 给土地 Group。

### 6.3 在 Owner 前端配置 Rezz Box ↔ InRealm2 场景配套映射
1. 打开 InRealm2 Owner 控制台（`web/owner/index.html`）→ 进入 **`5. Gateways & Regions`**。
2. 确认顶部 **Gateway 心跳状态栏** 显示绿灯在线，且下方已创建对应 Region / Parcel 的 `Region Binding`（支持点击 **Edit** 热改 `anchor_z` 高度与 `hide_outside_parcel`）。
3. 滚动到底部 **`Rezz Box ↔ InRealm Scene 配套映射（双向联动）`** 卡片：
   * 选择目标 `Region Binding`；
   * 填写 Rezz Box 内的 SL 场景物体名（如 `SL_Starry_Loft`）；
   * 下拉选择配套的 InRealm2 云端场景，点击 **保存配套映射**。
4. **双向联动效果**：
   * 在网页端点击某条映射的 **Activate 切换** → 云端立即切换场景，SL Skybox Hub 在 15 秒内自动同步换出对应 SL 物体。
   * 租客在 SL 点击 Skybox Hub → **Select Scene** 切换物体 → LSL 立刻通知云端切换对应 `RegionBinding.scene_id`，SL Hybrid Viewer 自动热刷新呈现配套云端场景。

---

## 7. 阶段六：租客日常全生命周期操作流

1. **租房入住**：租客右键点击 Rental Box 支付 L$（1周 / 2周 / 4周快捷按钮）→ 后端幂等入账 → Group Bot 自动发出入群邀请 → Skybox Hub 60 秒内自动把租客加入安保白名单与场景切换权限。
2. **邀请朋友合租**：租客左键点击 Rental Box → **Invite Friend** → 输入朋友 Avatar UUID → 后端校验人数上限 → Group Bot 自动向朋友发群邀，Skybox Hub 自动放行该朋友（若错过弹窗，点击 **Group Invite** 随时重发）。
3. **进入 Skybox 体验**：
   * 授权人员进入精确 3D 范围 → 4 秒内自动 Rez 当前选定场景；
   * 陌生人闯入 → 不触发 Rez，收到 15 秒倒计时警告，超时自动遣返回家；
   * 全员离开超过 30 秒 → 自动 Derezz 释放 Prim。
4. **按小时购买 Extra Prims**：
   * 租客或任意合租朋友（共享人）左键点击 Rental Box → **Buy Extra Prims** → 输入需要的数量（如 `50`）；
   * 后端按租约剩余小时数精确报价：$	ext{L\$} = \max\left(1,\ \left\lceil 	ext{数量} 	imes 	ext{单价} 	imes rac{	ext{剩余小时}}{168} 
ight
ceil
ight)$；
   * 盒子将快捷支付按钮更新为精确金额，租客或共享人 15 分钟内付款即可即时生效；若此前因超限被禁 Rez 且扩容后已达标，Group Bot 立刻恢复其正常角色。
5. **租约期满退场**：
   * 到达 `expires_at + grace_hours` 后，Group Bot 将主租客与所有朋友一起踢出群；
   * Prim Counter 在 15 秒内立即 Return 主租客及全部朋友在该地块的所有物品；
   * Rental Box 自动恢复绿字 `FOR RENT` 状态等待下一位租客。

---

## 8. 阶段七：端到端验收清单与常见排障

### 8.1 实机验收 Checklist
- [ ] **后端自动化测试通过**：在 `rentalbox/backend` 运行 `python -m unittest tests/test_rental_e2e.py -v` 全绿。
- [ ] **Rental Box 联调**：付款入账、重复 `tx_id` 幂等、他人无法抢租、Group Bot 收到入群邀请。
- [ ] **朋友与 Extra Prims**：租客邀请朋友入群成功；共享人报价并购买 Extra Prims 成功且配额立即增加。
- [ ] **Prim Counter 限权与返还**：超限后切入 No-Rez Role；超限满 24h 优先 Return 朋友物品；租约到期后立即踢群并 Return 全员物品。
- [ ] **Skybox Hub 三合一**：有人进入 5 秒内 Rez、无人 30 秒 Derezz；陌生人 15 秒被遣返；网页端 Activate 与 SL 端切场景双向同步。

### 8.2 常见问题速查
| 现象 | 常见原因 | 解决方法 |
|---|---|---|
| Rental Box 显示 `Sync Error (401)` | Notecard 的 `SHARED_SECRET` 与后端不一致，或服务器时间偏差 > 300 秒 | 核对 `.env` 中的 `RENTAL_SL_SHARED_SECRET` 并校准服务器 NTP 时间 |
| Prim Counter 无法统计或无法 Return 物品 | 地块归属 Group，但 Prim Counter 未 Deed 给组群 | 编辑物体 → 设组群 → 点击 **Deed** |
| Skybox Hub 警告后无法踢人 | 组群地未 Deed，或物体所有者无土地驱离权限 | 将 Skybox Hub Deed 给土地 Group |
| Group Bot 任务日志显示 `skipped` | 未配置 `group_uuid`，或该成员在同群还有另一份有效租约 | 检查 `6. Group Bot` 默认 Group UUID；防误踢跳过属正常保护行为 |
| 网页端切场景后 SL 没换物体 | Rezz Box 内不存在同名物体，或 `INREALM_GATEWAY_TOKEN` 未填 | 确保前端填写的物体名与 Rezz Box 内物品名**完全一致**（区分大小写） |

---

## 9. 垂直批量自我复制部署（放好第 1 层后自动复制到指定高度并改编号）

如果你要在一块地上垂直叠放多层 Skybox（例如从 Z=500m 开始，每 100m 放一层，共 10 层），**不需要手动飞到高空逐个摆放和改 Notecard**，按以下 3 步即可一键完成：

### 步骤 1：制作模板物体并放入第 1 层 Master 盒子
1. **Rental Box**：
   - 先做好第 1 层 Rental Box（里面含 `inrealm_rental_config` 与 `inrealm_rental_box.lsl`），将其复制一份收回背包并重命名为 **`InRealm_RentalBox_Template`**。
   - 把 `InRealm_RentalBox_Template` 拖进第 1 层 Master Rental Box 的 Contents 中（注意模板本身里面不要再放模板，避免递归）。
2. **Skybox Hub / Rezzer**：
   - 先做好第 1 层 Skybox Hub（含所有打包好的场景物体、`inrealm_skybox_hub_config` 与 `inrealm_skybox_hub.lsl`），复制一份收回背包并重命名为 **`InRealm_SkyboxHub_Template`**。
   - 把 `InRealm_SkyboxHub_Template` 拖进第 1 层 Master Skybox Hub 的 Contents 中（脚本会自动把该模板排除在场景菜单之外）。

### 步骤 2：在前端填写总个数与高度差
1. 打开 RentalBox 管理后台 → **`2. 房源与 Rental Box`** → 找到 **`垂直批量自我复制部署`** 卡片。
2. 选择第 1 层起始房源（如 `SKY-101`），填写：
   - **第 1 个 Skybox Landmark (SLURL)**（例如 `http://maps.secondlife.com/secondlife/Halosaur/128/128/500`，也支持 `secondlife://...` 或 `Halosaur/128/128/500`）：系统会根据高度差**自动算出每一层 Skybox 对应的 Landmark**（如 `.../600`、`.../700`、`.../800`）并实时预览；
   - **总个数**（例如 `5`，包含第 1 层，将自动复制 `SKY-102`、`SKY-103`、`SKY-104`、`SKY-105`）；
   - **层间高度差**（例如 `100` 米，支持正数向上叠放或负数向下叠放）；
   - 可选填写 **InRealm2 起始 Binding ID**（自动为每层递增分配 `binding_id`）。
   - 后续租客在 Rental Box 付款入住或点击 **Status Info** 时，Rental Box 会自动通过 IM 发送其专属 Skybox 的可点击 Landmark 链接，一键传送到对应高度的 Skybox。
3. 点击 **一键建档并下发自我复制指令**。

### 步骤 3：自动复制、瞬移升空与永久编号持久化
- 第 1 层 Master Rental Box 与 Master Skybox Hub 会在下一次轮询（≤30 秒）拉取 `GET /api/v1/sl/deploy-commands`。
- 两个 Master 盒子依次 Rez 克隆体，并通过私密频道下发 `INIT_CLONE` 指令：
  1. 克隆体自动执行 `llSetRegionPos` 瞬移至精确高度 `Z0 + i × 高度差`（突破 LSL `llRezAtRoot` 10 米限制，直达 4096 米）；
  2. **按 Region 从最低层 `#1` 自动命名**：例如 Region 为 `AAA` 时，最低第 1 层自动命名为 `AAA #1`（物体名 `Rental Box AAA #1`、`Rezzer AAA #1`），上面一层自动命名为 `AAA #2`（`Rental Box AAA #2`、`Rezzer AAA #2`），依次类推；
  3. 自动将新编号写入 `Object Description`（如 `UNIT=SKY-102;BINDING=12`），**即使脚本重置或 Region 重启也永久保持新编号，绝不退回模板编号**；
  4. 立刻向后端发送心跳，Web 后台所有楼层全部亮绿灯上线。

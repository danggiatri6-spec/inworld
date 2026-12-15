# InRealm2 Second Life In-World 资产与脚本库 (`inworld`)

本仓库包含与 `inrealm2back`、`inrealm2front` 及 `sl-hybrid-viewer` 配套运行的全部 Second Life In-World LSL 脚本、Notecard 配置模板与操作手册。

## 完整操作流程手册
请直接阅读根目录总手册：**[`OPERATIONS_GUIDE.md`](./OPERATIONS_GUIDE.md)**（涵盖从 SL 群组建立、Group Bot 配置、Rental Box、Prim Counter 到 Skybox Hub 三合一与 InRealm2 云端联动的全部步骤）。

## 模块目录
- **`rentalbox/`**：出租盒主脚本（收款、动态按钮、自动退款、租客邀朋友、按小时买 Extra Prims）、门禁控制器、地块信息提取助手与 API/架构文档。
- **`prim-counter/`**：每块地 1 个的 Prim 配额监控脚本（合并统计租客+朋友占用、超限通知 Group Bot 移入 No-Rez Role、超限 24h 优先 Return 朋友物品、租约到期立即 Return 全员物品）。
- **`skybox-hub/`**：**Sensor + Rezzer + Security 三合一**单 Prim 控制台（3D AABB 立方体感应、有人才 Rez / 无人自动 Derezz、安保驱离、RentalBox 白名单联动、InRealm2 云端场景双向配套联动）。
- **`rezzbox/`**：独立版多场景 Rezzer 与独立 Sensor 脚本（供需要拆分部署的场景使用）。

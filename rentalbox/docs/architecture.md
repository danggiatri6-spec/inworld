# 系统架构与安全设计

## 1. 核心数据流
1. **房东建档**：在 Web 控制台创建 `RentalUnit`（定义 `unit_code`、周租金 `L$`、Prim 配额、宽限期）。
2. **盒子上线心跳**：SL 内的 `inrealm_rental_box.lsl` 每 60 秒向 `/api/v1/sl/heartbeat` 上报物体 UUID、Region、Parcel UUID 与坐标；后端返回当前租约状态、快捷支付按钮金额与悬停文字（Hover Text）。
3. **L$ 支付与幂等入账**：租客右键支付 Rental Box 后，LSL `money()` 事件生成唯一 `tx_id` 并调用 `/api/v1/sl/payment`。后端校验签名、时间戳、幂等性、最低金额及租约归属后，写入 `payment_ledger` 并创建/顺延 `leases`。若后端拒绝（如房源已被他人租用），LSL 自动触发 `llGiveMoney` 退款。
4. **门禁联动**：Skybox 门锁或安全球运行 `inrealm_access_controller.lsl`，定时拉取 `/api/v1/sl/access-list`，自动放行房东、主租客及合租人（Co-Tenants）。
5. **到期与宽限期状态机**：
   - `vacant`（空置，绿字）→ 支付成功 → `occupied`（已租，蓝字）
   - 到达 `expires_at` → `grace_period`（宽限期，橙字提醒续费）
   - 超过 `expires_at + grace_hours` → `expired`，房源自动释放回 `vacant`，门禁名单自动清空。

## 2. SL In-World 安全机制
- **LSL 原生 SHA-256 签名**：使用 `llSHA256String(SHARED_SECRET + ":" + timestamp + ":" + fields...)`，无需在 LSL 中编写沉重的第三方加密库。
- **防重放窗口**：后端强制校验 `timestamp` 与服务器 UTC 时间差不超过 `RENTAL_SL_MAX_SKEW_SECONDS`（默认 300 秒）。
- **支付幂等锁**：`payment_ledger.tx_id` 设数据库唯一索引，防止 SL HTTP 重试导致重复加时。

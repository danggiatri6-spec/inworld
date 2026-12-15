# REST API 契约文档

## 管理端接口（需请求头 `X-API-Key: <RENTAL_ADMIN_API_KEY>`）
| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/health` | 健康检查 |
| GET | `/api/v1/dashboard` | 仪表盘 KPI（房源数、出租率、在线盒子、L$ 营收） |
| POST | `/api/v1/units` | 创建房源 |
| GET | `/api/v1/units` | 获取全部房源与实时盒子心跳/活跃租约 |
| PATCH | `/api/v1/units/{unit_id}` | 修改房源定价、Prim 或维护状态 |
| DELETE | `/api/v1/units/{unit_id}` | 删除房源 |
| GET | `/api/v1/leases` | 查询活跃/历史租约 |
| POST | `/api/v1/leases/sweep` | 手动触发到期与宽限期状态巡检 |
| POST | `/api/v1/leases/{lease_id}/extend` | 房东手动加时 |
| POST | `/api/v1/leases/{lease_id}/terminate` | 强制退租并释放房源 |
| GET | `/api/v1/ledger` | 查询 L$ 支付流水账本 |

## SL In-World 专属接口（需 `timestamp` + `signature`）
| 方法 | 路径 | 签名字段拼接顺序 |
|---|---|---|
| POST | `/api/v1/sl/heartbeat` | `SECRET:ts:unit_code:object_key` |
| POST | `/api/v1/sl/payment` | `SECRET:ts:unit_code:tx_id:payer_uuid:amount_linden` |
| POST | `/api/v1/sl/co-tenant` | `SECRET:ts:unit_code:actor_uuid:action:target_uuid` |
| GET | `/api/v1/sl/access-list` | `SECRET:ts:unit_code:access` |

## Group Bot 群组机器人接口（管理端 `X-API-Key`）
| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/v1/group-bot/config` | 查询当前 Group Bot 配置（Provider、默认 Group/Role UUID） |
| PUT | `/api/v1/group-bot/config` | 更新 Group Bot 配置（支持 `mock` / `pikkubot` / `smartbots` / `corrade` / `webhook`） |
| GET | `/api/v1/group-bot/tasks` | 查询全部自动拉群 (`invite`) 与到期踢群 (`eject`) 任务记录 |
| POST | `/api/v1/group-bot/tasks/{task_id}/retry` | 重试失败的邀请/踢群任务 |
| POST | `/api/v1/group-bot/test-invite` | 发送测试入群邀请 |
| POST | `/api/v1/leases/{lease_id}/co-tenants` | 后台添加合租朋友并自动发群邀请 |
| DELETE | `/api/v1/leases/{lease_id}/co-tenants/{avatar_uuid}` | 后台移除合租朋友并踢出群 |
| POST | `/api/v1/leases/{lease_id}/reinvite` | 向租客及全部合租朋友重发群组邀请 |

## SL In-World 补充接口
| 方法 | 路径 | 签名字段拼接顺序 |
|---|---|---|
| POST | `/api/v1/sl/reinvite` | `SECRET:ts:unit_code:actor_uuid:reinvite` |

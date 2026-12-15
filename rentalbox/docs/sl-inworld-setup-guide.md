# Second Life In-World Rental Box 部署指南

## 1. 准备后端公网 HTTPS 地址
Second Life 的 `llHTTPRequest` 要求目标后端可从公网访问（生产环境建议部署在带有效 SSL 证书的 HTTPS 域名，开发期可用 Cloudflare Tunnel / ngrok 暴露本地 `8010` 端口）。

## 2. 在 SL 中搭建 Rental Box
1. 在目标地块/Skybox 旁 Rez 一个 Prim（作为 Rental Box）。
2. 在 Web 控制台「2. 房源与 Rental Box」新建房源（例如 `SKY-101`），点击 **复制 Notecard**。
3. 在 SL 中新建一张名为 `inrealm_rental_config` 的 Notecard，粘贴配置并保存，拖入 Rental Box 的 Contents 中。
4. 将 `sl-inworld/inrealm_rental_box.lsl` 拖入该 Prim 的 Contents 中。
5. 弹出 `PERMISSION_DEBIT` 权限请求时点击 **Grant**（仅用于在无效付款或房源已被占时自动退还 L$ 给玩家）。
6. 观察物体上方出现绿色悬停文字 `FOR RENT: ...`，且 Web 控制台显示盒子**在线（绿点）**即部署成功。

## 3. 门禁联动（可选）
将 `sl-inworld/inrealm_access_controller.lsl` 放入门锁或 Skybox 控制器中，修改顶部 `API_BASE`、`UNIT_CODE` 和 `SHARED_SECRET`，即可自动同步当前租客与合租人白名单。

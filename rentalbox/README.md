# InRealm SL RentalBox 出租系统（前端 + 后端 + SL In-World）

一套完整的 Second Life（Mainland 地块 / Skybox / 商业铺位）自动化出租系统，包含：
- **`backend/`**：FastAPI + SQLAlchemy + SQLite/PostgreSQL 后端服务（房源管理、租约状态机、L$ 幂等入账账本、SL 签名鉴权、到期宽限期巡检）。
- **`frontend/`**：零构建房东管理后台 + SL 盒子联调模拟器（深色现代 UI，开箱即用）。
- **`sl-inworld/`**：Second Life 原生 LSL 脚本（Rental Box 主脚本、Notecard 配置模板、门禁白名单联动脚本、房东地块巡检助手）。
- **`docs/`**：系统架构、API 契约与 SL 实机部署手册。

## 目录结构

```text
rentalbox/
├── README.md
├── docs/
│   ├── architecture.md
│   ├── api-contract.md
│   └── sl-inworld-setup-guide.md
├── backend/
│   ├── requirements.txt
│   ├── .env.example
│   ├── app/
│   │   ├── config.py
│   │   ├── database.py
│   │   ├── models.py
│   │   ├── schemas.py
│   │   ├── security.py
│   │   ├── main.py
│   │   └── routers/
│   │       ├── units.py
│   │       ├── leases.py
│   │       └── sl_inworld.py
│   └── tests/
│       └── test_rental_e2e.py
├── frontend/
│   ├── index.html
│   ├── config.js
│   └── serve_local.py
└── sl-inworld/
    ├── inrealm_rental_box.lsl
    ├── inrealm_rental_config.notecard
    ├── inrealm_access_controller.lsl
    └── inrealm_landlord_hud_helper.lsl
```

## 3 分钟本地启动与联调

### 1. 启动后端
```bash
cd rentalbox/backend
pip install -r requirements.txt
uvicorn app.main:app --host 127.0.0.1 --port 8010 --reload
```

### 2. 运行端到端自动化测试
```bash
cd rentalbox/backend
python -m unittest tests/test_rental_e2e.py -v
```

### 3. 启动前端控制台
```bash
cd rentalbox/frontend
python serve_local.py
# 浏览器访问 http://127.0.0.1:5178
```

### 4. 部署到 Second Life In-World
详见 `docs/sl-inworld-setup-guide.md`。

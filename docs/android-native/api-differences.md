# 接口契约与差异（P04/P10 记录）

## 已实现并测试的接口（对齐 matrix/api.csv 34 条）

- `POST /api/login`（username/password/returnToken=true，`X-Auth-Mode: bearer`，独立客户端，不携带旧 token）
- `POST /api/logout`、`POST /api/auth/refresh`（同实例单飞，15 天阈值，令牌轮换/退出/改密推进代次）
- `GET /api/mobile/bootstrap`、`GET /api/version`
- `GET/POST /api/config`、`POST /api/test-notification`、`GET /api/backup`、`POST /api/restore`
- `GET /api/dashboard/stats`
- `GET /api/notification-logs`（limit=50、cursor、subId/channel/status）、`GET /api/scheduler-logs`（limit=30）
- `/api/subscriptions` CRUD、详情、`toggle-status`、`test-notify`、`acknowledge/{ruleId}`、reminders 全部端点、`/api/categories`、payments 更新/删除
- `/api/subscriptions/{subId}/icon` GET/PUT（expectedRevision + mutationId；409 返回 `iconState`/`current`）
- `/api/subscription-history`（state=archived|trashed、cursor、q、limit=30）、restore（expectedRevision + mutationId）

## 关键契约

- `baseUrl` 保留合法子路径与端口、去尾斜杠；拒绝 userInfo、query、fragment；不忽略 TLS 校验失败；不跟随跨源重定向携带凭据（响应 3xx 映射 ProtocolError，见 `HttpApiTest.redirectsAreNotFollowedWithCredentials`）。
- 登录/更新使用隔离 OkHttp 客户端；常规客户端 connect/read/write = 12/20/15 秒；不与登录、GitHub 更新共用 token。
- 401 由调用方统一 gate：`ApiResult.Unauthenticated`；旧 token 的迟到 401 与刷新通过会话代次/当前 token 比较，不登出新会话。
- 写超时、5xx、解析失败 → `UnknownWrite`（不自动重试）；409 → `Conflict(payload)`；410/404/403/429/503 分别映射。
- 响应 JSON 中的 `success:false` 独立于 HTTP 状态，映射为 Invalid/Conflict；非 JSON 映射 ProtocolError。
- `capabilities.subscriptionModes` 逐字段解析：`modes/actions/retentionDays/automationReady/serverNow/timezone`；无能力只读兼容 cycle/reset，不凭空创造 once/lifetime/delete/archive。
- `capabilities.subscriptionIcons` 支持 bool 或对象；iconState 优先随列表返回，无状态才按需单查。
- 未知图标/色号/未来版本安全降级展示，不写回覆盖；未知 `iconState` 不清空服务器原始数据。

## 尚未完成实联验证（BLOCKED）

- 生产/测试实例真实网络实联：本机仅使用合成 Mock 服务与 MockWebServer；真实服务端能力差异需部署负责人确认后补测（真实 URL/凭据不在交接包内）。
- 旧服务端缺失 `subscriptionModes`/`subscriptionIcons` 时的真实 404/降级响应：代码已按能力回退，缺真实服务端样本。
- GitHub Releases 真实更新检查与 ABI 资产：模拟器无外网/签名样本；已用解析单测和本地校验实现覆盖，真机安装权限流程待设备验收。

# AgentScope Service

官方版本：`2.1.0-BETA1`，采用官方 Compose 拓扑：

| 服务 | 容器 | 端口 | 说明 |
|---|---|---|---|
| gateway | `x-agentscope-gateway` | 宿主机 `9970` → `8080` | 唯一对外入口 |
| control | `x-agentscope-control` | 内部 `8081` | 控制面、控制台 |
| data | `x-agentscope-data` | 内部 `8082` | Dataplane / Agent 执行 |
| scheduler | `x-agentscope-scheduler` | 内部 `8083` | 调度 |
| db | `x-agentscope-db` | 内部 `5432` | PostgreSQL 17 |

- 网络：`net-agentscope`
- 数据卷：`x-agentscope_postgres`、`x-agentscope_workspaces`、`x-agentscope_artifacts`
- 该版本**只使用 PostgreSQL**；官方控制面不支持 MySQL，官方 Compose 也未使用 Redis。现有 MySQL/Redis 不参与本服务。

## 前置条件

- Docker Engine 20.10+、Docker Compose v2（需支持 `--wait-timeout` 和 `config --quiet`）
- `openssl`（`install.sh init` 生成密钥）
- 可访问镜像站或配置了 registry 凭据的 Docker 客户端

## 镜像来源

> `agentscope-service-2.1.0-BETA1-compose.tar.gz` 只是 8KB 的 Compose/初始化配置包，**不包含镜像层**。四个镜像需要从 registry 或镜像站拉取。

镜像站前缀通过 `MIRROR` 指定，默认使用 `ghcr.nju.edu.cn/agentscope-ai`：

```bash
cd docker
MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh pull
MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh up
```

- `MIRROR` 只写主机名时，镜像路径为 `<MIRROR>/agentscope-ai`。
- 如果镜像站的命名空间不同，直接指定完整前缀：
  ```bash
  AGENTSCOPE_IMAGE_REPOSITORY=<registry>/<namespace> ./agentscope/install.sh pull
  ```
- 若镜像站需要认证，先在部署机执行 `docker login <registry>`；不要提交 token。
- PostgreSQL 默认使用 `postgres:17`；国内网络可设置 `AGENTSCOPE_POSTGRES_IMAGE` 指向 Docker Hub 镜像站。

## install.sh

```bash
cd docker

./agentscope/install.sh init       # 只生成/补全 docker/.env，不操作 Docker
./agentscope/install.sh pull       # 拉取四个镜像和 PostgreSQL
./agentscope/install.sh up         # 启动并等待健康检查
./agentscope/install.sh status
./agentscope/install.sh logs [service]
./agentscope/install.sh down       # 停止，保留数据卷
```

脚本行为：

- 自动在 `docker/.env` 中补充缺失变量，权限设为 `600`。
- 首次运行自动生成 PostgreSQL 密码、JWT 密钥、内部令牌、Vault 主密钥和初始管理员密码。
- 已存在的自定义值不会被覆盖；示例占位值 `123456` 会被替换为随机值。
- 若不走 `install.sh` 而手工部署，必须自行替换 `.env.example` 中的 `123456`：JWT/内部令牌/Vault 至少 32 字符，bootstrap 密码 12–72 字节，PostgreSQL 密码需 URL-safe。
- `MIRROR` 或 `AGENTSCOPE_IMAGE_REPOSITORY` 会同步写入 `.env`。
- 不会自动删除数据卷；`down` 不加 `-v`。

## 环境变量

| 变量 | 默认值 / 说明 |
|---|---|
| `AGENTSCOPE_IMAGE_REPOSITORY` | `ghcr.nju.edu.cn/agentscope-ai` |
| `AGENTSCOPE_SERVICE_VERSION` | `2.1.0-BETA1` |
| `AGENTSCOPE_POSTGRES_IMAGE` | `postgres:17` |
| `AGENTSCOPE_POSTGRES_DB` | `agentscope` |
| `AGENTSCOPE_POSTGRES_PASSWORD` | 自动生成，必须 URL-safe |
| `AGENTSCOPE_JWT_SECRET` | 自动生成，至少 32 字符 |
| `AGENTSCOPE_INTERNAL_TOKEN` | 自动生成，至少 32 字符 |
| `AGENTSCOPE_VAULT_MASTER_KEY` | 自动生成，至少 32 字符；必须与数据一起保留 |
| `AGENTSCOPE_BOOTSTRAP_ADMIN` | `admin` |
| `AGENTSCOPE_BOOTSTRAP_PASSWORD` | 自动生成，12–72 字节 |
| `AGENTSCOPE_BIND_ADDRESS` | `0.0.0.0`；宿主机端口由防火墙限制 |
| `AGENTSCOPE_GATEWAY_PORT` | `9970` |
| `AGENTSCOPE_PUBLIC_URL` | 默认 `http://127.0.0.1:9970`；经 Nginx 访问时必须改为精确 HTTPS Origin |
| `AGENTSCOPE_ALLOW_LOCAL_ENVIRONMENT` | `false` |
| `AGENTSCOPE_MEM_LIMIT` | `768m`，四个 Java 服务共用 |
| `AGENTSCOPE_DB_MEM_LIMIT` | `512m` |
| `AGENTSCOPE_DASHSCOPE_API_KEY` | 可选 |
| `AGENTSCOPE_E2B_API_KEY` | 可选 |

## Nginx 反代

```bash
cp nginx/conf.d/agentscope.conf.sample nginx/conf.d/agentscope.conf
```

- 模板绑定 `agentscope.xcoai.net`，反代宿主机 `:9970`，使用 `waf_server_lite`。
- AgentScope 使用 SSE，模板已设置 `proxy_buffering off`、`proxy_request_buffering off`、`gzip off` 和长读超时。
- 默认继承 `client_max_body_size 100m`；上传更大的工作区文件时，在站点 `server` 内调整该值。
- 启用域名访问后，在 `docker/.env` 设置：
  ```dotenv
  AGENTSCOPE_PUBLIC_URL=https://agentscope.xcoai.net
  ```
  该值必须与浏览器访问的精确 Origin 一致，否则 OAuth/Channel 回调会失败。
- 修改端口时，同步修改站点模板中的 `proxy_pass` 端口。

## 首次登录

```bash
curl -fsS http://127.0.0.1:9970/actuator/health
```

打开 `http://127.0.0.1:9970` 或配置好的 HTTPS 域名，用户名 `admin`，密码读取 `docker/.env` 的 `AGENTSCOPE_BOOTSTRAP_PASSWORD`，登录后立即修改密码。

## 升级

1. 修改 `docker/.env` 的 `AGENTSCOPE_SERVICE_VERSION`（保留所有密钥和 `AGENTSCOPE_VAULT_MASTER_KEY`）。
2. 执行 `MIRROR=<镜像站> ./agentscope/install.sh pull`。
3. 执行 `./agentscope/install.sh up`，确认 `status` 全部 healthy。

官方升级前建议备份数据库与数据卷；本仓库当前未配置自动备份，迁移机器时至少保留三个命名卷和 `docker/.env`。

## 排错

- 镜像拉取 404/401：确认 `MIRROR`/`AGENTSCOPE_IMAGE_REPOSITORY` 路径、版本是否存在，以及是否需要 `docker login`。
- 容器不健康：`./agentscope/install.sh logs` 查看 control/data/scheduler/gateway 日志。
- 控制面启动失败：检查 `AGENTSCOPE_POSTGRES_PASSWORD` 是否被改动、是否 URL-safe；已有 PostgreSQL 数据卷时，密码必须与首次初始化一致。
- PostgreSQL 初始化脚本只在**空数据卷**首次启动时执行；已有数据卷不会重新创建 `cp`/`rt`/`dp` schema。
# Milvus

- 镜像：`milvusdb/milvus:v3.0.7`
- 容器：`x-milvus`，初始化容器 `x-milvus-init`
- 端口：宿主机 `6530` → 容器 `19530`（gRPC / SDK），宿主机 `127.0.0.1:6091` → 容器 `9091`（health / metrics，仅回环）
- 网络：`net-data`
- 数据：`milvus/data` → `/var/lib/milvus`
- 运行模式：`standalone`
- 启动：属于 `rag` profile，执行 `cd docker && docker compose -f docker-compose-data.yml --profile rag up -d`

## 依赖

- etcd：`x-etcd:2379`；认证用户 `root`，密码来自 `ETCD_ROOT_PASSWORD`（首次需执行 `./etcd/init-auth.sh`）
- MinIO：`x-minio:9000`
- MinIO 凭据：`MINIO_ROOT_USER` / `MINIO_ROOT_PASSWORD`，映射为 `MINIO_ACCESS_KEY_ID` / `MINIO_SECRET_ACCESS_KEY`
- 不依赖 data stack 的 MySQL/Redis

## 认证

- 认证/RBAC 由 `MILVUS_SECURITY_AUTHORIZATIONENABLED` 控制，默认 `true`；关闭后任何可达客户端都可读写，必须确保网络隔离。
- 开启认证时，首次启动使用 `MILVUS_ROOT_PASSWORD` 创建 root 密码；即使关闭开关，compose 仍要求配置该变量。
- SDK 连接需携带 token，例如：
  ```python
  from pymilvus import MilvusClient
  client = MilvusClient(uri="https://milvus.xcoai.net:443", token="root:<password>")
  ```
- 修改 `MILVUS_ROOT_PASSWORD` 只影响首次初始化；已有数据卷请通过 SDK 的密码更新接口（pymilvus `MilvusClient.update_password`）轮换 root 密码，不要只改 `.env` 就期望生效。
- 其他用户和权限通过 Milvus RBAC 管理；`MILVUS_ROOT_PASSWORD` 生产环境必须替换，禁止使用示例值。
- `6091` health/metrics 仅绑定宿主机回环地址，未通过 Nginx 对外，且未启用 admin auth；如需扩大访问范围，必须限制来源并考虑启用 `common.security.adminAuthEnabled`。

## 首次启动

`x-milvus-init` 会以 root 运行，将挂载目录 chown 到镜像内 `milvus` 用户，并写入 `.milvus-volume-owner-*` 标记后退出；`x-milvus` 通过 `depends_on: service_completed_successfully` 等待初始化完成。已有标记时不会重复 chown。从其他主机恢复数据后，如文件属主不同，先删除 `/var/lib/milvus/.milvus-volume-owner-*` 再执行 `up -d`，让初始化容器重新授权。

## 验证

```bash
docker exec x-milvus curl -fsS http://127.0.0.1:9091/healthz
docker compose -f docker-compose-data.yml ps
```

- healthcheck：`curl http://127.0.0.1:9091/healthz`，`start_period` 90s
- 容器上限：`MILVUS_MEM_LIMIT`，默认 4g；应按宿主机内存和官方容量建议调整
- 初始化容器上限：`MILVUS_INIT_MEM_LIMIT`，默认 256m

## 安全与备份

- `security_opt: seccomp:unconfined` 为官方 Milvus compose 的现有要求。
- 同一 `net-data` 容器使用 `x-milvus:19530`，宿主机进程使用 `127.0.0.1:6530`；其他 stack 的容器需增加 `extra_hosts` 后使用 `host.docker.internal:6530`。
- 对外 HTTPS/gRPC：使用 `nginx/conf.d/milvus.conf.sample`，客户端以 TLS 连接 `milvus.xcoai.net:443` 并携带认证 token；已启用认证，但仍建议只在受控网络暴露。
- metrics/health `6091` 默认不对外提供；如需暴露请另建站点并限制来源 IP。
- 备份时同时覆盖 `milvus/data`、`minio/data` 和 `etcd/data`，三者必须保持同一时间点。

# etcd

- 镜像：`quay.io/coreos/etcd:v3.5.25`
- 容器：`x-etcd`
- 端口：宿主机 `127.0.0.1:6779` → 容器 `2379`（仅回环，供宿主机本地调试）
- 网络：`net-data`
- 数据：`etcd/data` → `/etcd`
- 用途：Milvus 的元数据存储与服务发现
- 启动：属于 `rag` profile，执行 `cd docker && docker compose -f docker-compose-data.yml --profile rag up -d`

## 配置

- 自动压缩：`revision` 模式，保留 1000 个 revision
- 后端配额：4 GiB
- 快照阈值：50000
- 认证：root 用户，由 `./etcd/init-auth.sh` 创建并启用 `auth enable`
- 凭据：`ETCD_ROOT_PASSWORD`（必填）；Milvus 通过 `ETCD_AUTH_USERNAME` / `ETCD_AUTH_PASSWORD` 复用
- healthcheck：`etcdctl endpoint health`（通过 `ETCD_ROOT_PASSWORD` 认证）
- 容器上限：`ETCD_MEM_LIMIT`，默认 512m

## 验证

```bash
./etcd/init-auth.sh    # 幂等；未启用时创建 root 并开启认证
docker inspect --format='{{.State.Health.Status}}' x-etcd
```

首次启用认证时，如果 `x-milvus` 已经运行，执行后重启一次 `x-milvus`，使客户端重新建立认证连接。

## 安全与备份

- 已启用 root 认证，但 TLS 仍未启用（内网明文）；不要直接暴露到不可信网络。
- 同一 `net-data` 容器使用 `x-etcd:2379`；宿主机进程使用 `127.0.0.1:6779`；其他 stack 的容器需增加 `extra_hosts` 后使用 `host.docker.internal:6779`。
- 数据随 Milvus 一起使用，迁移前同时备份 `etcd/data`、`minio/data` 和 `milvus/data`；需要在线备份时使用 `etcdctl snapshot save`。

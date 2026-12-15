# MinIO

- 镜像：`milvusdb/minio:RELEASE.2024-12-18T13-15-44Z`
- 容器：`x-minio`
- 端口：宿主机 `6000` → 容器 `9000`（S3 API），宿主机 `6001` → 容器 `9001`（控制台）
- 网络：`net-data`
- 数据：`minio/data` → `/minio_data`
- 用途：Milvus 的对象存储，也可作为通用 S3 兼容存储
- 启动：属于 `rag` profile，执行 `cd docker && docker compose -f docker-compose-data.yml --profile rag up -d`

## 凭据

在 `docker/.env` 配置：

```dotenv
MINIO_ROOT_USER=<root-user>
MINIO_ROOT_PASSWORD=<at-least-8-characters>
```

- 密码至少 8 位；生产环境必须替换示例值。
- Milvus 通过 `MINIO_ACCESS_KEY_ID` / `MINIO_SECRET_ACCESS_KEY` 复用同一组凭据。
- 不要在 compose 或文档中硬编码真实凭据。

## 访问与验证

- 同一 `net-data` 容器：S3 `http://x-minio:9000`，控制台 `http://x-minio:9001`
- 宿主机进程：S3 `http://127.0.0.1:6000`，控制台 `http://127.0.0.1:6001`
- 其他 stack 的容器：增加 `extra_hosts` 后使用 S3 `http://host.docker.internal:6000`，控制台 `http://host.docker.internal:6001`
- 对外 HTTPS：使用 `nginx/conf.d/minio.conf.sample`，S3 与控制台分别绑定域名；S3 站点保留原始 Host 以通过 SigV4 预签名校验
- healthcheck：`mc ready local`
- 容器上限：`MINIO_MEM_LIMIT`，默认 512m

```bash
docker exec x-minio mc ready local
```

## 安全与备份

- 默认使用明文 HTTP；仅限内网。跨不可信网络时应在前面加 TLS 代理。
- 数据在 `minio/data`；与 Milvus 迁移时一并备份。

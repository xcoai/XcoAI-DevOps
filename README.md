# XcoAI-DevOps

Deployment configuration for the XcoAI runtime environment. The repository contains Docker Compose stacks for data middleware, the Termix web terminal, new-api, AgentScope Service, and the Nginx gateway; other application services are deployed separately.

## Repository layout

```text
docker/
├── docker-compose-data.yml     MySQL, Redis, Elasticsearch, etcd, MinIO, Milvus
├── docker-compose-termix.yml   Termix and guacd
├── docker-compose-ai.yml       new-api
├── docker-compose-agentscope.yml AgentScope Service (includes PostgreSQL 17)
├── docker-compose-web.yml      Nginx
├── .env.example                Environment variable template (copy to .env)
├── nginx/                      Nginx entry config, fragments, and site templates
├── agentscope/                 AgentScope installer, PostgreSQL init, and notes
├── mysql/                      MySQL config and data
├── redis/                      Redis config and data
├── es/                         Elasticsearch data
├── etcd/                       etcd config and data
├── minio/                      MinIO config and data
├── milvus/                     Milvus config and data
├── termix/                     Termix data and notes
└── new-api/                    new-api data and logs
```

The component directories listed above contain their own README with configuration details.

## Prerequisites

- Docker Engine 20.10+ with Docker Compose v2 (`docker compose`)
- A Linux host; ports 80 and 443 must be available for the Nginx stack
- Domains and TLS certificates for the sites configured in `docker/nginx/conf.d/*.conf`
- The data stack is required when an application uses MySQL, Redis, Elasticsearch, etcd, MinIO, or Milvus; Termix defaults to SQLite and does not need it, while new-api uses MySQL and Redis via `NEWAPI_SQL_DSN` and `NEWAPI_REDIS_CONN_STRING`
- AgentScope Service is optional and includes its own PostgreSQL 17; this version does not use MySQL/Redis, and its images must be pulled through a mirror

## Quick start

```bash
cd docker

# Create .env and edit passwords/connection strings for your environment (.env is gitignored)
cp .env.example .env

# First run: create site configs and edit domains, upstreams, and certificate paths
cp nginx/conf.d/default.conf.sample nginx/conf.d/default.conf
cp nginx/conf.d/termix.conf.sample  nginx/conf.d/termix.conf
cp nginx/conf.d/router.conf.sample  nginx/conf.d/router.conf

# Create the host directories mounted by the Nginx container
mkdir -p nginx/site/xcloud nginx/upload nginx/ssl

# Start the four core stacks in order (AgentScope is optional and starts separately)
docker compose -f docker-compose-data.yml up -d
# Add file/knowledge storage when needed: docker compose -f docker-compose-data.yml --profile rag up -d
docker compose -f docker-compose-termix.yml up -d
docker compose -f docker-compose-ai.yml up -d
docker compose -f docker-compose-web.yml up -d
```

With legacy Compose, replace `docker compose` with `docker-compose`.

Certificates go under `nginx/ssl/<domain>/` as `fullchain.pem`, `privkey.pem`, and `chain.pem`, matching the paths in the site config.

## Stacks

| Compose file | Services | Host ports | Notes |
|---|---|---|---|
| `docker-compose-data.yml` | `x-mysql`, `x-redis`, `x-es`, `x-etcd`, `x-minio`, `x-milvus` | 6306, 6379, 6200/6201, 127.0.0.1:6779, 6000/6001, 6530, 127.0.0.1:6091 | MySQL, Redis, Elasticsearch; etcd/MinIO/Milvus require `--profile rag` |
| `docker-compose-termix.yml` | `x-termix`, `x-guacd` | 9980, 9922 | SQLite by default; MySQL optional |
| `docker-compose-ai.yml` | `x-new-api` | 9960 | new-api; MySQL and Redis via data stack |
| `docker-compose-agentscope.yml` | `x-agentscope-*` | 9970 | AgentScope Service with PostgreSQL 17 |
| `docker-compose-web.yml` | `x-nginx` | 80, 443 | Reverse proxy, WAF, rate limiting |

The stacks do not share Docker networks. The Nginx stack uses `host.docker.internal` to reach services running on the host: application backends on `:8080`, Termix on `:9980`, new-api on `:9960`, and AgentScope on `:9970`. The Termix MySQL option and new-api reach MySQL at `host.docker.internal:6306`; new-api reaches Redis at `host.docker.internal:6379`. AgentScope's PostgreSQL stays inside its own stack.

The data stack starts MySQL, Redis, and Elasticsearch by default. Enable etcd, MinIO, and Milvus with `docker compose -f docker-compose-data.yml --profile rag up -d`.

### AgentScope Service (optional)

AgentScope images cannot be pulled anonymously from `ghcr.io`; install through a mirror:

```bash
cd docker
MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh pull
MIRROR=ghcr.nju.edu.cn ./agentscope/install.sh up
```

`install.sh` generates missing secrets in `docker/.env` and starts the stack. See `docker/agentscope/Readme.md` for variables, Nginx proxying, and troubleshooting.

## Configuration

Runtime configuration belongs in `docker/.env`, which is gitignored. Do not commit it. The main variables are:

| Variable | Purpose |
|---|---|
| `MYSQL_ROOT_PASSWORD` | MySQL root password |
| `REDIS_PASSWORD` | Redis password |
| `ELASTIC_PASSWORD` | Elasticsearch `elastic` password |
| `MINIO_ROOT_USER`, `MINIO_ROOT_PASSWORD` | MinIO root credentials (required; password at least 8 characters) |
| `ETCD_ROOT_PASSWORD` | etcd root password (required; `./etcd/init-auth.sh` creates the root user and enables authentication on first run) |
| `MILVUS_SECURITY_AUTHORIZATIONENABLED` | Milvus authentication/RBAC switch (default `true`) |
| `MILVUS_ROOT_PASSWORD` | Initial Milvus root password when authentication is enabled (required; applied on first start) |
| `MYSQL_MEM_LIMIT`, `REDIS_MEM_LIMIT`, `ELASTIC_MEM_LIMIT`, `ETCD_MEM_LIMIT`, `MINIO_MEM_LIMIT`, `MILVUS_MEM_LIMIT`, `MILVUS_INIT_MEM_LIMIT` | Data stack container memory limits |
| `TERMIX_MEM_LIMIT`, `GUACD_MEM_LIMIT`, `NEWAPI_MEM_LIMIT`, `NGINX_MEM_LIMIT` | Application stack container memory limits |
| `REDIS_MAXMEMORY` | Redis `maxmemory`; keep it below `REDIS_MEM_LIMIT` |
| `JAVA_XMS`, `JAVA_XMX` | Elasticsearch JVM heap; keep it below `ELASTIC_MEM_LIMIT` |
| `LOG_MAX_SIZE`, `LOG_MAX_FILE` | Docker json-file log rotation for all stacks; Nginx file logs use host logrotate instead |
| `DOCKER_VOLUME_DIRECTORY` | Base path for bind mounts; defaults to the current directory |
| `TERMIX_DB_DIALECT`, `TERMIX_DB_URL`, `TERMIX_DB_POOL_MAX` | Optional Termix MySQL connection |
| `NEWAPI_SQL_DSN` | Required new-api MySQL connection (Go DSN; credentials are not URL-encoded) |
| `NEWAPI_SESSION_SECRET` | Required persistent session secret for new-api |
| `NEWAPI_REDIS_CONN_STRING` | Required new-api Redis connection (password URL-encoded) |
| `NEWAPI_SESSION_COOKIE_SECURE` | Optional; Secure refresh cookie flag for new-api (default `false`) |
| `NEWAPI_SESSION_COOKIE_TRUSTED_URL` | Exact HTTPS origin of the new-api site; required when cookie secure is `true` |
| `AGENTSCOPE_IMAGE_REPOSITORY`, `AGENTSCOPE_SERVICE_VERSION`, `AGENTSCOPE_GATEWAY_PORT`, `AGENTSCOPE_PUBLIC_URL` | AgentScope image mirror, version, gateway port, and public origin; see `docker/agentscope/Readme.md` for the rest |

The password variables are required; compose refuses to start when any is missing. Set them in `docker/.env` or an external secret store.

## Documentation

- `docker/Readme.md` — start, stop, and validation commands
- `docker/nginx/Readme.md` — Nginx layout, site templates, WAF, and rate limiting
- `docker/mysql/Readme.md`, `docker/redis/Readme.md`, `docker/es/Readme.md`, `docker/etcd/Readme.md`, `docker/minio/Readme.md`, `docker/milvus/Readme.md` — data service configuration
- `docker/termix/Readme.md` — SQLite default and optional MySQL setup
- `docker/new-api/Readme.md` — new-api MySQL/Redis setup and data layout
- `docker/agentscope/Readme.md` — AgentScope images, PostgreSQL, first login, and upgrades
- `CLAUDE.md` — architecture and maintenance guidance

## License

Apache License 2.0. See [LICENSE](LICENSE).

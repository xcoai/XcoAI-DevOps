-- AgentScope Service 初始化脚本，来源：
-- https://github.com/agentscope-ai/agentscope-java/blob/v2.1.0-BETA1/agentscope-service/deploy/postgres-init.sql
-- 仅在 PostgreSQL 数据卷首次初始化时执行；已有数据卷不会重复执行。
CREATE SCHEMA IF NOT EXISTS cp;
CREATE SCHEMA IF NOT EXISTS rt;
CREATE SCHEMA IF NOT EXISTS dp;
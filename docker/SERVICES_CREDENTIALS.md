# SkillBuddy Services Credentials

This document contains all service credentials and connection details for the SkillBuddy Docker environment.

---

## 📊 PostgreSQL Database

| Property | Value |
|----------|-------|
| **Service Name** | skillbuddy-postgres |
| **Image** | postgres:16 |
| **Username** | skillbuddy_admin |
| **Password** | StrongPassword@123 |
| **Database** | skillbuddy_core |
| **Host** | skillbuddy-postgres (internal) / localhost (external) |
| **Port** | 5432 |
| **Volume** | postgres_data |

**Connection String:**
```
Host=skillbuddy-postgres;Port=5432;Database=skillbuddy_core;Username=skillbuddy_admin;Password=StrongPassword@123
```

---

## 🐰 RabbitMQ Message Broker

| Property | Value |
|----------|-------|
| **Service Name** | skillbuddy-rabbitmq |
| **Image** | rabbitmq:3-management |
| **Username** | guest |
| **Password** | guest |
| **Host** | skillbuddy-rabbitmq (internal) / localhost (external) |
| **AMQP Port** | 5672 |
| **Management UI Port** | 15672 |
| **Volume** | rabbitmq_data |

**Access Management UI:**
```
http://localhost:15672
Username: guest
Password: guest
```

**Connection URL:**
```
amqp://guest:guest@rabbitmq:5672/
```

---

## 🚀 SkillBuddy API Service

| Property | Value |
|----------|-------|
| **Service Name** | skillbuddy-api |
| **Container Name** | skillbuddy-api |
| **Build Context** | ../services/SkillBuddy |
| **Dockerfile** | SkillBuddy.ui/Dockerfile |
| **Build Configuration** | Debug |
| **HTTP Port** | 8080 |
| **HTTPS Port** | 8082 (maps to 8081) |
| **Certificate Path** | /https/https.pfx |
| **Certificate Password** | skillbuddy123 |
| **Encryption Salt** | U2tpbGxCdWRkeVN1cGVyU2VjcmV0U2FsdDEyMyE= |

**Access URLs:**
```
HTTP:  http://localhost:8080
HTTPS: https://localhost:8082
```

**Environment Variables:**
```
ASPNETCORE_URLS=http://+:8080;https://+:8081
ENCRYPTION_SALT=U2tpbGxCdWRkeVN1cGVyU2VjcmV0U2FsdDEyMyE=
ASPNETCORE_Kestrel__Certificates__Default__Path=/https/https.pfx
ASPNETCORE_Kestrel__Certificates__Default__Password=skillbuddy123
```

---

## 🌐 SkillBuddy Web Frontend

| Property | Value |
|----------|-------|
| **Service Name** | skillbuddy-web |
| **Container Name** | skillbuddy-web |
| **Build Context** | ../services/SkillBuddy |
| **Dockerfile** | SkillBuddy.frontend/Dockerfile |
| **HTTP Port** | 8088 |
| **HTTPS Port** | 8089 |
| **Certificate Path** | /https/https.pfx |
| **Certificate Password** | skillbuddy123 |
| **API Base URL** | https://skillbuddy-api:8081 |

**Access URLs:**
```
HTTP:  http://localhost:8088
HTTPS: https://localhost:8089
```

**Environment Variables:**
```
ASPNETCORE_URLS=http://+:80;https://+:443
ASPNETCORE_Kestrel__Certificates__Default__Path=/https/https.pfx
ASPNETCORE_Kestrel__Certificates__Default__Password=skillbuddy123
API_BASE_URL=https://skillbuddy-api:8081
```

**Dependencies:** skillbuddy-api

---

## ⚙️ SkillBuddy Worker Service

| Property | Value |
|----------|-------|
| **Service Name** | skillbuddy-worker |
| **Container Name** | skillbuddy-worker |
| **Build Context** | ../services/SkillBuddy |
| **Dockerfile** | SkillBuddy.Worker/Dockerfile |
| **Build Configuration** | Debug |

**RabbitMQ Configuration:**
```
RabbitMQ__HostName=rabbitmq
RabbitMQ__UserName=guest
RabbitMQ__Password=guest
```

**Dependencies:** rabbitmq

---

## 📱 Jasmin SMS Gateway

| Property | Value |
|----------|-------|
| **Service Name** | jasmin (external or self-hosted) |
| **HTTP API Port** | 1401 |
| **Username** | dev_user (development) |
| **Password** | dev_pass (development) |
| **Sender ID (From)** | SkillBuddy |
| **Timeout** | 30 seconds |

**Environment Variables (Worker Container):**
```
Jasmin__BaseUrl=http://jasmin:1401
Jasmin__Username=dev_user
Jasmin__Password=dev_pass
Jasmin__From=SkillBuddy
Jasmin__TimeoutSeconds=30
```

**Docker Compose Override (via .env or shell):**
```
JASMIN_BASE_URL=http://jasmin:1401
JASMIN_USERNAME=your_username
JASMIN_PASSWORD=your_password
JASMIN_FROM=SkillBuddy
JASMIN_TIMEOUT_SECONDS=30
```

**API Endpoint:**
```
GET http://<jasmin-host>:1401/send?username=X&password=X&to=X&from=X&content=X
```

---

## 🔐 SSL/TLS Certificate

| Property | Value |
|----------|-------|
| **Certificate File** | https.pfx |
| **Location** | ../services/SkillBuddy/https.pfx |
| **Certificate Password** | skillbuddy123 |
| **Used By** | skillbuddy-api, skillbuddy-web |

---

## 📋 Docker Network

| Property | Value |
|----------|-------|
| **Network Name** | skillbuddy-net |
| **Driver** | bridge |
| **Scope** | Internal service-to-service communication |

---

## 🗄️ Docker Volumes

| Volume Name | Purpose |
|------------|---------|
| postgres_data | PostgreSQL database persistence |
| rabbitmq_data | RabbitMQ data persistence |

---

## ⏸️ Disabled Services (Currently Commented Out)

### Redis Cache
- **Port:** 6379
- **Volume:** redis_data

### MongoDB Database
- **Port:** 27017
- **Volume:** mongo_data

### Auth Service
- **Port:** 8081
- **Depends on:** postgres
- **Config:** Uses .env file

---

## 🚀 Quick Start Guide

### Start all services:
```bash
cd docker
docker-compose up -d
```

### Check service status:
```bash
docker-compose ps
```

### View logs:
```bash
docker-compose logs [service-name]
```

### Stop all services:
```bash
docker-compose down
```

### Remove all volumes:
```bash
docker-compose down -v
```

---

## ⚠️ Security Notes

- ⚠️ **Database Password** should be changed in production
- ⚠️ **RabbitMQ default credentials** should be changed in production
- ⚠️ **Encryption Salt** should be kept secure and never exposed
- ⚠️ **SSL Certificate Password** should be managed securely
- ✅ Credentials are fine for development/testing only

---

**Last Updated:** 2026-03-27

# Enterprise-Grade SMS Gateway Reliability System

Add multi-device, multi-SIM Android gateway support with heartbeat monitoring, health scoring, automatic failover, retry queues, and dead-letter processing to `SkillBuddy.Worker`.

## User Review Required

> [!IMPORTANT]
> **New project reference required.** The Worker currently references only `SkillBuddy.Core`. This plan adds a reference to `SkillBuddy.data` (and transitively `SkillBuddy.Entity`) so the Worker can write to the database. This changes the Worker's dependency footprint.

> [!IMPORTANT]
> **Database tables required.** Two new PostgreSQL tables (`gateway_device_status`, `dead_letter_sms`) and one (`sms_delivery_log`) must be created. The SQL migrations are included. You'll need to run them against your database.

> [!WARNING]
> **Android Gateway App not in scope.** This plan builds the **server-side** infrastructure. An Android app must exist that: (1) sends heartbeats every 30s, (2) receives SMS dispatch commands, (3) sends delivery confirmations. This plan assumes such an app communicates via a **WebSocket/SignalR hub** hosted in the Worker.

## Open Questions

> [!IMPORTANT]
> **SignalR vs raw WebSocket?** The requirement mentions SignalR/WebSocket. This plan uses **SignalR** for the device communication hub (heartbeats in, dispatch commands out). The Worker will host a Kestrel endpoint for SignalR alongside its hosted services. Is this acceptable, or would you prefer a separate API project for the hub?

> [!IMPORTANT]
> **Serilog.** The requirement lists Serilog. The current project uses `Microsoft.Extensions.Logging` with `AddConsole()`. Should I add Serilog packages (`Serilog.Extensions.Hosting`, `Serilog.Sinks.Console`) and replace the logging setup, or keep the existing logger?

> [!IMPORTANT]
> **Database connection string for Worker.** The Worker currently has no DB access. The `DataConnection` class uses a static `ConnectionString` property. I'll set this in `Program.cs` from the Worker's `appsettings.json`. Confirm this is the correct approach vs. injecting a connection factory.

## Proposed Changes

### Component 1: Shared Infrastructure — `SkillBuddy.Core`

#### [MODIFY] [QueueNames.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Core/Messaging/QueueNames.cs)

Add new queue name constants:
```csharp
public const string SmsRetryQueue        = "otp_sms-retry";
public const string SmsDeadLetterQueue   = "otp_sms-dead-letter";
public const string SmsDeliveryStatusQueue = "otp_sms-delivery-status";
```

---

### Component 2: Domain Entities — `SkillBuddy.Entity`

#### [NEW] [GatewayDeviceStatus.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/GatewayDeviceStatus.cs)

Entity for the `gateway_device_status` table:

| Column                | Type             | Notes                                           |
|:---                   |:---              |:---                                             |
| `Id`                  | `long`           | Auto-increment PK                               |
| `DeviceId`            | `string`         | Unique device identifier (e.g. "Phone-A")       |
| `LastHeartbeat`       | `DateTime`       | UTC timestamp of last heartbeat                 |
| `BatteryPercentage`   | `int`            | 0–100                                           |
| `SignalStrength`      | `int`            | 0–5 bars                                        |
| `NetworkType`         | `string`         | "4G", "5G", "3G", "WiFi"                        |
| `IsCharging`          | `bool`           |                                                 |
| `Sim1Active`          | `bool`           |                                                 |
| `Sim2Active`          | `bool`           |                                                 |
| `PendingSmsCount`     | `int`            | Queued SMS on device                            |
| `AvailableStorageMb`  | `int`            |                                                 |
| `HealthScore`         | `int`            | 0–100, calculated by HealthScoreCalculator      |
| `IsOnline`            | `bool`           | True if heartbeat within 60s                    |

#### [NEW] [DeadLetterSms.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/DeadLetterSms.cs)

Entity for the `dead_letter_sms` table:

| Column                | Type             | Notes                                           |
|:---                   |:---              |:---                                             |
| `Id`                  | `long`           | Auto-increment PK                               |
| `MessageId`           | `string`         | Correlation ID for the SMS                      |
| `MobileNumber`        | `string`         |                                                 |
| `Message`             | `string`         | SMS body text                                   |
| `FailureReason`       | `string`         | Human-readable error                            |
| `DeviceId`            | `string`         | Last device that attempted delivery             |
| `SimSlot`             | `int`            | 1 or 2                                          |
| `RetryCount`          | `int`            | Total attempts (max 5)                          |
| `ErrorDetails`        | `string`         | Stack trace or gateway response                 |
| `CreatedAt`           | `DateTime`       | UTC                                             |

#### [NEW] [SmsDeliveryLog.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/SmsDeliveryLog.cs)

Entity for tracking every SMS attempt:

| Column                | Type             | Notes                                           |
|:---                   |:---              |:---                                             |
| `Id`                  | `long`           | Auto-increment PK                               |
| `MessageId`           | `string`         | Correlation ID                                  |
| `MobileNumber`        | `string`         |                                                 |
| `DeviceId`            | `string`         | Device used                                     |
| `SimSlot`             | `int`            | 1 or 2                                          |
| `Status`              | `string`         | Sent / Failed / Retried / DeadLettered          |
| `ErrorMessage`        | `string?`        |                                                 |
| `AttemptNumber`       | `int`            |                                                 |
| `CreatedAt`           | `DateTime`       | UTC                                             |

#### [NEW] [HealthCategory.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/HealthCategory.cs)

Enum:
```csharp
public enum HealthCategory { Excellent, Good, Warning, Critical }
```

---

### Component 3: DTOs — `SkillBuddy.Entity`

#### [NEW] [HeartbeatDto.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/HeartbeatDto.cs)

Incoming heartbeat payload from Android devices (JSON → this DTO).

#### [NEW] [SmsDispatchRequest.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/SmsDispatchRequest.cs)

Internal DTO carrying: `MessageId`, `PhoneNumber`, `Message`, `RetryCount`, `OriginQueue`.

#### [NEW] [SmsDispatchResult.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/SmsDispatchResult.cs)

Result DTO: `Success`, `DeviceId`, `SimSlot`, `ErrorMessage`, `MessageId`.

#### [NEW] [DeviceStatusDto.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/DeviceStatusDto.cs)

API response DTO with: all `GatewayDeviceStatus` fields + `HealthCategoryName`, `SmsSentToday`, `SmsFailedToday`.

#### [NEW] [GatewayMetricsDto.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Entity/Gateway/GatewayMetricsDto.cs)

Aggregated metrics DTO: `OnlineDevices`, `OfflineDevices`, `HealthyDevices`, `CriticalDevices`, `SmsSent`, `SmsFailed`, `SmsRetried`, `DeadLetterCount`, `FailoverCount`, `AverageHealthScore`.

---

### Component 4: Data Access — `SkillBuddy.data`

#### [NEW] [IGatewayRepository.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.data/Gateway/IGatewayRepository.cs)

Interface:
```csharp
public interface IGatewayRepository
{
    Task UpsertDeviceStatusAsync(GatewayDeviceStatus status);
    Task<GatewayDeviceStatus?> GetDeviceAsync(string deviceId);
    Task<List<GatewayDeviceStatus>> GetAllDevicesAsync();
    Task<List<GatewayDeviceStatus>> GetOnlineDevicesOrderedByHealthAsync();
    Task UpdateDeviceOnlineStatusAsync(string deviceId, bool isOnline);
    Task UpdateHealthScoreAsync(string deviceId, int score);
    Task InsertDeadLetterAsync(DeadLetterSms deadLetter);
    Task InsertDeliveryLogAsync(SmsDeliveryLog log);
    Task<int> GetSmsSentTodayAsync(string? deviceId = null);
    Task<int> GetSmsFailedTodayAsync(string? deviceId = null);
    Task<int> GetDeadLetterCountAsync();
    Task<int> GetFailoverCountTodayAsync();
}
```

#### [NEW] [GatewayRepository.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.data/Gateway/GatewayRepository.cs)

Implementation using `DataManager` with raw SQL text queries (following the existing pattern — the project uses Npgsql raw SQL, not stored procedures for all operations). Uses `INSERT ... ON CONFLICT (device_id) DO UPDATE` for upserts.

---

### Component 5: Database Migrations

#### [NEW] [001_create_gateway_tables.sql](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Migrations/001_create_gateway_tables.sql)

```sql
CREATE TABLE IF NOT EXISTS gateway_device_status (
    id                   BIGSERIAL PRIMARY KEY,
    device_id            VARCHAR(100) NOT NULL UNIQUE,
    last_heartbeat       TIMESTAMP NOT NULL DEFAULT NOW(),
    battery_percentage   INT NOT NULL DEFAULT 0,
    signal_strength      INT NOT NULL DEFAULT 0,
    network_type         VARCHAR(20) NOT NULL DEFAULT '',
    is_charging          BOOLEAN NOT NULL DEFAULT FALSE,
    sim1_active          BOOLEAN NOT NULL DEFAULT TRUE,
    sim2_active          BOOLEAN NOT NULL DEFAULT TRUE,
    pending_sms_count    INT NOT NULL DEFAULT 0,
    available_storage_mb INT NOT NULL DEFAULT 0,
    health_score         INT NOT NULL DEFAULT 100,
    is_online            BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE IF NOT EXISTS dead_letter_sms (
    id              BIGSERIAL PRIMARY KEY,
    message_id      VARCHAR(100) NOT NULL,
    mobile_number   VARCHAR(20) NOT NULL,
    message         TEXT NOT NULL,
    failure_reason  TEXT NOT NULL,
    device_id       VARCHAR(100) NOT NULL,
    sim_slot        INT NOT NULL DEFAULT 1,
    retry_count     INT NOT NULL DEFAULT 0,
    error_details   TEXT,
    created_at      TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS sms_delivery_log (
    id              BIGSERIAL PRIMARY KEY,
    message_id      VARCHAR(100) NOT NULL,
    mobile_number   VARCHAR(20) NOT NULL,
    device_id       VARCHAR(100) NOT NULL,
    sim_slot        INT NOT NULL DEFAULT 1,
    status          VARCHAR(20) NOT NULL,
    error_message   TEXT,
    attempt_number  INT NOT NULL DEFAULT 1,
    created_at      TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_device_status_device_id ON gateway_device_status(device_id);
CREATE INDEX IF NOT EXISTS idx_device_status_online_health ON gateway_device_status(is_online, health_score DESC);
CREATE INDEX IF NOT EXISTS idx_dead_letter_created ON dead_letter_sms(created_at);
CREATE INDEX IF NOT EXISTS idx_delivery_log_message ON sms_delivery_log(message_id);
CREATE INDEX IF NOT EXISTS idx_delivery_log_created ON sms_delivery_log(created_at);
```

---

### Component 6: Gateway Engine — `SkillBuddy.Worker`

#### [NEW] [HealthScoreCalculator.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/HealthScoreCalculator.cs)

Static calculator implementing the scoring rules:
```
Start = 100
Battery < 20%        → -20
Signal = 1           → -30
Signal = 2           → -15
Not Charging         → -10
PendingSms > 100     → -20
SIM1 Inactive        → -15
SIM2 Inactive        → -15
Minimum = 0
```
Also exposes `GetCategory(score)` → `HealthCategory` enum.

#### [NEW] [IGatewayDeviceRegistry.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/IGatewayDeviceRegistry.cs)

In-memory thread-safe device registry (ConcurrentDictionary). Updated by heartbeats, queried by the dispatcher for routing.

Methods: `UpdateDevice`, `GetHealthiestOnlineDevice`, `GetOnlineDevices`, `MarkOffline`, `TryGetDevice`.

#### [NEW] [GatewayDeviceRegistry.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/GatewayDeviceRegistry.cs)

Singleton implementation. Stores `GatewayDeviceStatus` objects in a `ConcurrentDictionary<string, GatewayDeviceStatus>`.

#### [NEW] [ISmsDispatcher.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/ISmsDispatcher.cs)

Interface:
```csharp
Task<SmsDispatchResult> DispatchAsync(SmsDispatchRequest request, CancellationToken ct);
```

#### [NEW] [SmsDispatcher.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/SmsDispatcher.cs)

Core routing + failover logic:

```
1. Get all online devices sorted by health score DESC
2. For each device (healthiest first):
   a. Select healthiest SIM (SIM1 if active, else SIM2)
   b. Send SMS command via SignalR to device
   c. Wait for acknowledgment (timeout 15s)
   d. If success → log delivery → return success
   e. If SIM1 failed → try SIM2 on same device
   f. If SIM2 failed → try next device (failover)
3. If ALL devices/SIMs exhausted → return failure
```

#### [NEW] [IFailoverEngine.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/IFailoverEngine.cs) & [FailoverEngine.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/FailoverEngine.cs)

Encapsulates the multi-device, multi-SIM failover strategy. Used by `SmsDispatcher`. Selects the next candidate device excluding already-tried devices.

---

### Component 7: Background Services — `SkillBuddy.Worker`

#### [NEW] [DeviceMonitorService.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/DeviceMonitorService.cs)

`BackgroundService` — runs every **15 seconds**:
1. Iterate all registered devices
2. If `LastHeartbeat` > 60s ago → mark offline, log event
3. Recalculate health score for all devices
4. Remove devices with `Critical` health from active routing
5. Persist updated status to database

#### [NEW] [SmsRetryConsumer.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/SmsRetryConsumer.cs)

`BackgroundService` — consumes from `otp_sms-retry` queue:
1. Deserialize message with `RetryCount` header
2. Apply delay based on retry schedule (5s, 15s, 30s, 60s, 120s)
3. Re-dispatch via `ISmsDispatcher`
4. If success → Ack
5. If failure AND retry < 5 → re-publish to retry queue with incremented count
6. If failure AND retry >= 5 → publish to dead-letter queue

#### [NEW] [DeadLetterProcessor.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/DeadLetterProcessor.cs)

`BackgroundService` — consumes from `otp_sms-dead-letter` queue:
1. Deserialize failed message
2. Insert `DeadLetterSms` record into database
3. Log `Dead Letter Created` event
4. Ack message

#### [MODIFY] [OtpConsumerWorker.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/OtpConsumerWorker.cs)

Replace direct `ISmsProvider.SendAsync()` with `ISmsDispatcher.DispatchAsync()`:
- On success → Ack
- On failure → publish to `otp_sms-retry` queue with `RetryCount = 0`

This replaces the previous Jasmin-direct approach with the gateway manager pattern.

---

### Component 8: SignalR Hub — `SkillBuddy.Worker`

#### [NEW] [GatewayHub.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/Hubs/GatewayHub.cs)

SignalR hub for Android device communication:

**Client → Server methods:**
- `SendHeartbeat(HeartbeatDto)` — update registry + DB
- `ReportDeliveryStatus(SmsDispatchResult)` — callback for SMS delivery result

**Server → Client methods:**
- `DispatchSms(deviceId, phoneNumber, message, simSlot)` — command device to send SMS

The hub groups connections by `deviceId` using `Groups.AddToGroupAsync`.

#### [NEW] [HeartbeatProcessor.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/HeartbeatProcessor.cs)

Called by the SignalR hub on heartbeat receipt:
1. Calculate health score
2. Update in-memory registry
3. Persist to DB
4. Log `Heartbeat Received` event

---

### Component 9: Configuration — `SkillBuddy.Worker`

#### [NEW] [GatewayOptions.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Configurations/GatewayOptions.cs)

```csharp
public class GatewayOptions
{
    public const string SectionName = "Gateway";
    
    public int HeartbeatIntervalSeconds     { get; set; } = 30;
    public int OfflineTimeoutSeconds        { get; set; } = 60;
    public int MonitorIntervalSeconds       { get; set; } = 15;
    public int MaxRetryCount                { get; set; } = 5;
    public int DispatchTimeoutSeconds       { get; set; } = 15;
    public int[] RetryDelaysSeconds         { get; set; } = [5, 15, 30, 60, 120];
}
```

#### [MODIFY] [appsettings.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.json)

Add `"Gateway"` section + `"ConnectionStrings"` section.

#### [MODIFY] [appsettings.Development.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.Development.json)

Add matching development config.

---

### Component 10: DI & Startup — `SkillBuddy.Worker`

#### [MODIFY] [Program.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Program.cs)

Key changes:
1. Add `WebApplication.CreateBuilder` (replace `Host.CreateApplicationBuilder`) to support SignalR/Kestrel
2. Configure `DataConnection.ConnectionString` from config
3. Register new services:
   ```
   Singleton:   IGatewayDeviceRegistry → GatewayDeviceRegistry
   Singleton:   HeartbeatProcessor
   Scoped:      IGatewayRepository → GatewayRepository
   Transient:   ISmsDispatcher → SmsDispatcher
   Transient:   IFailoverEngine → FailoverEngine
   ```
4. Register new hosted services:
   ```
   DeviceMonitorService
   SmsRetryConsumer
   DeadLetterProcessor
   OtpConsumerWorker (re-enabled with new dispatcher)
   ```
5. Add SignalR:
   ```csharp
   builder.Services.AddSignalR();
   app.MapHub<GatewayHub>("/gateway-hub");
   ```

#### [MODIFY] [SkillBuddy.Worker.csproj](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/SkillBuddy.Worker.csproj)

Add:
```xml
<PackageReference Include="Microsoft.AspNetCore.SignalR" Version="1.2.0" />
<ProjectReference Include="..\SkillBuddy.data\SkillBuddy.data.csproj" />
```

Change SDK from `Microsoft.NET.Sdk.Worker` to `Microsoft.NET.Sdk.Web` (required for Kestrel + SignalR).

---

### Component 11: Metrics API — `SkillBuddy.Worker`

#### [NEW] [GatewayMetricsEndpoints.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Gateway/Api/GatewayMetricsEndpoints.cs)

Minimal API endpoints mapped in `Program.cs`:

| Method     | Route                          | Response                     |
|:---        |:---                            |:---                          |
| `GET`      | `/api/gateway/devices`         | `List<DeviceStatusDto>`      |
| `GET`      | `/api/gateway/devices/{id}`    | `DeviceStatusDto`            |
| `GET`      | `/api/gateway/metrics`         | `GatewayMetricsDto`          |

---

### Component 12: Documentation Update

#### [MODIFY] [technical_documentation.md](file:///d:/myProject/skillbuddy/services/SkillBuddy/technical_documentation.md)

Add new sections covering:
- Gateway Manager architecture
- Device health scoring rules
- Multi-device failover flow
- Retry & dead-letter queue design
- New database tables
- New API endpoints
- New configuration options

All tables with proper column padding for raw markdown readability.

---

## File Tree Summary (New Files)

```
SkillBuddy.Entity/
  └── Gateway/
      ├── GatewayDeviceStatus.cs          [NEW]
      ├── DeadLetterSms.cs                [NEW]
      ├── SmsDeliveryLog.cs               [NEW]
      ├── HealthCategory.cs               [NEW]
      ├── HeartbeatDto.cs                 [NEW]
      ├── SmsDispatchRequest.cs           [NEW]
      ├── SmsDispatchResult.cs            [NEW]
      ├── DeviceStatusDto.cs              [NEW]
      └── GatewayMetricsDto.cs            [NEW]

SkillBuddy.data/
  └── Gateway/
      ├── IGatewayRepository.cs           [NEW]
      └── GatewayRepository.cs            [NEW]

SkillBuddy.Core/
  └── Messaging/
      └── QueueNames.cs                   [MODIFY]

SkillBuddy.Worker/
  ├── Migrations/
  │   └── 001_create_gateway_tables.sql   [NEW]
  ├── Gateway/
  │   ├── HealthScoreCalculator.cs        [NEW]
  │   ├── IGatewayDeviceRegistry.cs       [NEW]
  │   ├── GatewayDeviceRegistry.cs        [NEW]
  │   ├── ISmsDispatcher.cs               [NEW]
  │   ├── SmsDispatcher.cs                [NEW]
  │   ├── IFailoverEngine.cs              [NEW]
  │   ├── FailoverEngine.cs               [NEW]
  │   ├── DeviceMonitorService.cs         [NEW]
  │   ├── SmsRetryConsumer.cs             [NEW]
  │   ├── DeadLetterProcessor.cs          [NEW]
  │   ├── HeartbeatProcessor.cs           [NEW]
  │   ├── Hubs/
  │   │   └── GatewayHub.cs              [NEW]
  │   └── Api/
  │       └── GatewayMetricsEndpoints.cs  [NEW]
  ├── Configurations/
  │   └── GatewayOptions.cs               [NEW]
  ├── Otp/
  │   └── OtpConsumerWorker.cs            [MODIFY]
  ├── Program.cs                          [MODIFY]
  ├── SkillBuddy.Worker.csproj            [MODIFY]
  ├── appsettings.json                    [MODIFY]
  └── appsettings.Development.json        [MODIFY]
```

---

## Verification Plan

### Automated Tests
```powershell
# Build all projects
dotnet build SkillBuddy.sln

# Run existing tests to ensure no regressions
dotnet test SkillBuddy.Worker.Tests
```

### Manual Verification
1. Verify Worker starts with `dotnet run --project SkillBuddy.Worker`
2. Verify SignalR hub is accessible at `ws://localhost:5000/gateway-hub`
3. Verify API endpoints return expected JSON:
   - `GET /api/gateway/devices` → `[]` (empty initially)
   - `GET /api/gateway/metrics` → all-zero metrics
4. Verify RabbitMQ queues are declared on startup: `otp_queue`, `otp_sms-retry`, `otp_sms-dead-letter`, `otp_sms-delivery-status`
5. Run SQL migration against PostgreSQL and verify table creation

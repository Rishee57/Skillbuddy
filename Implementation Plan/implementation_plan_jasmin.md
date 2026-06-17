# Jasmin SMS Provider Integration for OTP Delivery

Replace the OTP logging-only behavior in `OtpConsumerWorker` with actual SMS delivery via Jasmin SMS Gateway, while keeping the worker loosely coupled to the SMS vendor through an `ISmsProvider` abstraction.

## Proposed Changes

### Component 1 — SMS Provider Abstraction & Models

New files under `SkillBuddy.Worker/Otp/Sms/`:

#### [NEW] [ISmsProvider.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/ISmsProvider.cs)
```csharp
public interface ISmsProvider
{
    Task<SmsResult> SendAsync(string to, string message, CancellationToken ct = default);
}
```
- Simple, vendor-agnostic abstraction. Worker depends only on this interface.

#### [NEW] [SmsResult.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/SmsResult.cs)
```csharp
public sealed record SmsResult(
    bool Success,
    string? MessageId = null,
    string? ErrorMessage = null,
    int? StatusCode = null);
```
- Immutable result record. `Success` distinguishes permanent vs transient failures. `MessageId` captures Jasmin's delivery identifier for correlation.

---

### Component 2 — Jasmin Configuration

#### [NEW] [JasminOptions.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Configurations/JasminOptions.cs)
```csharp
public class JasminOptions
{
    public const string SectionName = "Jasmin";
    public string BaseUrl { get; set; } = "http://127.0.0.1:1401";
    public string Username { get; set; } = string.Empty;
    public string Password { get; set; } = string.Empty;
    public string From { get; set; } = string.Empty;
    public int TimeoutSeconds { get; set; } = 30;
}
```
- Follows the existing `EmailOptions` pattern (`SectionName` constant + IOptions binding).
- Supports `Password` for Jasmin's standard HTTP API auth (username/password query params).

> [!NOTE]
> The Jasmin HTTP API uses `username`/`password` query parameters (not Bearer/API key). The `Password` field will carry the Jasmin user password. If your deployment uses an API key proxy in front of Jasmin, we can add an `ApiKey` field later.

---

### Component 3 — JasminSmsProvider Implementation

#### [NEW] [JasminSmsProvider.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/JasminSmsProvider.cs)

**Jasmin HTTP API** (confirmed from official docs):
```
GET/POST http://<host>:1401/send?username=X&password=X&to=X&from=X&content=X
```
Response: `"Success \"message-id\""` on success, error text otherwise.

**Implementation details:**
- Uses `IHttpClientFactory` via a named/typed `HttpClient` (`"JasminSms"`).
- Uses `IOptions<JasminOptions>` for configuration.
- Sends SMS via `GET` to `/send` with query parameters (URL-encoded).
- Parses response: if starts with `"Success"`, extracts the `message-id`.
- Returns `SmsResult` with `Success=true/false`, `MessageId`, `ErrorMessage`, `StatusCode`.
- Structured logging with `ILogger<JasminSmsProvider>` for every attempt and result.

**Retry policy (Polly):**
- Configured at `HttpClient` registration level using `Microsoft.Extensions.Http.Polly` (already in csproj).
- 3 retries with exponential backoff + jitter for transient HTTP errors (`HttpRequestException`, 5xx, 408).
- No retry on 4xx (permanent failure — bad credentials, invalid number).

---

### Component 4 — DI Registration (Program.cs)

#### [MODIFY] [Program.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Program.cs)

Add after the existing `EmailOptions` configuration:

```csharp
// Jasmin SMS configuration
builder.Services.Configure<JasminOptions>(builder.Configuration.GetSection(JasminOptions.SectionName));

// Jasmin SMS HttpClient with Polly retry
builder.Services.AddHttpClient("JasminSms", (sp, client) =>
{
    var opts = sp.GetRequiredService<IOptions<JasminOptions>>().Value;
    client.BaseAddress = new Uri(opts.BaseUrl);
    client.Timeout = TimeSpan.FromSeconds(opts.TimeoutSeconds);
})
.AddTransientHttpErrorPolicy(p => p.WaitAndRetryAsync(3,
    attempt => TimeSpan.FromSeconds(Math.Pow(2, attempt))
                + TimeSpan.FromMilliseconds(Random.Shared.Next(0, 1000))));

// SMS provider
builder.Services.AddSingleton<ISmsProvider, JasminSmsProvider>();
```

---

### Component 5 — OtpConsumerWorker Modification

#### [MODIFY] [OtpConsumerWorker.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/OtpConsumerWorker.cs)

**Changes:**
1. Add `ISmsProvider` constructor parameter.
2. Replace the TODO/logging block (lines 78–84) with:
   ```csharp
   var text = $"Your SkillBuddy verification code is {otpEvent.OtpCode}. Valid until {otpEvent.ExpiresAtUtc:u}.";
   var result = await _smsProvider.SendAsync(otpEvent.PhoneNumber, text, stoppingToken);

   if (result.Success)
   {
       _logger.LogInformation(
           "📲 OTP delivered | Phone: {Phone} | MessageId: {MessageId}",
           otpEvent.PhoneNumber, result.MessageId);
   }
   else
   {
       _logger.LogError(
           "📲 OTP delivery failed | Phone: {Phone} | Error: {Error} | StatusCode: {StatusCode}",
           otpEvent.PhoneNumber, result.ErrorMessage, result.StatusCode);
   }
   ```
3. **Failure handling** — follows the existing pattern:
   - **Send succeeds** → `BasicAckAsync` (already done on line 91).
   - **Send fails** (permanent, e.g., invalid number) → log error, `BasicAckAsync` (dead-letter or discard; don't retry bad data).
   - **Infrastructure exception** (`HttpRequestException` after retries exhausted) → caught in existing `catch` → `BasicNackAsync(requeue: false)` (existing line 96). This is consistent with how the `EmailConsumerWorker` handles errors.

---

### Component 6 — Configuration Files

#### [MODIFY] [appsettings.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.json)
Add `Jasmin` section with placeholder values:
```json
"Jasmin": {
    "BaseUrl": "http://127.0.0.1:1401",
    "Username": "",
    "Password": "",
    "From": "SkillBuddy",
    "TimeoutSeconds": 30
}
```

#### [MODIFY] [appsettings.Development.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.Development.json)
Add development Jasmin section:
```json
"Jasmin": {
    "BaseUrl": "http://localhost:1401",
    "Username": "dev_user",
    "Password": "dev_pass",
    "From": "SkillBuddy",
    "TimeoutSeconds": 30
}
```

#### [MODIFY] [docker-compose.yml](file:///d:/myProject/skillbuddy/docker/docker-compose.yml)
Add Jasmin env vars to `skillbuddy-worker` environment:
```yaml
- Jasmin__BaseUrl=http://jasmin:1401
- Jasmin__Username=${JASMIN_USERNAME:-dev_user}
- Jasmin__Password=${JASMIN_PASSWORD:-dev_pass}
- Jasmin__From=SkillBuddy
- Jasmin__TimeoutSeconds=30
```

#### [MODIFY] [SERVICES_CREDENTIALS.md](file:///d:/myProject/skillbuddy/docker/SERVICES_CREDENTIALS.md)
Add new section documenting Jasmin SMS Gateway credentials and env vars.

---

### Component 7 — Unit Tests

#### [NEW] [SkillBuddy.Worker.Tests.csproj](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/SkillBuddy.Worker.Tests.csproj)
New xUnit test project with:
- `xunit`, `xunit.runner.visualstudio`
- `Moq` for mocking
- `Microsoft.NET.Test.Sdk`
- Project reference to `SkillBuddy.Worker`

#### [NEW] [JasminSmsProviderTests.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/JasminSmsProviderTests.cs)
Tests:
- `SendAsync_ReturnsSuccess_WhenJasminRespondsWithSuccess` — mock `HttpMessageHandler` returns `"Success \"abc-123\""`, assert `Success=true`, `MessageId="abc-123"`.
- `SendAsync_ReturnsFailure_WhenJasminRespondsWithError` — mock returns error text, assert `Success=false`, `ErrorMessage` populated.
- `SendAsync_ReturnsFailure_WhenHttpException` — mock throws `HttpRequestException`, assert `Success=false`.
- `SendAsync_ReturnsFailure_OnTimeout` — mock throws `TaskCanceledException`, assert `Success=false`.

#### [NEW] [OtpConsumerWorkerTests.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/OtpConsumerWorkerTests.cs)
Test:
- Verify `OtpConsumerWorker` constructor accepts `ISmsProvider` (compile-time check via mock injection).
- Functional test is limited since `ExecuteAsync` depends on a live RabbitMQ channel — we'll verify the dependency wiring compiles and the provider is called via a lightweight integration test approach using mocked `IRabbitMqConnection`.

#### [MODIFY] [SkillBuddy.sln](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.sln)
Add the new test project to the solution.

---

### Component 8 — Documentation

#### [NEW] [README.md](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/README.md)
Short documentation covering:
- SMS provider architecture overview
- Configuration (appsettings / env vars)
- How to test locally
- How to run unit tests

---

## Open Questions

> [!IMPORTANT]
> **Jasmin deployment**: The Jasmin SMS Gateway itself is not in your docker-compose. Do you want me to add a Jasmin container to docker-compose.yml for local development, or will you connect to an external Jasmin instance?

> [!IMPORTANT]
> **OTP message template**: I'm using a simple inline message format: `"Your SkillBuddy verification code is {code}. Valid until {expiry}."` — do you have a specific template or branding you'd prefer?

> [!NOTE]
> **Password vs API Key**: The Jasmin HTTP API natively uses `username`/`password` query params. I'm omitting a separate `ApiKey` field since it's not part of the standard Jasmin API. If you have an API-key proxy in front of Jasmin, let me know and I'll add it.

---

## Verification Plan

### Automated Tests
```bash
cd services/SkillBuddy
dotnet test SkillBuddy.Worker.Tests/SkillBuddy.Worker.Tests.csproj --verbosity normal
```

### Build Verification
```bash
cd services/SkillBuddy
dotnet build SkillBuddy.Worker/SkillBuddy.Worker.csproj
```

### Manual Verification
- Confirm docker-compose starts the worker with Jasmin env vars: `docker-compose up skillbuddy-worker`
- If a Jasmin instance is available, publish a test OTP event to RabbitMQ and verify SMS delivery + structured log output.

---

## File Summary

| Status | File | Description |
|--------|------|-------------|
| **NEW** | `Worker/Otp/Sms/ISmsProvider.cs` | Provider abstraction interface |
| **NEW** | `Worker/Otp/Sms/SmsResult.cs` | Immutable result record |
| **NEW** | `Worker/Otp/Sms/JasminSmsProvider.cs` | Jasmin HTTP API implementation |
| **NEW** | `Worker/Configurations/JasminOptions.cs` | Options class for Jasmin config |
| **MODIFY** | `Worker/Otp/OtpConsumerWorker.cs` | Inject & call `ISmsProvider` |
| **MODIFY** | `Worker/Program.cs` | DI registration |
| **MODIFY** | `Worker/appsettings.json` | Add Jasmin section |
| **MODIFY** | `Worker/appsettings.Development.json` | Add dev Jasmin section |
| **MODIFY** | `docker/docker-compose.yml` | Add Jasmin env vars |
| **MODIFY** | `docker/SERVICES_CREDENTIALS.md` | Document Jasmin creds |
| **NEW** | `Worker.Tests/SkillBuddy.Worker.Tests.csproj` | Test project |
| **NEW** | `Worker.Tests/JasminSmsProviderTests.cs` | Provider unit tests |
| **NEW** | `Worker.Tests/OtpConsumerWorkerTests.cs` | Worker interaction tests |
| **MODIFY** | `SkillBuddy.sln` | Add test project |
| **NEW** | `Worker/README.md` | Configuration & testing docs |

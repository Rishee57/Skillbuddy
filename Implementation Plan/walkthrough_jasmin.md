# Walkthrough: Jasmin SMS Provider Integration

## Summary

Replaced the OTP logging-only behavior in `OtpConsumerWorker` with actual SMS delivery via the Jasmin SMS Gateway HTTP API, while keeping the worker loosely coupled through an `ISmsProvider` abstraction.

## Changes Made

### New Files (6)

| File | Purpose |
|------|---------|
| [ISmsProvider.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/ISmsProvider.cs) | Vendor-agnostic SMS provider interface |
| [SmsResult.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/SmsResult.cs) | Immutable result record with `Success`, `MessageId`, `ErrorMessage`, `StatusCode` |
| [JasminSmsProvider.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/Sms/JasminSmsProvider.cs) | Jasmin HTTP API implementation with structured logging and error handling |
| [JasminOptions.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Configurations/JasminOptions.cs) | IOptions config class (follows `EmailOptions` pattern) |
| [JasminSmsProviderTests.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/JasminSmsProviderTests.cs) | 8 unit tests for the provider |
| [OtpConsumerWorkerTests.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/OtpConsumerWorkerTests.cs) | 3 worker interaction tests |

### Modified Files (6)

| File | What Changed |
|------|-------------|
| [Program.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Program.cs) | Added `JasminOptions` binding, named `HttpClient` with Polly retry, `ISmsProvider` → `JasminSmsProvider` registration |
| [OtpConsumerWorker.cs](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/Otp/OtpConsumerWorker.cs) | Injected `ISmsProvider`, replaced TODO/logging with `SendAsync()` call + result logging |
| [appsettings.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.json) | Added `Jasmin` config section |
| [appsettings.Development.json](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/appsettings.Development.json) | Added dev Jasmin config |
| [docker-compose.yml](file:///d:/myProject/skillbuddy/docker/docker-compose.yml) | Added 5 Jasmin env vars to `skillbuddy-worker` |
| [SERVICES_CREDENTIALS.md](file:///d:/myProject/skillbuddy/docker/SERVICES_CREDENTIALS.md) | New 📱 Jasmin SMS Gateway section |

### New Project

| File | Purpose |
|------|---------|
| [SkillBuddy.Worker.Tests.csproj](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker.Tests/SkillBuddy.Worker.Tests.csproj) | xUnit test project (added to solution) |
| [README.md](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.Worker/README.md) | Worker configuration & testing docs |

---

## Key Design Decisions

1. **Provider abstraction** — `ISmsProvider` keeps the worker decoupled from Jasmin. Swapping to Twilio/MSG91 requires only a new implementation + one DI line change.

2. **Polly retry at HttpClient level** — 3 retries with exponential backoff + jitter, configured in `Program.cs` via `AddPolicyHandler`. This is the idiomatic .NET approach (vs. retry inside the provider).

3. **`SmsResult` instead of exceptions** — The provider returns a result object rather than throwing on failures. This lets the worker make informed ack/nack decisions without try/catch coupling.

4. **Ack strategy** — After Polly exhausts retries, the message is acknowledged (not requeued). Permanent failures (bad phone number, insufficient credit) should not be retried. This is consistent with how `EmailConsumerWorker` handles errors.

---

## Test Results

```
Test Run Successful.
Total tests: 11
     Passed: 11
 Total time: 10.77 Seconds
```

| Test | Scenario |
|------|----------|
| `SendAsync_ReturnsSuccess_WhenJasminRespondsWithSuccess` | Happy path — verifies message-id extraction |
| `SendAsync_ExtractsMessageId_FromSuccessResponse` | Message-id parsing |
| `SendAsync_ReturnsFailure_WhenJasminRespondsWithError` | Gateway error text |
| `SendAsync_ReturnsFailure_WhenHttpStatusIsError` | 5xx response |
| `SendAsync_ReturnsFailure_WhenHttpExceptionOccurs` | Connection refused |
| `SendAsync_ReturnsFailure_OnTimeout` | Request timeout |
| `SendAsync_ReturnsFailure_WhenPhoneNumberIsEmpty` | Input validation |
| `SendAsync_ReturnsFailure_WhenMessageIsEmpty` | Input validation |
| `Constructor_AcceptsISmsProvider` | DI wiring compile check |
| `StartAsync_DoesNotThrow_WhenRabbitMqConnectionFails` | Graceful RabbitMQ failure |
| `ExecuteAsync_ReturnsImmediately_WhenChannelIsNull` | Null channel guard |

---

## Before Production

- **Provide real Jasmin credentials** via environment variables or a secrets vault
- **Add a Jasmin container** to `docker-compose.yml` if self-hosting, or point `JASMIN_BASE_URL` to your external instance
- **Consider HTTPS** for the Jasmin API endpoint
- **Rate limiting / throttling** — implement if Jasmin enforces rate limits
- **DLR callbacks** — future work to capture delivery receipts

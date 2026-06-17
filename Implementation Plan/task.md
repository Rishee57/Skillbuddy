# Task: Login/Register Modal Full Refactor

## Layer 1 — Entity DTOs (SkillBuddy.Entity)
-    `Auth/LoginRequest.cs` — clean up, ensure LoginRequest is lean
-     `Auth/RegisterRequest.cs` — firstName, lastName, email, password, phoneNumber, otpCode, acceptedTerms
-     `Auth/OtpRequest.cs` — SendOtpRequest, VerifyOtpRequest (move from frontend Models)
-     `Auth/AuthResponse.cs` — shared auth result DTO

## Layer 2 — Data Layer (SkillBuddy.data)
-     `Auth/IAuthRepository.cs` — interface: UserExistsByPhone, CreateUser, GetUserByPhone
-     `Auth/AuthRepository.cs` — implements IAuthRepository using DataManager

## Layer 3 — BLL (SkillBuddy.BLL)
-     `Auth/IOtpService.cs` — interface for OTP (move from frontend Services)
-     `Auth/OtpService.cs` — move & refactor from frontend/Services/OtpService.cs
-     `Auth/IAuthService.cs` — interface: SendOtp, VerifyOtp, Login, Register
-     `Auth/AuthService.cs` — orchestrates OTP + user creation/login via IAuthRepository

## Layer 4 — Frontend Controller (SkillBuddy.frontend)
-     `Models/Auth/OtpModels.cs` — keep only frontend-specific thin view models (or remove if all moved to Entity)
-     `Controllers/AccountController.cs` —   Login endpoint, inject IAuthService (BLL), make it thin
-     `Program.cs` — re-register services (IOtpService → BLL, IAuthService → BLL)

## Layer 5 — Frontend JS (wwwroot/js)
-     `submit/common.js` — named API stubs: sendLoginOtp, verifyLoginOtp, sendRegisterOtp, verifyRegisterOtp, submitLogin, submitRegistration
-     `submit/login.js` — use named API, UX states (Sending.../Confirming.../Logging in...), modal:reset handler
-     `validator/registerForm.js` — use named API, UX states, modal:reset, min-2 char name rules
-     `modal.js` — full reset on hidden.bs.modal, dispatch modal:reset event
-     `formToggle.js` — clear messages + validation state on section switch

## Layer 6 — Razor Markup (Views)
-     `Views/Shared/Modal/LoginModal.cshtml` — fix close button, replace javascript:void(0) → buttons, move error/success into sections, rename "Next"→"Register",   d-none

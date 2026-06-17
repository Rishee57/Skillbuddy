# Login/Register Modal — Full Refactor Plan

## Overview

The existing codebase already has a layered JS module architecture in `main.js` that wires up `formToggle.js`, `modal.js`, `submit/login.js`, and `validator/registerForm.js`. The modal markup in `LoginModal.cshtml` is the entry point rendered server-side.

This plan repairs the markup, expands existing JS modules, and ensures all 10 requirements are met — without duplicating logic or breaking the existing module graph.

---

## Architecture Decision

> [!IMPORTANT]
> Logic stays in the existing JS modules — **not** in an inline `<script>` inside the partial. This avoids double-initialization conflicts with `main.js` (which already calls `initModal()`, `initLoginForm()`, `initRegisterForm()`). The partial only needs clean, correct markup.

The JS module call chain is:
```
main.js (DOMContentLoaded)
  ├── initModal()          ← modal.js      (show/hide/reset events)
  ├── initLoginForm()      ← submit/login.js  (phone OTP + login submit)
  └── initRegisterForm()   ← validator/registerForm.js (all fields + phone OTP + register submit)
```

---

## Open Questions

> [!NOTE]
> The spec says OTP is 4-6 digits; the existing code validates for exactly 6 digits and the `LoginRequest` entity has a `[RegularExpression(@"^\d{6}$")]` constraint. The plan keeps **6 digits** to match the backend entity — the "Confirm" button text per spec will still be used. Let me know if you need 4-6 instead.

---

## Proposed Changes

### LoginModal.cshtml — Markup Fixes

#### [MODIFY] [LoginModal.cshtml](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/Views/Shared/Modal/LoginModal.cshtml)

- Fix malformed `aria-label="Close dialog"style=...` → add space, remove inline `background-color: darkgray` (CSS class handles it)
- Replace `javascript:void(0)` on anchor tags → convert `#showRegisterForm`, `#showLoginForm`, `#correctLoginPhoneLink`, `#correctPhoneLink` to `<button type="button">` styled as links
- Remove `style="display: none;"` from `#registerFormSection` → use Bootstrap `d-none` class instead (matches `formToggle.js` which uses `style.display`)
- Fix register submit button: rename "Next" → "Register"  
- Remove the `#error`/`#success` `<p>` elements that float outside form sections → move them inside each respective form section so clearing per-section is clean
- Add `aria-labelledby` that dynamically updates — handled in JS via `modal.js`
- Keep all existing CSS in `<style>` block; remove only the inline `background-color` from close button

---

### modal.js — Full Reset on hidden.bs.modal

#### [MODIFY] [modal.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/modal.js)

Add a `resetModal()` function that:
- Calls `toggleForms(false)` (show login, hide register) — already done
- Resets all input values to empty
- Removes `is-valid`/`is-invalid` classes from all inputs
- Dispatches a custom `modal:reset` event for login/register init functions to listen to and reset their internal `flowState`

---

### formToggle.js — Clear Messages on Switch

#### [MODIFY] [formToggle.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/formToggle.js)

On `toggleForms()`:
- Clear `#loginError`, `#loginSuccess`, `#registerError`, `#registerSuccess` text
- Remove `is-valid`/`is-invalid` from visible inputs in the section being hidden

---

### submit/common.js — Named API Placeholder Functions

#### [MODIFY] [common.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/submit/common.js)

Replace generic `sendOtp` / `verifyOtp` with named, clearly separated stubs:
```js
sendLoginOtp(phone)       → POST /account/send-otp (login context)
verifyLoginOtp(phone, otp)→ POST /account/verify-otp (login context)
sendRegisterOtp(phone)    → POST /account/send-otp (register context)
verifyRegisterOtp(phone, otp) → POST /account/verify-otp (register context)
submitLogin(payload)      → POST /account/login
submitRegistration(payload) → POST /account/register
```

---

### submit/login.js — Full OTP UX + Reset Handler

#### [MODIFY] [login.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/submit/login.js)

- Swap `sendOtp` / `verifyOtp` imports → `sendLoginOtp`, `verifyLoginOtp`, `submitLogin`
- Change action button text during async: `Sending...` / `Confirming...` / `Logging in...`
- On OTP verify success → show `#loginSuccess` text
- On any error → show `#loginError` text
- Listen to `modal:reset` event to reset `loginFlowState` back to `"phone"` + restore UI
- Fix "Wrong number?" link → button element (already planned in markup)

---

### validator/registerForm.js — Full OTP UX + Reset Handler + Named API

#### [MODIFY] [registerForm.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/validator/registerForm.js)

- Swap `sendOtp` / `verifyOtp` → `sendRegisterOtp`, `verifyRegisterOtp`, `submitRegistration`
- Async button state text: `Sending...` / `Confirming...` / `Creating account...`
- On success → show `#registerSuccess`
- On error → show `#registerError`
- Listen to `modal:reset` → reset `flowState` + restore UI + clear all inputs + remove validation classes
- Fix submit button label: "Register" instead of "Next"

---

### Validation Rule Update — min 2 chars for names

#### [MODIFY] [registerForm.js](file:///d:/myProject/skillbuddy/services/SkillBuddy/SkillBuddy.frontend/wwwroot/js/validator/registerForm.js)

Per spec: first/last name min 2 chars. Current `rules.required` only checks non-empty. Update field validators to use array form with `rules.minLength(2)`:
```js
validator: [
  { rule: rules.required, message: "First name is required." },
  { rule: rules.minLength(2), message: "Min 2 characters required." }
]
```

---

## Files Changed Summary

| File | Change |
|------|--------|
| `Views/Shared/Modal/LoginModal.cshtml` | Markup fixes, accessibility, remove inline styles |
| `wwwroot/js/modal.js` | Full reset on `hidden.bs.modal` + `modal:reset` event |
| `wwwroot/js/formToggle.js` | Clear messages + validation state on switch |
| `wwwroot/js/submit/common.js` | Named API placeholder functions |
| `wwwroot/js/submit/login.js` | Named API, UX states, reset handler |
| `wwwroot/js/validator/registerForm.js` | Named API, UX states, reset handler, min-2 name rules |

---

## Verification Plan

### Manual Verification
1. Open modal → Login section shown, Register hidden
2. Click "Register Now" → switches cleanly, messages cleared
3. Click "Login Here" → switches back cleanly
4. Enter invalid phone → shows Bootstrap invalid feedback
5. Enter valid phone, click Verify → "Sending..." state, then OTP mode
6. Enter wrong OTP, click Confirm → shows error
7. Enter correct OTP (simulated) → shows verified state, Login button enabled
8. Click Login → "Logging in..." state, then success/error shown in `#loginSuccess`/`#loginError`
9. Same flow for registration with all field validations
10. Close modal → all state resets on reopen

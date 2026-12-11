# 7*Stars Security Policy

## 1. Authentication
- Hash passwords using Argon2id.
- Use secure session or token management.
- Support email or phone verification.
- Require MFA for Owner and privileged accounts.
- Apply login rate limits and account lockout protections.

## 2. Authorization
- Enforce permissions on the backend.
- Never trust role information supplied by clients.
- Verify resource ownership on every protected request.
- Deny access by default.

## 3. Owner Exclusive Controls
Only the Owner may:
- Change platform-wide fees and commissions.
- Modify protected platform settings.
- Configure payment providers.
- Grant or revoke privileged roles.
- Change platform-wide policies.
- Approve or reject employer advertisements.
- Control platform-wide operational settings.

These restrictions must be enforced server-side.

## 4. Admin and Staff
- Admin permissions must be explicitly granted.
- Staff permissions must be limited to assigned duties.
- Neither Admin nor Staff can override Owner-only controls.
- All privileged actions must be audited.

## 5. Employer and Worker Data
- Employers can access only authorized company data.
- Workers can access only their own private information.
- CV files must use private storage.
- File downloads require authorization.
- Validate uploaded file types and sizes.

## 6. Payment Security
- Verify payment provider webhooks.
- Use idempotency keys for payment processing.
- Never trust payment success claims from clients.
- Keep provider secrets outside source control.
- Record payment events for reconciliation.

## 7. AI Security
- Enforce user-specific AI quotas.
- Protect API keys and provider credentials.
- Prevent cross-user data exposure.
- Validate AI inputs and outputs.
- Do not expose private CV or application data without authorization.

## 8. Audit and Monitoring
- Record sensitive account and settings changes.
- Record approval and payment events.
- Protect audit logs against unauthorized modification.
- Never log passwords, tokens, or payment secrets.

## 9. Deployment
- Use HTTPS.
- Store secrets in environment variables or a secret manager.
- Apply database backups and recovery procedures.
- Keep dependencies updated.
- Run automated security and test checks.

## 10. Incident Response
- Revoke compromised credentials.
- Preserve relevant audit records.
- Investigate affected accounts and resources.
- Restore from verified backups when necessary.

## Status
Security requirements documented.
Implementation and security testing are still pending.

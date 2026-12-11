# 7*Stars Database Design

## 1. Database
PostgreSQL is the primary relational database.

Use UUID primary keys, UTC timestamps,
foreign keys, indexes, and database constraints.

## 2. Core Tables

### users
- id
- email
- phone
- password_hash
- full_name
- status
- created_at
- updated_at

### roles
- id
- name
- description

### user_roles
- user_id
- role_id
- assigned_by
- created_at

### companies
- id
- owner_user_id
- name
- description
- verification_status
- created_at

### jobs
- id
- company_id
- created_by
- title
- description
- location
- salary_min
- salary_max
- status
- approval_status
- approved_by
- approved_at
- created_at

### applications
- id
- job_id
- worker_user_id
- cv_file_id
- status
- created_at

### subscriptions
- id
- user_id
- plan
- status
- starts_at
- expires_at

### payments
- id
- user_id
- provider
- provider_reference
- amount
- currency
- status
- idempotency_key
- created_at

### ai_usage
- id
- user_id
- service_name
- units_used
- created_at

### platform_settings
- id
- setting_key
- setting_value
- updated_by
- updated_at

### approvals
- id
- resource_type
- resource_id
- requested_by
- reviewed_by
- decision
- reviewed_at

### audit_logs
- id
- actor_user_id
- action
- resource_type
- resource_id
- metadata
- created_at

## 3. Important Rules

- Only Owner can modify protected platform settings.
- Admin and Staff permissions must be explicitly granted.
- Employers can manage only their authorized companies and jobs.
- Job advertisements require approval before publication.
- Workers can access only their own private application data.
- Payment provider references must be unique.
- Payment processing must support idempotency.
- CV files must use private storage and authorized access.

## 4. Data Integrity

- Use foreign keys for relationships.
- Index frequently queried columns.
- Use database transactions for payment and approval workflows.
- Store timestamps in UTC.
- Never store plaintext passwords or payment secrets.

## 5. Future Extensions

- Notifications
- Saved jobs
- Job categories
- Skills and worker experience
- AI recommendations
- Employer verification
- Refunds and payment reconciliation

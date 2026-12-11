# 7*Stars System Architecture

## 1. Product Overview
7*Stars is an AI-powered Myanmar job marketplace
for Android and web platforms.

Both platforms use one shared backend and database.

## 2. System Architecture

- Android: Flutter
- Website: TypeScript and React
- Backend: Python and FastAPI
- Database: PostgreSQL
- API: REST API /api/v1
- Database migrations: Alembic
- Backend ORM: SQLAlchemy

## 3. User Roles

### Owner
- Full platform control.
- Manage platform policies and settings.
- Configure service fees and commissions.
- Approve or reject employer advertisements.
- Manage privileged roles and permissions.
- Control payment configurations.

### Admin
- Manage assigned platform operations.
- Review reports and moderate content.
- Cannot override Owner-only settings.

### Staff
- Perform assigned operational tasks.
- Access only authorized resources.

### Employer
- Create company profiles.
- Publish job applications after approval.
- Manage job listings and applicants.

### Worker
- Create and manage profiles.
- Upload CVs.
- Search and apply for jobs.

## 4. Core Modules

- Authentication and authorization
- User and role management
- Employer and company management
- Job listings and applications
- Owner approval workflow
- AI services
- Subscription management
- Payment integrations
- Notifications
- Audit logging
- Platform settings

## 5. Security Architecture

- Server-side role-based access control.
- Owner-only protected operations.
- Resource ownership verification.
- Secure password hashing.
- Privileged account MFA.
- Audit logs for sensitive operations.
- Payment webhook verification.
- Private CV and document storage.

## 6. Development Strategy

Start with a modular monolith.
Keep modules separated so they can evolve independently.

Do not introduce microservices until justified by scale.

## 7. Project Status

Architecture documentation in progress.
No production services are implemented yet.

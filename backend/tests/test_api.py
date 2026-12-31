from uuid import uuid4


def owner_headers(client):
    response = client.post(
        "/api/v1/auth/login",
        json={
            "email": "owner@example.com",
            "password": "OwnerTestPassword123!",
        },
    )
    assert response.status_code == 200
    return {
        "Authorization": f"Bearer {response.json()['access_token']}"
    }


def test_health(client):
    response = client.get("/api/v1/health")
    assert response.status_code == 200
    assert response.json()["status"] == "healthy"


def test_authentication(client):
    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201
    assert register.json()["role"] == "worker"

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200

    token = login.json()["access_token"]
    me = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert me.status_code == 200
    assert me.json()["email"] == email

    wrong = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": "WrongPassword123!"},
    )
    assert wrong.status_code == 401


def test_authentication_rejects_missing_and_invalid_tokens(client):
    missing = client.get("/api/v1/auth/me")
    assert missing.status_code == 401

    invalid = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": "Bearer invalid.token.value"},
    )
    assert invalid.status_code == 401


def test_authentication_rejects_inactive_user_token(client):
    from backend.app.core.database import get_db
    from backend.app.models import User

    email = f"inactive-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Inactive Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    token = login.json()["access_token"]

    session_generator = client.app.dependency_overrides[get_db]()
    session = next(session_generator)
    try:
        user = session.query(User).filter_by(email=email).one()
        user.is_active = False
        session.commit()
    finally:
        session.close()
        session_generator.close()

    response = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert response.status_code == 401


def test_owner_user_management_and_audit(client):
    headers = owner_headers(client)

    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Management Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201
    user_id = register.json()["id"]

    # Owner can list users
    users = client.get("/api/v1/owner/users", headers=headers)
    assert users.status_code == 200

    # Worker cannot access Owner API
    worker_login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    worker_headers = {
        "Authorization": f"Bearer {worker_login.json()['access_token']}"
    }
    denied = client.get(
        "/api/v1/owner/users",
        headers=worker_headers,
    )
    assert denied.status_code == 403

    # Owner changes Worker to Staff
    role = client.patch(
        f"/api/v1/owner/users/{user_id}/role",
        headers=headers,
        json={"role": "staff"},
    )
    assert role.status_code == 200
    assert role.json()["role"] == "staff"

    # Owner disables account
    disabled = client.patch(
        f"/api/v1/owner/users/{user_id}/status",
        headers=headers,
        json={"is_active": False},
    )
    assert disabled.status_code == 200
    assert disabled.json()["is_active"] is False

    # Disabled account cannot log in
    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 403

    # Owner role cannot be assigned through this endpoint
    owner = client.post(
        "/api/v1/auth/login",
        json={
            "email": "owner@example.com",
            "password": "OwnerTestPassword123!",
        },
    )
    owner_id = owner.json()["user"]["id"]

    protected = client.patch(
        f"/api/v1/owner/users/{owner_id}/role",
        headers=headers,
        json={"role": "owner"},
    )
    assert protected.status_code == 400

    # Audit records are present
    logs = client.get("/api/v1/owner/audit-logs", headers=headers)
    assert logs.status_code == 200

    actions = {log["action"] for log in logs.json()}
    assert "user.role_updated" in actions
    assert "user.status_updated" in actions


def test_owner_platform_settings_and_audit(client):
    headers = owner_headers(client)

    response = client.get("/api/v1/owner/settings", headers=headers)
    assert response.status_code == 200

    settings = {
        item["setting_key"]: item["setting_value"]
        for item in response.json()
    }

    assert settings["service_fee_percent"] == 0.0
    assert settings["free_plan_enabled"] is True
    assert settings["maintenance_mode"] is False

    updated = client.patch(
        "/api/v1/owner/settings/service_fee_percent",
        headers=headers,
        json={"value": 5.5},
    )
    assert updated.status_code == 200
    assert updated.json()["setting_value"] == 5.5

    logs = client.get("/api/v1/owner/audit-logs", headers=headers)
    assert logs.status_code == 200

    setting_logs = [
        log for log in logs.json()
        if log["action"] == "platform.setting_updated"
    ]
    assert len(setting_logs) == 1
    assert setting_logs[0]["details"]["old_value"] == 0.0
    assert setting_logs[0]["details"]["new_value"] == 5.5


def test_worker_cannot_access_platform_settings(client):
    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Settings Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    read = client.get("/api/v1/owner/settings", headers=headers)
    assert read.status_code == 403

    update = client.patch(
        "/api/v1/owner/settings/maintenance_mode",
        headers=headers,
        json={"value": True},
    )
    assert update.status_code == 403


def test_platform_setting_validation(client):
    headers = owner_headers(client)

    invalid_percent = client.patch(
        "/api/v1/owner/settings/service_fee_percent",
        headers=headers,
        json={"value": 101},
    )
    assert invalid_percent.status_code == 422

    invalid_boolean = client.patch(
        "/api/v1/owner/settings/maintenance_mode",
        headers=headers,
        json={"value": "yes"},
    )
    assert invalid_boolean.status_code == 422

    unknown = client.patch(
        "/api/v1/owner/settings/unknown_setting",
        headers=headers,
        json={"value": True},
    )
    assert unknown.status_code == 404


def test_owner_assigns_and_revokes_admin_permissions(client):
    from backend.app.models import AVAILABLE_PERMISSIONS

    owner = owner_headers(client)
    email = f"admin-{uuid4().hex[:8]}@example.com"
    password = "AdminTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Permission Test Admin",
            "password": password,
        },
    )
    assert register.status_code == 201
    user_id = register.json()["id"]

    role = client.patch(
        f"/api/v1/owner/users/{user_id}/role",
        headers=owner,
        json={"role": "admin"},
    )
    assert role.status_code == 200

    permissions = ["users.view", "jobs.view", "reports.view"]

    assigned = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": permissions},
    )
    assert assigned.status_code == 200
    assert {item["permission_key"] for item in assigned.json()} == set(permissions)

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    admin_headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    mine = client.get(
        "/api/v1/permissions/me",
        headers=admin_headers,
    )
    assert mine.status_code == 200
    assert mine.json()["role"] == "admin"
    assert set(mine.json()["permissions"]) == set(permissions)

    # Admin cannot access Owner-only APIs.
    denied = client.get(
        "/api/v1/owner/users",
        headers=admin_headers,
    )
    assert denied.status_code == 403

    # Owner can inspect assigned permissions.
    inspected = client.get(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
    )
    assert inspected.status_code == 200
    assert {item["permission_key"] for item in inspected.json()} == set(permissions)

    # Empty list revokes every permission.
    revoked = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": []},
    )
    assert revoked.status_code == 200
    assert revoked.json() == []

    mine_after_revoke = client.get(
        "/api/v1/permissions/me",
        headers=admin_headers,
    )
    assert mine_after_revoke.status_code == 200
    assert mine_after_revoke.json()["permissions"] == []

    logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    assert logs.status_code == 200
    permission_logs = [
        item for item in logs.json()
        if item["action"] == "user.permissions_updated"
        and item["target_user_id"] == user_id
    ]
    assert len(permission_logs) == 2
    assert any(item["details"]["new_permissions"] == [] for item in permission_logs)


def test_permission_assignment_validation_and_role_protection(client):
    owner = owner_headers(client)

    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Permission Validation Worker",
            "password": password,
        },
    )
    assert register.status_code == 201
    user_id = register.json()["id"]

    # Worker cannot receive Admin/Staff permissions.
    forbidden_role = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": ["users.view"]},
    )
    assert forbidden_role.status_code == 400

    # Unknown permission keys are rejected.
    role = client.patch(
        f"/api/v1/owner/users/{user_id}/role",
        headers=owner,
        json={"role": "staff"},
    )
    assert role.status_code == 200

    invalid = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": ["unknown.permission"]},
    )
    assert invalid.status_code == 422

    duplicate = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": ["users.view", "users.view"]},
    )
    assert duplicate.status_code == 422

    # Staff cannot manage permissions or access Owner APIs.
    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    staff_headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    denied = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=staff_headers,
        json={"permissions": ["users.view"]},
    )
    assert denied.status_code == 403


def test_owner_and_worker_effective_permissions(client):
    owner = owner_headers(client)

    owner_me = client.get(
        "/api/v1/permissions/me",
        headers=owner,
    )
    assert owner_me.status_code == 200
    assert set(owner_me.json()["permissions"]) == {
        "users.view",
        "users.manage",
        "companies.view",
        "companies.verify",
        "jobs.view",
        "jobs.approve",
        "payments.view",
        "reports.view",
        "support.manage",
    }

    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Permission Read Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    worker_headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    worker_me = client.get(
        "/api/v1/permissions/me",
        headers=worker_headers,
    )
    assert worker_me.status_code == 200
    assert worker_me.json()["permissions"] == []


def test_registration_limits_default_to_unlimited(client):
    for index in range(2):
        response = client.post(
            "/api/v1/auth/register",
            json={
                "email": f"unlimited-{uuid4().hex[:8]}@example.com",
                "full_name": f"Unlimited Worker {index}",
                "password": "WorkerTestPassword123!",
            },
        )
        assert response.status_code == 201
        assert response.json()["role"] == "worker"


def test_total_user_registration_limit(client):
    headers = owner_headers(client)

    updated = client.patch(
        "/api/v1/owner/settings/max_total_users",
        headers=headers,
        json={"value": 1},
    )
    assert updated.status_code == 200
    assert updated.json()["setting_value"] == 1

    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": f"blocked-total-{uuid4().hex[:8]}@example.com",
            "full_name": "Blocked Worker",
            "password": "WorkerTestPassword123!",
        },
    )
    assert response.status_code == 403
    assert "total user" in response.json()["detail"].lower()


def test_worker_registration_limit(client):
    headers = owner_headers(client)

    updated = client.patch(
        "/api/v1/owner/settings/max_workers",
        headers=headers,
        json={"value": 1},
    )
    assert updated.status_code == 200

    first = client.post(
        "/api/v1/auth/register",
        json={
            "email": f"allowed-{uuid4().hex[:8]}@example.com",
            "full_name": "Allowed Worker",
            "password": "WorkerTestPassword123!",
        },
    )
    assert first.status_code == 201

    second = client.post(
        "/api/v1/auth/register",
        json={
            "email": f"blocked-{uuid4().hex[:8]}@example.com",
            "full_name": "Blocked Worker",
            "password": "WorkerTestPassword123!",
        },
    )
    assert second.status_code == 403
    assert "worker" in second.json()["detail"].lower()


def test_registration_limit_setting_validation(client):
    headers = owner_headers(client)

    # Zero means unlimited and is a valid setting.
    for key in ("max_total_users", "max_workers", "max_employers"):
        valid = client.patch(
            f"/api/v1/owner/settings/{key}",
            headers=headers,
            json={"value": 0},
        )
        assert valid.status_code == 200
        assert valid.json()["setting_value"] == 0

    # Negative, fractional and boolean values must be rejected.
    for value in (-1, 1.5, True):
        invalid = client.patch(
            "/api/v1/owner/settings/max_workers",
            headers=headers,
            json={"value": value},
        )
        assert invalid.status_code == 422


def test_employer_registration_success_and_login(client):
    email = f"employer-{uuid4().hex[:8]}@example.com"

    response = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": email,
            "full_name": "Test Employer",
            "password": "EmployerTestPassword123!",
        },
    )

    assert response.status_code == 201
    assert response.json()["role"] == "employer"
    assert response.json()["email"] == email

    login = client.post(
        "/api/v1/auth/login",
        json={
            "email": email,
            "password": "EmployerTestPassword123!",
        },
    )
    assert login.status_code == 200

    token = login.json()["access_token"]
    me = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert me.status_code == 200
    assert me.json()["role"] == "employer"


def test_employer_registration_disabled_by_owner(client):
    headers = owner_headers(client)

    updated = client.patch(
        "/api/v1/owner/settings/employer_registration_enabled",
        headers=headers,
        json={"value": False},
    )
    assert updated.status_code == 200

    response = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": f"disabled-{uuid4().hex[:8]}@example.com",
            "full_name": "Disabled Employer",
            "password": "EmployerTestPassword123!",
        },
    )

    assert response.status_code == 403
    assert "disabled" in response.json()["detail"].lower()


def test_employer_registration_limit(client):
    headers = owner_headers(client)

    updated = client.patch(
        "/api/v1/owner/settings/max_employers",
        headers=headers,
        json={"value": 1},
    )
    assert updated.status_code == 200

    first = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": f"allowed-{uuid4().hex[:8]}@example.com",
            "full_name": "Allowed Employer",
            "password": "EmployerTestPassword123!",
        },
    )
    assert first.status_code == 201

    second = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": f"blocked-{uuid4().hex[:8]}@example.com",
            "full_name": "Blocked Employer",
            "password": "EmployerTestPassword123!",
        },
    )
    assert second.status_code == 403
    assert "employer" in second.json()["detail"].lower()


def test_employer_registration_duplicate_email(client):
    email = f"duplicate-{uuid4().hex[:8]}@example.com"
    payload = {
        "email": email,
        "full_name": "Duplicate Employer",
        "password": "EmployerTestPassword123!",
    }

    first = client.post(
        "/api/v1/auth/register/employer",
        json=payload,
    )
    assert first.status_code == 201

    second = client.post(
        "/api/v1/auth/register/employer",
        json=payload,
    )
    assert second.status_code == 409


def test_employer_registration_ignores_client_role(client):
    response = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": f"role-test-{uuid4().hex[:8]}@example.com",
            "full_name": "Role Test Employer",
            "password": "EmployerTestPassword123!",
            "role": "owner",
        },
    )

    assert response.status_code == 201
    assert response.json()["role"] == "employer"


def register_employer_headers(client):
    email = f"employer-{uuid4().hex[:8]}@example.com"
    password = "EmployerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": email,
            "full_name": "Test Employer",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200

    headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }
    profile = client.patch(
        "/api/v1/auth/me",
        headers=headers,
        json={"phone_number": "+959123456789"},
    )
    assert profile.status_code == 200

    return headers


def company_payload(name="Test Company"):
    return {
        "name": name,
        "business_type": "Technology",
        "address": "Yangon, Myanmar",
        "phone": "+959123456789",
        "contact_email": "contact@example.com",
        "description": "Test company description",
    }


def test_employer_can_create_and_list_own_company(client):
    employer = register_employer_headers(client)

    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload(),
    )
    assert created.status_code == 201
    assert created.json()["status"] == "pending"

    company_id = created.json()["id"]

    mine = client.get(
        "/api/v1/companies/me",
        headers=employer,
    )
    assert mine.status_code == 200
    assert len(mine.json()) == 1
    assert mine.json()[0]["id"] == company_id

    # A different Employer must not see this company.
    another_employer = register_employer_headers(client)
    another_mine = client.get(
        "/api/v1/companies/me",
        headers=another_employer,
    )
    assert another_mine.status_code == 200
    assert another_mine.json() == []


def test_company_creation_rejects_placeholder_values(client):
    employer = register_employer_headers(client)

    for field in (
        "name",
        "business_type",
        "address",
        "phone",
        "contact_email",
        "description",
        "logo_url",
    ):
        payload = company_payload()
        payload[field] = "string"
        response = client.post(
            "/api/v1/companies",
            headers=employer,
            json=payload,
        )
        assert response.status_code == 422, field

    for value in ("null", "undefined", "placeholder", "unknown"):
        payload = company_payload(value)
        response = client.post(
            "/api/v1/companies",
            headers=employer,
            json=payload,
        )
        assert response.status_code == 422, value


def test_exact_test_placeholder_is_rejected_case_insensitively(client):
    employer = register_employer_headers(client)

    for field in (
        "name",
        "business_type",
        "address",
        "phone",
        "contact_email",
        "description",
        "logo_url",
    ):
        payload = company_payload()
        payload[field] = "  TeSt  "
        response = client.post(
            "/api/v1/companies",
            headers=employer,
            json=payload,
        )
        assert response.status_code == 422, field
        assert "placeholder" in str(response.json()).lower(), field


def test_company_creation_rejects_whitespace_required_fields(client):
    employer = register_employer_headers(client)

    for field in (
        "name",
        "business_type",
        "address",
        "phone",
        "contact_email",
    ):
        payload = company_payload()
        payload[field] = "   \t  "
        response = client.post(
            "/api/v1/companies",
            headers=employer,
            json=payload,
        )
        assert response.status_code == 422, field


def test_valid_company_creation_trims_values_and_allows_test_in_name(client):
    employer = register_employer_headers(client)
    payload = company_payload("  Test Systems Ltd  ")
    payload["business_type"] = "  Technology  "

    response = client.post(
        "/api/v1/companies",
        headers=employer,
        json=payload,
    )

    assert response.status_code == 201
    assert response.json()["name"] == "Test Systems Ltd"
    assert response.json()["business_type"] == "Technology"


def test_worker_cannot_create_company(client):
    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    response = client.post(
        "/api/v1/companies",
        headers=headers,
        json=company_payload(),
    )
    assert response.status_code == 403


def test_owner_can_list_and_approve_company(client):
    employer = register_employer_headers(client)

    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Approval Test Company"),
    )
    assert created.status_code == 201
    company_id = created.json()["id"]

    owner = owner_headers(client)

    pending = client.get(
        "/api/v1/owner/companies?status=pending",
        headers=owner,
    )
    assert pending.status_code == 200
    assert any(item["id"] == company_id for item in pending.json())

    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    assert approved.json()["status"] == "approved"

    logs = client.get(
        "/api/v1/owner/audit-logs",
        headers=owner,
    )
    assert logs.status_code == 200
    assert any(
        item["action"] == "company.reviewed"
        for item in logs.json()
    )


def test_owner_rejection_requires_reason_and_blocks_second_review(client):
    employer = register_employer_headers(client)

    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Rejection Test Company"),
    )
    assert created.status_code == 201
    company_id = created.json()["id"]

    owner = owner_headers(client)

    missing_reason = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "rejected"},
    )
    assert missing_reason.status_code == 422

    whitespace_reason = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "rejected", "rejection_reason": "   \t  "},
    )
    assert whitespace_reason.status_code == 422

    rejected = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={
            "status": "rejected",
            "rejection_reason": "  Business   information could not be verified.  ",
        },
    )
    assert rejected.status_code == 200
    assert rejected.json()["status"] == "rejected"
    normalized_reason = "Business information could not be verified."
    assert rejected.json()["rejection_reason"] == normalized_reason

    logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    review_log = next(
        item for item in logs.json()
        if item["action"] == "company.reviewed"
        and item["details"]["company_id"] == company_id
    )
    assert review_log["details"]["rejection_reason"] == normalized_reason

    second_review = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert second_review.status_code == 409


def test_employer_cannot_access_owner_company_management(client):
    employer = register_employer_headers(client)

    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Permission Test Company"),
    )
    assert created.status_code == 201
    company_id = created.json()["id"]

    listing = client.get(
        "/api/v1/owner/companies",
        headers=employer,
    )
    assert listing.status_code == 403

    review = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=employer,
        json={"status": "approved"},
    )
    assert review.status_code == 403


def job_payload(company_id, title="Python Developer"):
    return {
        "company_id": company_id,
        "title": title,
        "description": "Build and maintain backend services for our platform.",
        "location": "Yangon, Myanmar",
        "employment_type": "Full-time",
        "requirements": "Python and FastAPI experience.",
        "salary_min": 500000,
        "salary_max": 1000000,
        "salary_currency": "MMK",
    }


def create_approved_company(client, employer_headers, name="Approved Job Company"):
    created = client.post(
        "/api/v1/companies",
        headers=employer_headers,
        json=company_payload(name),
    )
    assert created.status_code == 201

    company_id = created.json()["id"]
    owner = owner_headers(client)

    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    return company_id


def register_staff_headers(client, permissions=None):
    email = f"staff-{uuid4().hex[:8]}@example.com"
    password = "StaffTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Job Review Staff",
            "password": password,
        },
    )
    assert register.status_code == 201
    user_id = register.json()["id"]

    owner = owner_headers(client)
    role = client.patch(
        f"/api/v1/owner/users/{user_id}/role",
        headers=owner,
        json={"role": "staff"},
    )
    assert role.status_code == 200

    assigned = client.put(
        f"/api/v1/owner/users/{user_id}/permissions",
        headers=owner,
        json={"permissions": permissions or []},
    )
    assert assigned.status_code == 200

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def test_employer_cannot_post_job_with_incomplete_profile(client):
    email = f"incomplete-employer-{uuid4().hex[:8]}@example.com"
    password = "EmployerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register/employer",
        json={
            "email": email,
            "full_name": "Incomplete Employer",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    employer = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    company = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Incomplete Profile Company"),
    )
    assert company.status_code == 201

    company_id = company.json()["id"]
    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner_headers(client),
        json={"status": "approved"},
    )
    assert approved.status_code == 200

    response = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id),
    )
    assert response.status_code == 403
    assert "missing_fields" in response.json()["detail"]


def test_employer_cannot_post_job_for_unapproved_company(client):
    employer = register_employer_headers(client)

    company = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Pending Job Company"),
    )
    assert company.status_code == 201

    response = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company.json()["id"]),
    )
    assert response.status_code == 403


def test_job_creation_requires_approved_company_and_owner_review(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id),
    )
    assert created.status_code == 201
    assert created.json()["status"] == "pending"

    job_id = created.json()["id"]
    owner = owner_headers(client)

    queue = client.get("/api/v1/jobs/review-queue", headers=owner)
    assert queue.status_code == 200
    assert any(item["id"] == job_id for item in queue.json())

    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    assert approved.json()["status"] == "approved"
    assert approved.json()["reviewed_by"] is not None

    second_review = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "rejected", "rejection_reason": "Not needed."},
    )
    assert second_review.status_code == 409


def test_job_rejection_requires_reason(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Rejected Job"),
    )
    assert created.status_code == 201

    owner = owner_headers(client)
    job_id = created.json()["id"]

    missing_reason = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "rejected"},
    )
    assert missing_reason.status_code == 422

    whitespace_reason = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "rejected", "rejection_reason": "   "},
    )
    assert whitespace_reason.status_code == 422

    rejected = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={
            "status": "rejected",
            "rejection_reason": "The job information is incomplete.",
        },
    )
    assert rejected.status_code == 200
    assert rejected.json()["status"] == "rejected"


def test_employer_job_isolation_and_content_update_requires_review(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Original Job"),
    )
    assert created.status_code == 201
    job_id = created.json()["id"]

    other_employer = register_employer_headers(client)

    hidden = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=other_employer,
        json={"title": "Unauthorized Change"},
    )
    assert hidden.status_code == 404

    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200

    updated = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=employer,
        json={"title": "Updated Job Title"},
    )
    assert updated.status_code == 200
    assert updated.json()["status"] == "pending"
    assert updated.json()["reviewed_by"] is None


def test_public_jobs_only_show_approved_active_jobs(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    first = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Public Approved Job"),
    )
    second = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Inactive Approved Job"),
    )
    assert first.status_code == 201
    assert second.status_code == 201

    owner = owner_headers(client)
    for response in (first, second):
        approved = client.patch(
            f"/api/v1/jobs/{response.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    deactivated = client.patch(
        f"/api/v1/jobs/{second.json()['id']}",
        headers=employer,
        json={"is_active": False},
    )
    assert deactivated.status_code == 200
    assert deactivated.json()["status"] == "approved"

    public = client.get("/api/v1/jobs")
    assert public.status_code == 200
    public_ids = {item["id"] for item in public.json()}
    assert first.json()["id"] in public_ids
    assert second.json()["id"] not in public_ids


def test_public_jobs_can_be_searched_by_nearest_gps_location(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    origin = (16.8661, 96.1951)
    locations = [
        ("Far GPS Job", 16.9500, 96.1951),
        ("Near GPS Job", 16.8750, 96.1951),
        ("Outside Radius GPS Job", 17.2000, 96.1951),
    ]

    created_jobs = {}
    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude

        created = client.post(
            "/api/v1/jobs",
            headers=employer,
            json=payload,
        )
        assert created.status_code == 201
        assert created.json()["latitude"] == latitude
        assert created.json()["longitude"] == longitude
        created_jobs[title] = created.json()["id"]

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    nearby = client.get(
        "/api/v1/jobs",
        params={
            "latitude": origin[0],
            "longitude": origin[1],
            "radius_km": 25,
        },
    )
    assert nearby.status_code == 200
    nearby_titles = [item["title"] for item in nearby.json()]

    assert nearby_titles.index("Near GPS Job") < nearby_titles.index("Far GPS Job")
    assert "Outside Radius GPS Job" not in nearby_titles

    short_radius = client.get(
        "/api/v1/jobs",
        params={
            "latitude": origin[0],
            "longitude": origin[1],
            "radius_km": 2,
        },
    )
    assert short_radius.status_code == 200
    assert [item["title"] for item in short_radius.json()] == ["Near GPS Job"]



def test_public_jobs_gps_search_crosses_east_date_line(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    locations = [
        ("East Date Line Nearby", 0.0, -179.95),
        ("East Date Line Inside", 0.0, 179.80),
        ("East Date Line Outside", 0.0, -179.00),
    ]

    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 0.0, "longitude": 179.9, "radius_km": 30},
    )
    assert response.status_code == 200
    titles = [item["title"] for item in response.json()]
    assert "East Date Line Nearby" in titles
    assert "East Date Line Inside" in titles
    assert "East Date Line Outside" not in titles


def test_public_jobs_gps_search_crosses_west_date_line(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    locations = [
        ("West Date Line Nearby", 0.0, 179.95),
        ("West Date Line Inside", 0.0, -179.80),
        ("West Date Line Outside", 0.0, 179.00),
    ]

    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 0.0, "longitude": -179.9, "radius_km": 30},
    )
    assert response.status_code == 200
    titles = [item["title"] for item in response.json()]
    assert "West Date Line Nearby" in titles
    assert "West Date Line Inside" in titles
    assert "West Date Line Outside" not in titles


def test_public_jobs_gps_search_near_pole_checks_all_longitudes(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    locations = [
        ("Polar Nearby Across Longitude", 89.9, 90.0),
        ("Polar Outside Radius", 89.9, 180.0),
    ]

    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 89.9, "longitude": 0.0, "radius_km": 20},
    )
    assert response.status_code == 200
    titles = [item["title"] for item in response.json()]
    assert "Polar Nearby Across Longitude" in titles
    assert "Polar Outside Radius" not in titles


def test_public_jobs_gps_search_high_latitude_bounding_box(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    locations = [
        ("High Latitude Inside Radius", 85.0, 53.0),
        ("High Latitude Outside Radius", 85.0, 70.0),
    ]

    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 85.0, "longitude": 0.0, "radius_km": 500},
    )
    assert response.status_code == 200
    titles = [item["title"] for item in response.json()]
    assert "High Latitude Inside Radius" in titles
    assert "High Latitude Outside Radius" not in titles


def test_public_jobs_gps_search_respects_radius_boundary(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    locations = [
        ("Inside One KM GPS Job", 0.0089, 0.0),
        ("At One KM GPS Job", 0.008993216059187304, 0.0),
        ("Outside One KM GPS Job", 0.0091, 0.0),
    ]
    for title, latitude, longitude in locations:
        payload = job_payload(company_id, title)
        payload["latitude"] = latitude
        payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201
        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 0.0, "longitude": 0.0, "radius_km": 1},
    )
    assert response.status_code == 200
    titles = {item["title"] for item in response.json()}
    assert "Inside One KM GPS Job" in titles
    assert "At One KM GPS Job" in titles
    assert "Outside One KM GPS Job" not in titles


def test_public_jobs_gps_search_excludes_jobs_without_coordinates(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    jobs = [
        ("Job Without GPS Coordinates", None, None),
        ("Job With GPS Coordinates", 16.8661, 96.1951),
    ]
    for title, latitude, longitude in jobs:
        payload = job_payload(company_id, title)
        if latitude is not None:
            payload["latitude"] = latitude
            payload["longitude"] = longitude
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201
        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 16.8661, "longitude": 96.1951, "radius_km": 5},
    )
    assert response.status_code == 200
    titles = {item["title"] for item in response.json()}
    assert "Job With GPS Coordinates" in titles
    assert "Job Without GPS Coordinates" not in titles


def test_public_jobs_gps_pagination_has_stable_distance_ties(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)
    created_ids = []

    for index in range(3):
        payload = job_payload(company_id, f"Equal Distance Job {index}")
        payload["latitude"] = 16.8661
        payload["longitude"] = 96.1951
        created = client.post("/api/v1/jobs", headers=employer, json=payload)
        assert created.status_code == 201
        created_ids.append(created.json()["id"])

        approved = client.patch(
            f"/api/v1/jobs/{created.json()['id']}/review",
            headers=owner,
            json={"status": "approved"},
        )
        assert approved.status_code == 200

    params = {"latitude": 16.8661, "longitude": 96.1951, "radius_km": 5}
    first = client.get("/api/v1/jobs", params={**params, "skip": 0, "limit": 2})
    second = client.get("/api/v1/jobs", params={**params, "skip": 2, "limit": 2})

    assert first.status_code == 200
    assert second.status_code == 200
    first_ids = [item["id"] for item in first.json()]
    second_ids = [item["id"] for item in second.json()]
    assert len(first_ids) == 2
    assert len(second_ids) == 1
    assert first_ids + second_ids == sorted(created_ids)

def test_public_job_gps_search_requires_coordinate_pair(client):
    response = client.get(
        "/api/v1/jobs",
        params={"latitude": 16.8661},
    )
    assert response.status_code == 422

    response = client.get(
        "/api/v1/jobs",
        params={"longitude": 96.1951},
    )
    assert response.status_code == 422


def test_job_gps_schema_validation_and_coordinate_clearing(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    incomplete_payload = job_payload(company_id, "Incomplete GPS Job")
    incomplete_payload["latitude"] = 16.8661
    response = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=incomplete_payload,
    )
    assert response.status_code == 422

    out_of_range_payload = job_payload(company_id, "Out Of Range GPS Job")
    out_of_range_payload["latitude"] = 91
    out_of_range_payload["longitude"] = 96.1951
    response = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=out_of_range_payload,
    )
    assert response.status_code == 422

    payload = job_payload(company_id, "Coordinate Clearing Job")
    payload["latitude"] = 16.8661
    payload["longitude"] = 96.1951
    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=payload,
    )
    assert created.status_code == 201
    job_id = created.json()["id"]

    incomplete_clear = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=employer,
        json={"latitude": None},
    )
    assert incomplete_clear.status_code == 422

    cleared = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=employer,
        json={"latitude": None, "longitude": None},
    )
    assert cleared.status_code == 200
    assert cleared.json()["latitude"] is None
    assert cleared.json()["longitude"] is None
    assert cleared.json()["status"] == "pending"


def test_job_gps_update_requires_pair_and_owner_reapproval(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    payload = job_payload(company_id, "GPS Update Review Job")
    payload["latitude"] = 16.8661
    payload["longitude"] = 96.1951

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=payload,
    )
    assert created.status_code == 201
    job_id = created.json()["id"]

    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200

    invalid_update = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=employer,
        json={"latitude": 16.9000},
    )
    assert invalid_update.status_code == 422

    updated = client.patch(
        f"/api/v1/jobs/{job_id}",
        headers=employer,
        json={
            "latitude": 16.9000,
            "longitude": 96.2000,
        },
    )
    assert updated.status_code == 200
    assert updated.json()["latitude"] == 16.9000
    assert updated.json()["longitude"] == 96.2000
    assert updated.json()["status"] == "pending"
    assert updated.json()["reviewed_by"] is None


def test_public_job_responses_hide_internal_fields_and_detail_is_public(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    created = client.post(
        "/api/v1/jobs", headers=employer,
        json=job_payload(company_id, "Public Detail Job"),
    )
    owner = owner_headers(client)
    reviewed = client.patch(
        f"/api/v1/jobs/{created.json()['id']}/review",
        headers=owner, json={"status": "approved"},
    )
    assert reviewed.status_code == 200

    listing = client.get("/api/v1/jobs")
    detail = client.get(f"/api/v1/jobs/{created.json()['id']}")
    assert listing.status_code == detail.status_code == 200
    expected = {
        "id", "company_id", "title", "description", "location",
        "latitude", "longitude",
        "employment_type", "requirements", "salary_min", "salary_max",
        "salary_currency", "created_at",
    }
    assert set(detail.json()) == expected
    assert set(listing.json()[0]) == expected
    assert "employer_user_id" not in detail.json()


def test_public_job_detail_hides_pending_rejected_inactive(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    pending = client.post(
        "/api/v1/jobs", headers=employer,
        json=job_payload(company_id, "Pending Detail Job"),
    )
    assert client.get(f"/api/v1/jobs/{pending.json()['id']}").status_code == 404

    owner = owner_headers(client)
    rejected = client.patch(
        f"/api/v1/jobs/{pending.json()['id']}/review", headers=owner,
        json={"status": "rejected", "rejection_reason": "Incomplete details."},
    )
    assert rejected.status_code == 200
    assert client.get(f"/api/v1/jobs/{pending.json()['id']}").status_code == 404

    active = create_approved_job(client, employer, "Inactive Detail Job")
    deactivated = client.patch(
        f"/api/v1/jobs/{active}", headers=employer, json={"is_active": False},
    )
    assert deactivated.status_code == 200
    assert client.get(f"/api/v1/jobs/{active}").status_code == 404
    assert client.get(f"/api/v1/jobs/{uuid4()}").status_code == 404


def test_public_jobs_and_companies_filter_unapproved_companies(client):
    employer = register_employer_headers(client)
    pending_company = client.post(
        "/api/v1/companies", headers=employer,
        json=company_payload("Pending Public Company"),
    )
    assert pending_company.status_code == 201
    approved_job = create_approved_job(client, employer, "Approved Before Company Status Change")
    approved_company_id = client.get("/api/v1/jobs").json()[0]["company_id"]

    # Model a company becoming non-approved after the job was approved.
    from backend.app.core.database import get_db
    from backend.app.models import Company, CompanyStatus
    session_generator = client.app.dependency_overrides[get_db]()
    session = next(session_generator)
    company = session.get(Company, approved_company_id)
    company.status = CompanyStatus.PENDING
    session.commit()
    session.close()
    session_generator.close()

    assert client.get("/api/v1/jobs").json() == []
    assert client.get(f"/api/v1/jobs/{approved_job}").status_code == 404
    assert client.get("/api/v1/companies").json() == []


def test_public_companies_only_expose_public_fields_and_need_no_auth(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies", headers=employer,
        json=company_payload("Public Company"),
    )
    assert created.status_code == 201
    assert client.get("/api/v1/companies").json() == []

    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/owner/companies/{created.json()['id']}/review",
        headers=owner, json={"status": "approved"},
    )
    assert approved.status_code == 200
    response = client.get("/api/v1/companies")
    assert response.status_code == 200
    company = response.json()[0]
    assert set(company) == {
        "id", "name", "business_type", "address", "description",
        "logo_url", "created_at",
    }


def test_owner_cannot_approve_company_with_placeholder_information(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Needs Correction Company"),
    )
    assert created.status_code == 201
    company_id = created.json()["id"]

    from backend.app.core.database import get_db
    from backend.app.models import Company

    session_generator = client.app.dependency_overrides[get_db]()
    session = next(session_generator)
    company = session.get(Company, company_id)
    company.description = " string "
    session.commit()
    session.close()
    session_generator.close()

    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner_headers(client),
        json={"status": "approved"},
    )

    assert approved.status_code == 422
    assert approved.json()["detail"]["fields"] == [
        {
            "field": "description",
            "message": "Value error, description must not be a placeholder value.",
        }
    ]
    assert client.get("/api/v1/companies").json() == []


def test_employer_can_update_own_company(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Original Company Name"),
    )
    assert created.status_code == 201

    updated = client.patch(
        f"/api/v1/companies/{created.json()['id']}",
        headers=employer,
        json={"name": "Updated Company Name"},
    )

    assert updated.status_code == 200
    assert updated.json()["name"] == "Updated Company Name"
    assert updated.json()["status"] == "pending"


def test_employer_cannot_update_another_company(client):
    owner_employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=owner_employer,
        json=company_payload("Private Company Name"),
    )
    assert created.status_code == 201

    other_employer = register_employer_headers(client)
    response = client.patch(
        f"/api/v1/companies/{created.json()['id']}",
        headers=other_employer,
        json={"name": "Unauthorized Change"},
    )

    assert response.status_code == 404
    owner_listing = client.get(
        "/api/v1/companies/me",
        headers=owner_employer,
    )
    assert owner_listing.json()[0]["name"] == "Private Company Name"


def test_worker_cannot_apply_when_job_company_returns_to_pending(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Company Pending Security Job"),
    )
    assert created.status_code == 201
    job_id = created.json()["id"]

    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200

    updated = client.patch(
        f"/api/v1/companies/{company_id}",
        headers=employer,
        json={"description": "Updated company description."},
    )
    assert updated.status_code == 200
    assert updated.json()["status"] == "pending"

    public_job = client.get(f"/api/v1/jobs/{job_id}")
    assert public_job.status_code == 404

    worker = register_worker_headers(client)
    application = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_id, "cover_letter": "I am interested."},
    )
    assert application.status_code == 404


def test_editing_approved_company_returns_it_to_pending(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Approved Company Before Edit"),
    )
    company_id = created.json()["id"]
    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    assert approved.json()["reviewed_by"] is not None
    assert len(client.get("/api/v1/companies").json()) == 1

    updated = client.patch(
        f"/api/v1/companies/{company_id}",
        headers=employer,
        json={"description": "Updated company description."},
    )

    assert updated.status_code == 200
    assert updated.json()["status"] == "pending"
    assert updated.json()["reviewed_by"] is None
    assert updated.json()["reviewed_at"] is None
    assert updated.json()["rejection_reason"] is None
    assert client.get("/api/v1/companies").json() == []


def test_owner_can_return_approved_company_for_correction(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Company Returned for Correction"),
    )
    company_id = created.json()["id"]
    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200

    returned = client.patch(
        f"/api/v1/owner/companies/{company_id}/request-correction",
        headers=owner,
        json={"reason": "Please provide verified company details."},
    )

    assert returned.status_code == 200
    assert returned.json()["status"] == "pending"
    assert returned.json()["reviewed_by"] is None
    assert returned.json()["reviewed_at"] is None
    assert returned.json()["rejection_reason"] is None
    assert client.get("/api/v1/companies").json() == []

    audit_logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    assert audit_logs.status_code == 200
    assert any(
        log["action"] == "company.returned_for_correction"
        and log["details"]["company_id"] == company_id
        for log in audit_logs.json()
    )


def test_correction_reason_rejects_punctuation_short_and_placeholder_values(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(
        client,
        employer,
        "Correction Reason Validation Company",
    )
    owner = owner_headers(client)

    for reason in ("!!!!!!!!!!!!", "Need fix", "string", "undefined"):
        response = client.patch(
            f"/api/v1/owner/companies/{company_id}/request-correction",
            headers=owner,
            json={"reason": reason},
        )
        assert response.status_code == 422, reason

    still_approved = client.get(
        "/api/v1/owner/companies?status=approved",
        headers=owner,
    )
    assert any(item["id"] == company_id for item in still_approved.json())


def test_correction_reason_accepts_normalized_english_and_burmese(client):
    employer = register_employer_headers(client)
    owner = owner_headers(client)
    reasons = (
        (
            "  Please   provide verified company registration details.  ",
            "Please provide verified company registration details.",
        ),
        (
            "  ကုမ္ပဏီ၏   မှတ်ပုံတင်အချက်အလက်များကို ပြန်လည်ပေးပို့ပါ။  ",
            "ကုမ္ပဏီ၏ မှတ်ပုံတင်အချက်အလက်များကို ပြန်လည်ပေးပို့ပါ။",
        ),
    )

    for index, (reason, normalized_reason) in enumerate(reasons):
        company_id = create_approved_company(
            client,
            employer,
            f"Correction Reason Company {index}",
        )
        response = client.patch(
            f"/api/v1/owner/companies/{company_id}/request-correction",
            headers=owner,
            json={"reason": reason},
        )
        assert response.status_code == 200

        logs = client.get("/api/v1/owner/audit-logs", headers=owner)
        audit = next(
            item for item in logs.json()
            if item["action"] == "company.returned_for_correction"
            and item["details"]["company_id"] == company_id
        )
        assert audit["details"]["reason"] == normalized_reason


def test_employer_cannot_access_owner_request_correction_endpoint(client):
    employer = register_employer_headers(client)

    response = client.patch(
        f"/api/v1/owner/companies/{uuid4()}/request-correction",
        headers=employer,
        json={"reason": "Please provide verified company details."},
    )

    assert response.status_code == 403


def test_owner_approval_rejects_exact_test_in_required_company_field(client):
    employer = register_employer_headers(client)
    created = client.post(
        "/api/v1/companies",
        headers=employer,
        json=company_payload("Required Field Review Company"),
    )
    assert created.status_code == 201
    company_id = created.json()["id"]

    from backend.app.core.database import get_db
    from backend.app.models import Company

    session_generator = client.app.dependency_overrides[get_db]()
    session = next(session_generator)
    company = session.get(Company, company_id)
    company.name = "  TEST  "
    session.commit()
    session.close()
    session_generator.close()

    approval = client.patch(
        f"/api/v1/owner/companies/{company_id}/review",
        headers=owner_headers(client),
        json={"status": "approved"},
    )

    assert approval.status_code == 422
    assert any(
        item["field"] == "name"
        for item in approval.json()["detail"]["fields"]
    )
    assert client.get("/api/v1/companies").json() == []


def test_employer_and_owner_job_routes_remain_protected_and_complete(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    created = client.post(
        "/api/v1/jobs", headers=employer,
        json=job_payload(company_id, "Private Employer Job"),
    )
    mine = client.get("/api/v1/jobs/mine", headers=employer)
    assert mine.status_code == 200
    assert mine.json()[0]["employer_user_id"]
    assert client.get("/api/v1/jobs/mine").status_code == 401
    queue = client.get("/api/v1/jobs/review-queue", headers=owner_headers(client))
    assert queue.status_code == 200
    assert any(item["id"] == created.json()["id"] for item in queue.json())


def test_staff_requires_jobs_approve_permission(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Staff Review Job"),
    )
    assert created.status_code == 201
    job_id = created.json()["id"]

    staff_without_permission = register_staff_headers(client)
    denied = client.get(
        "/api/v1/jobs/review-queue",
        headers=staff_without_permission,
    )
    assert denied.status_code == 403

    staff_with_permission = register_staff_headers(
        client,
        permissions=["jobs.approve"],
    )
    queue = client.get(
        "/api/v1/jobs/review-queue",
        headers=staff_with_permission,
    )
    assert queue.status_code == 200
    assert any(item["id"] == job_id for item in queue.json())

    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=staff_with_permission,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    assert approved.json()["status"] == "approved"


def test_job_auto_approval_setting(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)
    owner = owner_headers(client)

    setting = client.patch(
        "/api/v1/owner/settings/job_auto_approval_enabled",
        headers=owner,
        json={"value": True},
    )
    assert setting.status_code == 200
    assert setting.json()["setting_value"] is True

    created = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Automatically Approved Job"),
    )
    assert created.status_code == 201
    assert created.json()["status"] == "approved"


def test_worker_cannot_create_or_review_jobs(client):
    email = f"worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Job Access Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    worker = {"Authorization": f"Bearer {login.json()['access_token']}"}

    create = client.post(
        "/api/v1/jobs",
        headers=worker,
        json=job_payload(str(uuid4())),
    )
    assert create.status_code == 403

    queue = client.get("/api/v1/jobs/review-queue", headers=worker)
    assert queue.status_code == 403


def register_worker_headers(client):
    email = f"application-worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Application Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200

    headers = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }
    profile = client.patch(
        "/api/v1/auth/me",
        headers=headers,
        json={
            "phone_number": "+959123456789",
            "address": "Yangon, Myanmar",
            "skills": "Python, FastAPI",
            "experience": "3 years",
            "education": "Bachelor degree",
        },
    )
    assert profile.status_code == 200

    return headers


def create_approved_job(client, employer_headers, title="Application Test Job"):
    company_id = create_approved_company(
        client,
        employer_headers,
        name=f"Application Company {uuid4().hex[:6]}",
    )
    created = client.post(
        "/api/v1/jobs",
        headers=employer_headers,
        json=job_payload(company_id, title),
    )
    assert created.status_code == 201

    job_id = created.json()["id"]
    approved = client.patch(
        f"/api/v1/jobs/{job_id}/review",
        headers=owner_headers(client),
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    return job_id


def test_worker_cannot_apply_with_incomplete_profile(client):
    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer)

    email = f"incomplete-worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"
    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Incomplete Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    worker = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    response = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_id, "cover_letter": "I want this job."},
    )
    assert response.status_code == 403
    assert "missing_fields" in response.json()["detail"]


def test_worker_cannot_apply_with_incomplete_profile(client):
    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer)

    email = f"incomplete-worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"
    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Incomplete Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    worker = {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }

    response = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_id, "cover_letter": "I want this job."},
    )
    assert response.status_code == 403
    assert "missing_fields" in response.json()["detail"]


def test_worker_can_apply_and_view_own_application(client):
    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer)
    worker = register_worker_headers(client)

    applied = client.post(
        "/api/v1/applications",
        headers=worker,
        json={
            "job_id": job_id,
            "resume_text": "Python and FastAPI developer with three years of experience.",
            "cover_letter": "I am interested in this position.",
        },
    )
    assert applied.status_code == 201
    assert applied.json()["job_id"] == job_id
    assert applied.json()["status"] == "pending"
    assert applied.json()["resume_text"].startswith("Python")
    assert applied.json()["cover_letter"] == "I am interested in this position."

    mine = client.get("/api/v1/applications/mine", headers=worker)
    assert mine.status_code == 200
    assert len(mine.json()) == 1
    assert mine.json()[0]["id"] == applied.json()["id"]
    assert mine.json()[0]["job_title"] == "Application Test Job"


def test_worker_cannot_apply_twice_to_same_job(client):
    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer)
    worker = register_worker_headers(client)

    payload = {"job_id": job_id, "cover_letter": "My application."}

    first = client.post("/api/v1/applications", headers=worker, json=payload)
    assert first.status_code == 201

    duplicate = client.post("/api/v1/applications", headers=worker, json=payload)
    assert duplicate.status_code == 409


def test_worker_cannot_apply_to_pending_or_inactive_job(client):
    employer = register_employer_headers(client)
    company_id = create_approved_company(client, employer)

    pending = client.post(
        "/api/v1/jobs",
        headers=employer,
        json=job_payload(company_id, "Pending Application Job"),
    )
    assert pending.status_code == 201

    approved_job_id = create_approved_job(
        client, employer, "Inactive Application Job"
    )
    deactivated = client.patch(
        f"/api/v1/jobs/{approved_job_id}",
        headers=employer,
        json={"is_active": False},
    )
    assert deactivated.status_code == 200

    worker = register_worker_headers(client)

    for job_id in (pending.json()["id"], approved_job_id):
        response = client.post(
            "/api/v1/applications",
            headers=worker,
            json={"job_id": job_id},
        )
        assert response.status_code == 404


def test_employer_can_only_view_and_review_own_job_applications(client):
    employer_one = register_employer_headers(client)
    employer_two = register_employer_headers(client)

    job_one = create_approved_job(client, employer_one, "Employer One Job")
    job_two = create_approved_job(client, employer_two, "Employer Two Job")

    worker = register_worker_headers(client)

    application_one = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_one, "cover_letter": "First application."},
    )
    application_two = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_two, "cover_letter": "Second application."},
    )
    assert application_one.status_code == 201
    assert application_two.status_code == 201

    own_list = client.get(
        "/api/v1/applications/employer",
        headers=employer_one,
    )
    assert own_list.status_code == 200
    assert [item["id"] for item in own_list.json()] == [
        application_one.json()["id"]
    ]
    own_application = own_list.json()[0]
    assert own_application["worker_full_name"] == "Application Test Worker"
    assert own_application["job_title"] == "Employer One Job"
    assert "email" not in own_application
    assert "password_hash" not in own_application

    foreign_review = client.patch(
        f"/api/v1/applications/{application_one.json()['id']}/review",
        headers=employer_two,
        json={"status": "rejected"},
    )
    assert foreign_review.status_code == 404

    reviewed = client.patch(
        f"/api/v1/applications/{application_one.json()['id']}/review",
        headers=employer_one,
        json={
            "status": "shortlisted",
            "employer_note": "Please attend an interview.",
        },
    )
    assert reviewed.status_code == 200
    assert reviewed.json()["status"] == "shortlisted"
    assert reviewed.json()["employer_note"] == "Please attend an interview."
    assert "worker_user_id" not in reviewed.json()
    assert "reviewed_by" not in reviewed.json()

    hired = client.patch(
        f"/api/v1/applications/{application_one.json()['id']}/review",
        headers=employer_one,
        json={"status": "hired"},
    )
    assert hired.status_code == 200
    assert hired.json()["status"] == "hired"

    finalized = client.patch(
        f"/api/v1/applications/{application_one.json()['id']}/review",
        headers=employer_one,
        json={"status": "rejected"},
    )
    assert finalized.status_code == 409

    worker_list = client.get("/api/v1/applications/mine", headers=worker)
    assert worker_list.status_code == 200
    worker_statuses = {
        item["id"]: item["status"] for item in worker_list.json()
    }
    assert worker_statuses[application_one.json()["id"]] == "hired"
    assert worker_statuses[application_two.json()["id"]] == "pending"


def test_non_worker_cannot_apply_and_non_employer_cannot_review(client):
    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer)
    worker = register_worker_headers(client)

    worker_review = client.patch(
        f"/api/v1/applications/{uuid4()}/review",
        headers=worker,
        json={"status": "rejected"},
    )
    assert worker_review.status_code == 403

    employer_apply = client.post(
        "/api/v1/applications",
        headers=employer,
        json={"job_id": job_id},
    )
    assert employer_apply.status_code == 403



def test_application_resume_access_is_scoped_and_moderated(client, monkeypatch):
    from backend.app.api import media, applications

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(
        applications,
        "create_signed_url",
        lambda object_path, expires_in=300:
            f"https://storage.example/{object_path}?ttl={expires_in}",
    )

    employer_one = register_employer_headers(client)
    employer_two = register_employer_headers(client)
    job_one = create_approved_job(client, employer_one, "Resume Access Job")
    worker = register_worker_headers(client)

    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "resume"},
        files={
            "file": (
                "resume.pdf",
                b"%PDF-1.4\nTest resume content",
                "application/pdf",
            )
        },
    )
    assert upload.status_code == 201, upload.text
    resume_id = upload.json()["id"]
    assert upload.json()["status"] == "pending"
    assert upload.json()["visibility"] == "private"

    applied = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_one, "resume_media_id": resume_id},
    )
    assert applied.status_code == 201, applied.text
    application_id = applied.json()["id"]
    assert applied.json()["resume_media_id"] == resume_id
    assert "signed_url" not in applied.json()

    # Worker may access their own pending resume.
    worker_access = client.get(
        f"/api/v1/applications/{application_id}/resume",
        headers=worker,
    )
    assert worker_access.status_code == 200, worker_access.text
    assert worker_access.json()["expires_in"] == 300

    # Employer cannot access a pending resume.
    pending_access = client.get(
        f"/api/v1/applications/{application_id}/resume",
        headers=employer_one,
    )
    assert pending_access.status_code == 404

    # An unrelated employer cannot access this application.
    foreign_access = client.get(
        f"/api/v1/applications/{application_id}/resume",
        headers=employer_two,
    )
    assert foreign_access.status_code == 404

    # Only after Owner approval can the owning employer access it.
    owner = owner_headers(client)
    approved = client.patch(
        f"/api/v1/owner/media/{resume_id}/review",
        headers=owner,
        json={"status": "approved"},
    )
    assert approved.status_code == 200, approved.text

    employer_access = client.get(
        f"/api/v1/applications/{application_id}/resume",
        headers=employer_one,
    )
    assert employer_access.status_code == 200, employer_access.text
    assert employer_access.json()["expires_in"] == 300
    assert employer_access.json()["signed_url"].startswith(
        "https://storage.example/"
    )

    logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    assert logs.status_code == 200
    assert any(
        item["action"] == "application.resume_accessed"
        and item["details"]["application_id"] == application_id
        for item in logs.json()
    )


def test_worker_cannot_attach_another_workers_resume(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)

    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer, "Foreign Resume Job")

    resume_owner = register_worker_headers(client)
    other_worker = register_worker_headers(client)

    upload = client.post(
        "/api/v1/media/upload",
        headers=resume_owner,
        data={"purpose": "resume"},
        files={
            "file": (
                "private.pdf",
                b"%PDF-1.4\nPrivate resume",
                "application/pdf",
            )
        },
    )
    assert upload.status_code == 201, upload.text

    attempt = client.post(
        "/api/v1/applications",
        headers=other_worker,
        json={
            "job_id": job_id,
            "resume_media_id": upload.json()["id"],
        },
    )
    assert attempt.status_code == 404


def test_deleted_application_resume_cannot_be_accessed(client, monkeypatch):
    from backend.app.api import media, applications

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(media, "delete_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(
        applications,
        "create_signed_url",
        lambda *args, **kwargs: "https://storage.example/should-not-be-used",
    )

    employer = register_employer_headers(client)
    job_id = create_approved_job(client, employer, "Deleted Resume Job")
    worker = register_worker_headers(client)

    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "resume"},
        files={
            "file": (
                "deleted.pdf",
                b"%PDF-1.4\nDeleted resume",
                "application/pdf",
            )
        },
    )
    assert upload.status_code == 201, upload.text
    resume_id = upload.json()["id"]

    applied = client.post(
        "/api/v1/applications",
        headers=worker,
        json={"job_id": job_id, "resume_media_id": resume_id},
    )
    assert applied.status_code == 201, applied.text

    deleted = client.delete(
        f"/api/v1/media/{resume_id}",
        headers=worker,
    )
    assert deleted.status_code == 204

    access = client.get(
        f"/api/v1/applications/{applied.json()['id']}/resume",
        headers=worker,
    )
    assert access.status_code == 404

def worker_headers(client):
    email = f"media-worker-{uuid4().hex[:8]}@example.com"
    password = "WorkerTestPassword123!"

    register = client.post(
        "/api/v1/auth/register",
        json={
            "email": email,
            "full_name": "Media Test Worker",
            "password": password,
        },
    )
    assert register.status_code == 201

    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200
    return {
        "Authorization": f"Bearer {login.json()['access_token']}"
    }


def test_worker_media_upload_list_and_delete(client, monkeypatch):
    from backend.app.api import media

    uploaded = []
    deleted = []

    def fake_upload(path, content, content_type):
        uploaded.append((path, content, content_type))

    def fake_delete(path):
        deleted.append(path)

    monkeypatch.setattr(media, "upload_object", fake_upload)
    monkeypatch.setattr(media, "delete_object", fake_delete)

    headers = worker_headers(client)
    png = b"\x89PNG\r\n\x1a\n"

    response = client.post(
        "/api/v1/media/upload",
        headers=headers,
        data={
            "purpose": "worker_portfolio",
            "caption": "Portfolio sample",
        },
        files={"file": ("portfolio.png", png, "image/png")},
    )

    assert response.status_code == 201, response.text
    asset = response.json()
    assert asset["purpose"] == "worker_portfolio"
    assert asset["visibility"] == "private"
    assert asset["status"] == "pending"
    assert asset["original_filename"] == "portfolio.png"
    assert len(uploaded) == 1

    listing = client.get("/api/v1/media/mine", headers=headers)
    assert listing.status_code == 200
    assert len(listing.json()) == 1
    assert listing.json()[0]["id"] == asset["id"]

    deletion = client.delete(
        f"/api/v1/media/{asset['id']}",
        headers=headers,
    )
    assert deletion.status_code == 204
    assert len(deleted) == 1

    listing_after_delete = client.get(
        "/api/v1/media/mine",
        headers=headers,
    )
    assert listing_after_delete.status_code == 200
    assert listing_after_delete.json() == []



def test_owner_can_delete_worker_media_with_audit_log(client, monkeypatch):
    from backend.app.api import media

    deleted = []
    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(media, "delete_object", lambda path: deleted.append(path))

    worker = worker_headers(client)
    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "worker_portfolio"},
        files={"file": ("owner-delete.png", b"\x89PNG\r\n\x1a\n", "image/png")},
    )
    assert upload.status_code == 201, upload.text
    asset = upload.json()

    another_worker = worker_headers(client)
    forbidden = client.delete(
        f"/api/v1/media/{asset['id']}",
        headers=another_worker,
    )
    assert forbidden.status_code == 404
    assert deleted == []

    owner = owner_headers(client)
    deletion = client.delete(
        f"/api/v1/media/{asset['id']}",
        headers=owner,
    )
    assert deletion.status_code == 204
    assert len(deleted) == 1

    listing = client.get("/api/v1/media/mine", headers=worker)
    assert listing.status_code == 200
    assert all(item["id"] != asset["id"] for item in listing.json())

    logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    assert logs.status_code == 200

    matching = [
        item for item in logs.json()
        if item["action"] == "media.deleted"
        and item["details"].get("media_id") == asset["id"]
    ]
    assert len(matching) == 1
    assert matching[0]["actor_user_id"] is not None
    assert matching[0]["target_user_id"] is not None
    assert matching[0]["actor_user_id"] != matching[0]["target_user_id"]

def test_worker_cannot_upload_owner_ad_media(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media,
        "upload_object",
        lambda *args, **kwargs: None,
    )

    response = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "platform_ad"},
        files={
            "file": (
                "ad.png",
                b"\x89PNG\r\n\x1a\n",
                "image/png",
            )
        },
    )

    assert response.status_code == 403


def test_media_upload_rejects_invalid_file_signature(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media,
        "upload_object",
        lambda *args, **kwargs: None,
    )

    response = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "worker_portfolio"},
        files={
            "file": (
                "fake.png",
                b"this is not a PNG file",
                "image/png",
            )
        },
    )

    assert response.status_code == 400


def test_worker_video_upload_is_private_and_pending(client, monkeypatch):
    from backend.app.api import media

    uploaded = []
    monkeypatch.setattr(
        media,
        "upload_object",
        lambda path, content, content_type: uploaded.append(
            (path, content, content_type)
        ),
    )

    mp4 = b"\x00\x00\x00\x18ftypisom"
    response = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "worker_video"},
        files={"file": ("intro.mp4", mp4, "video/mp4")},
    )

    assert response.status_code == 201, response.text
    asset = response.json()
    assert asset["purpose"] == "worker_video"
    assert asset["mime_type"] == "video/mp4"
    assert asset["visibility"] == "private"
    assert asset["status"] == "pending"
    assert len(uploaded) == 1


def test_worker_video_rejects_invalid_mp4_signature(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(
        media,
        "upload_object",
        lambda *args, **kwargs: None,
    )

    response = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "worker_video"},
        files={"file": ("fake.mp4", b"not-an-mp4-file", "video/mp4")},
    )

    assert response.status_code == 400


def test_worker_video_rejects_oversized_file(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "MAX_VIDEO_BYTES", 12)
    monkeypatch.setattr(
        media,
        "upload_object",
        lambda *args, **kwargs: None,
    )

    response = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "worker_video"},
        files={
            "file": (
                "large.mp4",
                b"\\x00\\x00\\x00\\x18ftypisomX",
                "video/mp4",
            )
        },
    )

    assert response.status_code == 413


def test_owner_media_moderation(client, monkeypatch):
    from backend.app.api import media, owner

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)

    worker = worker_headers(client)
    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "worker_portfolio", "caption": "Review sample"},
        files={"file": ("sample.png", b"\x89PNG\r\n\x1a\n", "image/png")},
    )
    assert upload.status_code == 201, upload.text
    media_id = upload.json()["id"]

    owner_auth = owner_headers(client)

    monkeypatch.setattr(
        owner,
        "create_signed_url",
        lambda object_path, expires_in=300: "https://storage.example/signed-preview",
    )

    pending = client.get("/api/v1/owner/media", headers=owner_auth)
    assert pending.status_code == 200, pending.text
    assert any(item["id"] == media_id for item in pending.json())

    preview = client.get(
        f"/api/v1/owner/media/{media_id}/preview",
        headers=owner_auth,
    )
    assert preview.status_code == 200
    assert preview.json()["signed_url"] == "https://storage.example/signed-preview"
    assert preview.json()["expires_in"] == 300

    approved = client.patch(
        f"/api/v1/owner/media/{media_id}/review",
        headers=owner_auth,
        json={"status": "approved"},
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["status"] == "approved"
    assert approved.json()["reviewed_by"] is not None
    assert approved.json()["reviewed_at"] is not None
    assert approved.json()["rejection_reason"] is None

    duplicate_review = client.patch(
        f"/api/v1/owner/media/{media_id}/review",
        headers=owner_auth,
        json={"status": "rejected", "rejection_reason": "Duplicate"},
    )
    assert duplicate_review.status_code == 409

    approved_list = client.get(
        "/api/v1/owner/media?status=approved",
        headers=owner_auth,
    )
    assert approved_list.status_code == 200
    assert any(item["id"] == media_id for item in approved_list.json())

    logs = client.get("/api/v1/owner/audit-logs", headers=owner_auth)
    assert logs.status_code == 200
    assert any(
        log["action"] == "media.previewed"
        and log["details"]["media_id"] == media_id
        for log in logs.json()
    )
    assert any(
        log["action"] == "media.approved"
        and log["details"]["media_id"] == media_id
        for log in logs.json()
    )

    denied = client.get("/api/v1/owner/media", headers=worker)
    assert denied.status_code == 403


def test_owner_media_rejection_requires_reason(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)

    upload = client.post(
        "/api/v1/media/upload",
        headers=worker_headers(client),
        data={"purpose": "worker_portfolio"},
        files={"file": ("reject.png", b"\x89PNG\r\n\x1a\n", "image/png")},
    )
    assert upload.status_code == 201, upload.text
    media_id = upload.json()["id"]
    owner_auth = owner_headers(client)

    missing_reason = client.patch(
        f"/api/v1/owner/media/{media_id}/review",
        headers=owner_auth,
        json={"status": "rejected"},
    )
    assert missing_reason.status_code == 422

    rejected = client.patch(
        f"/api/v1/owner/media/{media_id}/review",
        headers=owner_auth,
        json={
            "status": "rejected",
            "rejection_reason": "Image does not meet the content requirements.",
        },
    )
    assert rejected.status_code == 200, rejected.text
    assert rejected.json()["status"] == "rejected"
    assert rejected.json()["rejection_reason"] == (
        "Image does not meet the content requirements."
    )

def test_worker_media_preview_is_owner_scoped(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(
        media,
        "create_signed_url",
        lambda object_path, expires_in=300:
            f"https://storage.example/{object_path}?ttl={expires_in}",
    )

    worker_one = worker_headers(client)
    worker_two = worker_headers(client)

    upload = client.post(
        "/api/v1/media/upload",
        headers=worker_one,
        data={"purpose": "worker_portfolio"},
        files={
            "file": (
                "portfolio.png",
                b"\x89PNG\r\n\x1a\n",
                "image/png",
            )
        },
    )
    assert upload.status_code == 201, upload.text
    media_id = upload.json()["id"]

    # The owner can preview their own pending media.
    own_preview = client.get(
        f"/api/v1/media/{media_id}/preview",
        headers=worker_one,
    )
    assert own_preview.status_code == 200, own_preview.text
    assert own_preview.json()["expires_in"] == 300
    assert own_preview.json()["signed_url"].startswith(
        "https://storage.example/"
    )

    # Another worker cannot preview this file.
    foreign_preview = client.get(
        f"/api/v1/media/{media_id}/preview",
        headers=worker_two,
    )
    assert foreign_preview.status_code == 404

    # Platform Owner uses the separate moderation preview endpoint.
    owner = owner_headers(client)
    owner_denied = client.get(
        f"/api/v1/media/{media_id}/preview",
        headers=owner,
    )
    assert owner_denied.status_code == 403

    logs = client.get("/api/v1/owner/audit-logs", headers=owner)
    assert logs.status_code == 200
    assert any(
        item["action"] == "media.previewed"
        and item["details"]["media_id"] == media_id
        for item in logs.json()
    )


def test_employer_company_media_requires_owned_company_and_is_public_only_after_approval(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(media, "create_signed_url", lambda path, expires_in=300: f"https://storage.example/{path}")
    employer = register_employer_headers(client)
    other_employer = register_employer_headers(client)
    company = client.post("/api/v1/companies", headers=employer, json=company_payload("Media Company"))
    other_company = client.post("/api/v1/companies", headers=other_employer, json=company_payload("Other Company"))
    assert company.status_code == other_company.status_code == 201

    file = {"file": ("logo.png", b"\x89PNG\r\n\x1a\n", "image/png")}
    missing = client.post("/api/v1/media/upload", headers=employer, data={"purpose": "company_logo"}, files=file)
    assert missing.status_code == 400

    foreign = client.post("/api/v1/media/upload", headers=employer, data={"purpose": "company_logo", "company_id": other_company.json()["id"]}, files=file)
    assert foreign.status_code == 403

    worker = worker_headers(client)
    worker_upload = client.post("/api/v1/media/upload", headers=worker, data={"purpose": "company_logo", "company_id": company.json()["id"]}, files=file)
    assert worker_upload.status_code == 403

    uploaded = client.post("/api/v1/media/upload", headers=employer, data={"purpose": "company_logo", "company_id": company.json()["id"]}, files=file)
    assert uploaded.status_code == 201, uploaded.text
    asset = uploaded.json()
    assert asset["company_id"] == company.json()["id"]
    assert asset["visibility"] == "private"
    assert client.get(f"/api/v1/media/public/{asset['id']}/preview").status_code == 404

    owner = owner_headers(client)
    reviewed_media = client.patch(f"/api/v1/owner/media/{asset['id']}/review", headers=owner, json={"status": "approved"})
    assert reviewed_media.status_code == 200
    assert client.get(f"/api/v1/media/public/{asset['id']}/preview").status_code == 404
    approved_company = client.patch(f"/api/v1/owner/companies/{company.json()['id']}/review", headers=owner, json={"status": "approved"})
    assert approved_company.status_code == 200
    public_preview = client.get(f"/api/v1/media/public/{asset['id']}/preview")
    assert public_preview.status_code == 200
    assert public_preview.json()["signed_url"].startswith("https://")


def test_resume_never_uses_public_preview(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    worker = worker_headers(client)
    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "resume"},
        files={"file": ("resume.pdf", b"%PDF-1.4\nPrivate resume", "application/pdf")},
    )
    assert upload.status_code == 201, upload.text
    asset_id = upload.json()["id"]
    owner = owner_headers(client)
    reviewed = client.patch(f"/api/v1/owner/media/{asset_id}/review", headers=owner, json={"status": "approved"})
    assert reviewed.status_code == 200
    assert reviewed.json()["visibility"] == "private"
    assert client.get(f"/api/v1/media/public/{asset_id}/preview").status_code == 404


def test_profile_photo_upload_approval_selection_and_deletion(client, monkeypatch):
    from backend.app.api import media

    monkeypatch.setattr(media, "upload_object", lambda *args, **kwargs: None)
    monkeypatch.setattr(media, "delete_object", lambda *args, **kwargs: None)

    worker = worker_headers(client)

    # Upload a new profile photo.
    upload = client.post(
        "/api/v1/media/upload",
        headers=worker,
        data={"purpose": "worker_avatar"},
        files={"file": ("avatar.png", b"\x89PNG\r\n\x1a\n", "image/png")},
    )
    assert upload.status_code == 201, upload.text
    media_id = upload.json()["id"]
    assert upload.json()["status"] == "pending"

    # Pending photos cannot be selected.
    pending_select = client.patch(
        f"/api/v1/media/profile-photo/{media_id}",
        headers=worker,
    )
    assert pending_select.status_code == 404

    me = client.get("/api/v1/auth/me", headers=worker)
    assert me.status_code == 200
    assert me.json()["profile_photo_id"] is None

    # Owner approval automatically selects the photo.
    owner_auth = owner_headers(client)
    approved = client.patch(
        f"/api/v1/owner/media/{media_id}/review",
        headers=owner_auth,
        json={"status": "approved"},
    )
    assert approved.status_code == 200, approved.text
    assert approved.json()["status"] == "approved"

    me = client.get("/api/v1/auth/me", headers=worker)
    assert me.status_code == 200
    assert me.json()["profile_photo_id"] == media_id

    # The user can explicitly select the approved photo too.
    selected = client.patch(
        f"/api/v1/media/profile-photo/{media_id}",
        headers=worker,
    )
    assert selected.status_code == 200, selected.text
    assert selected.json()["profile_photo_id"] == media_id

    # Deleting the selected photo clears the profile reference.
    deleted = client.delete(
        f"/api/v1/media/{media_id}",
        headers=worker,
    )
    assert deleted.status_code == 204

    me = client.get("/api/v1/auth/me", headers=worker)
    assert me.status_code == 200
    assert me.json()["profile_photo_id"] is None

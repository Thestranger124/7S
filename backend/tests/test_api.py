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

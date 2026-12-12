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

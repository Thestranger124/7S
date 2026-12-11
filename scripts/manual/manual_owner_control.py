from getpass import getpass
from uuid import uuid4

from fastapi.testclient import TestClient
from backend.app.main import app

client = TestClient(app)

email = input("Owner email: ").strip()
password = getpass("Owner password: ")

login = client.post("/api/v1/auth/login", json={
    "email": email,
    "password": password,
})
print("OWNER LOGIN:", login.status_code)
assert login.status_code == 200, login.text

owner_headers = {
    "Authorization": f"Bearer {login.json()['access_token']}"
}

# Create a test Worker
worker_email = f"control-{uuid4().hex[:8]}@example.com"
worker_password = "WorkerControlTest123!"

register = client.post("/api/v1/auth/register", json={
    "email": worker_email,
    "full_name": "Control Test Worker",
    "password": worker_password,
})
print("WORKER REGISTER:", register.status_code)
assert register.status_code == 201, register.text

worker_id = register.json()["id"]

# List users
users = client.get("/api/v1/owner/users", headers=owner_headers)
print("OWNER USER LIST:", users.status_code)
assert users.status_code == 200, users.text
assert any(user["id"] == worker_id for user in users.json())

# Worker must not access Owner user list
worker_login = client.post("/api/v1/auth/login", json={
    "email": worker_email,
    "password": worker_password,
})
worker_headers = {
    "Authorization": f"Bearer {worker_login.json()['access_token']}"
}
denied = client.get("/api/v1/owner/users", headers=worker_headers)
print("WORKER USER LIST ACCESS:", denied.status_code)
assert denied.status_code == 403

# Owner changes Worker to Staff
role_update = client.patch(
    f"/api/v1/owner/users/{worker_id}/role",
    headers=owner_headers,
    json={"role": "staff"},
)
print("ROLE UPDATE:", role_update.status_code, role_update.json().get("role"))
assert role_update.status_code == 200
assert role_update.json()["role"] == "staff"

# Owner disables the account
status_update = client.patch(
    f"/api/v1/owner/users/{worker_id}/status",
    headers=owner_headers,
    json={"is_active": False},
)
print("ACCOUNT DISABLE:", status_update.status_code)
assert status_update.status_code == 200
assert status_update.json()["is_active"] is False

# Disabled user cannot log in
disabled_login = client.post("/api/v1/auth/login", json={
    "email": worker_email,
    "password": worker_password,
})
print("DISABLED ACCOUNT LOGIN:", disabled_login.status_code)
assert disabled_login.status_code == 403

# Check audit records
logs = client.get("/api/v1/owner/audit-logs", headers=owner_headers)
print("AUDIT LOGS:", logs.status_code)
assert logs.status_code == 200
assert any(log["action"] == "user.role_updated" for log in logs.json())
assert any(log["action"] == "user.status_updated" for log in logs.json())

# Owner role must not be assignable through this endpoint
owner_id = login.json()["user"]["id"]
protected = client.patch(
    f"/api/v1/owner/users/{owner_id}/role",
    headers=owner_headers,
    json={"role": "owner"},
)
print("OWNER ROLE PROTECTION:", protected.status_code)
assert protected.status_code == 400

print("\nALL OWNER CONTROL TESTS PASSED")

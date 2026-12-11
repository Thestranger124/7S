from getpass import getpass
from uuid import uuid4

from fastapi.testclient import TestClient
from backend.app.main import app

client = TestClient(app)

owner_email = input("Owner email: ").strip()
owner_password = getpass("Owner password: ")

owner_login = client.post(
    "/api/v1/auth/login",
    json={"email": owner_email, "password": owner_password},
)
print("OWNER LOGIN:", owner_login.status_code)

if owner_login.status_code != 200:
    raise SystemExit("Owner login failed.")

owner_token = owner_login.json()["access_token"]

owner_response = client.get(
    "/api/v1/owner/dashboard",
    headers={"Authorization": f"Bearer {owner_token}"},
)
print("OWNER ACCESS:", owner_response.status_code, owner_response.json())

worker_email = f"rbac-{uuid4().hex[:8]}@example.com"
worker_password = "WorkerTestPassword123!"

worker_register = client.post(
    "/api/v1/auth/register",
    json={
        "email": worker_email,
        "full_name": "RBAC Test Worker",
        "password": worker_password,
    },
)
print("WORKER REGISTER:", worker_register.status_code)

worker_login = client.post(
    "/api/v1/auth/login",
    json={"email": worker_email, "password": worker_password},
)
worker_token = worker_login.json()["access_token"]

worker_response = client.get(
    "/api/v1/owner/dashboard",
    headers={"Authorization": f"Bearer {worker_token}"},
)
print("WORKER ACCESS:", worker_response.status_code, worker_response.json())

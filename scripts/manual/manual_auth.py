from fastapi.testclient import TestClient
from backend.app.main import app
from uuid import uuid4

client = TestClient(app)

email = f"test-{uuid4().hex[:8]}@example.com"
password = "TestPassword123!"

register = client.post(
    "/api/v1/auth/register",
    json={
        "email": email,
        "full_name": "Test Worker",
        "password": password,
    },
)
print("REGISTER:", register.status_code, register.json())

login = client.post(
    "/api/v1/auth/login",
    json={"email": email, "password": password},
)
print("LOGIN:", login.status_code)

token = login.json().get("access_token") if login.status_code == 200 else None
print("TOKEN:", "RECEIVED" if token else "MISSING")

if token:
    me = client.get(
        "/api/v1/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    print("ME:", me.status_code, me.json())

wrong_login = client.post(
    "/api/v1/auth/login",
    json={"email": email, "password": "WrongPassword123!"},
)
print("WRONG PASSWORD:", wrong_login.status_code)

duplicate = client.post(
    "/api/v1/auth/register",
    json={
        "email": email,
        "full_name": "Duplicate Worker",
        "password": password,
    },
)
print("DUPLICATE EMAIL:", duplicate.status_code)

no_token = client.get("/api/v1/auth/me")
print("NO TOKEN:", no_token.status_code)

bad_token = client.get(
    "/api/v1/auth/me",
    headers={"Authorization": "Bearer invalid-token"},
)
print("INVALID TOKEN:", bad_token.status_code)

from typing import Literal
from urllib.parse import urlparse

from pydantic import SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "7*Stars API"
    app_version: str = "0.1.0"
    environment: Literal["development", "production", "testing"] = "development"
    database_url: str = "sqlite:///./7stars_dev.db"
    jwt_secret_key: str
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 30
    cors_origins: str = ""
    rate_limit_enabled: bool = True
    rate_limit_storage_uri: str = "memory://"
    supabase_url: str | None = None
    supabase_service_role_key: SecretStr | None = None
    supabase_publishable_key: str | None = None
    supabase_storage_bucket: str = "7stars-media"
    password_reset_base_url: str | None = None
    password_reset_otp_secret: SecretStr | None = None

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    @property
    def cors_origin_list(self) -> list[str]:
        return [
            origin.strip().rstrip("/")
            for origin in self.cors_origins.split(",")
            if origin.strip()
        ]

    @model_validator(mode="after")
    def validate_settings(self):
        if self.access_token_expire_minutes <= 0:
            raise ValueError("Token expiration must be positive")

        if self.jwt_algorithm != "HS256":
            raise ValueError("Only HS256 JWT algorithm is supported")

        if self.environment == "production":
            secret = self.jwt_secret_key.strip().lower()

            if len(self.jwt_secret_key) < 32:
                raise ValueError("Production JWT secret must be at least 32 characters")

            if any(word in secret for word in (
                "replace-with", "placeholder", "change-me", "example"
            )):
                raise ValueError("Production JWT secret cannot be a placeholder")

            database_scheme = urlparse(self.database_url).scheme
            if database_scheme not in {"postgresql", "postgresql+psycopg"}:
                raise ValueError("Production requires PostgreSQL")

            if not self.rate_limit_enabled:
                raise ValueError("Production requires rate limiting enabled")

            storage_scheme = urlparse(self.rate_limit_storage_uri).scheme
            if storage_scheme not in {"redis", "rediss"}:
                raise ValueError("Production requires Redis rate-limit storage")

        if bool(self.supabase_url) != bool(self.supabase_service_role_key):
            raise ValueError(
                "Supabase URL and service role key must be configured together"
            )

        if self.supabase_url:
            parsed_supabase_url = urlparse(self.supabase_url)
            if parsed_supabase_url.scheme != "https" or not parsed_supabase_url.netloc:
                raise ValueError("Supabase URL must be a valid HTTPS URL")

        if self.password_reset_otp_secret is not None:
            otp_secret = self.password_reset_otp_secret.get_secret_value()
            if len(otp_secret) < 32:
                raise ValueError(
                    "Password reset OTP secret must be at least 32 characters"
                )

        if self.password_reset_base_url:
            parsed_reset_url = urlparse(self.password_reset_base_url)
            if (
                parsed_reset_url.scheme not in {"http", "https"}
                or not parsed_reset_url.hostname
                or parsed_reset_url.username
                or parsed_reset_url.password
                or parsed_reset_url.query
                or parsed_reset_url.fragment
            ):
                raise ValueError("Password reset base URL is invalid")

            if (
                self.environment == "production"
                and parsed_reset_url.scheme != "https"
            ):
                raise ValueError("Production password reset URL must use HTTPS")

        return self


settings = Settings()

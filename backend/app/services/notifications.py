from dataclasses import dataclass


@dataclass(frozen=True)
class DeliveryResult:
    sent: bool
    reason: str


def send_password_reset_email(email: str, reset_url: str) -> DeliveryResult:
    """Placeholder until an email provider is explicitly configured."""
    return DeliveryResult(
        sent=False,
        reason="Email delivery provider is not configured",
    )


def send_password_reset_sms(phone_number: str, otp: str) -> DeliveryResult:
    """Placeholder until an SMS provider is explicitly configured."""
    return DeliveryResult(
        sent=False,
        reason="SMS delivery provider is not configured",
    )

def normalize_phone(value: str) -> str | None:
    """Normalize supported Myanmar and international phone formats to E.164-like form."""
    digits = "".join(char for char in value.strip() if char.isdigit())

    if digits.startswith("00"):
        digits = digits[2:]
    elif digits.startswith("09"):
        digits = "95" + digits[1:]
    elif digits.startswith("959"):
        pass
    elif digits.startswith("9") and len(digits) == 10:
        digits = "95" + digits
    else:
        return None

    if not 8 <= len(digits) <= 15:
        return None

    return "+" + digits

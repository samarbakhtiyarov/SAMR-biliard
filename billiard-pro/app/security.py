from collections import defaultdict
import time
from fastapi import HTTPException, Request, status


class SlidingWindowLimiter:
    def __init__(self, max_attempts: int, window_seconds: int):
        self.max_attempts = max_attempts
        self.window_seconds = window_seconds
        self._hits: dict[str, list[float]] = defaultdict(list)

    def check(self, key: str, message: str = "Juda ko'p urinish. Birozdan keyin urinib ko'ring"):
        now = time.time()
        cutoff = now - self.window_seconds
        recent = [t for t in self._hits[key] if t > cutoff]
        if len(recent) >= self.max_attempts:
            raise HTTPException(status_code=status.HTTP_429_TOO_MANY_REQUESTS, detail=message)
        recent.append(now)
        self._hits[key] = recent

    def reset(self, key: str):
        self._hits.pop(key, None)


login_limiter = SlidingWindowLimiter(max_attempts=15, window_seconds=300)
lookup_limiter = SlidingWindowLimiter(max_attempts=30, window_seconds=60)


def get_client_ip(request: Request) -> str:
    direct_ip = request.client.host if request.client else "unknown"
    # Only trust X-Forwarded-For when the direct connection comes from a local/private reverse proxy
    is_trusted_proxy = (
        direct_ip in ("127.0.0.1", "::1")
        or direct_ip.startswith("10.")
        or direct_ip.startswith("172.")
        or direct_ip.startswith("192.168.")
    )
    if is_trusted_proxy:
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            return forwarded.split(",")[0].strip()
    return direct_ip

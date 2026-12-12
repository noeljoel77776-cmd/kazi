from functools import lru_cache

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime configuration, read from the environment or a local .env file."""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "postgresql+asyncpg://kazi:kazi@localhost:5432/kazi"
    # Connections per API process. Total = workers x (pool + overflow); keep it
    # under Postgres max_connections, or put PgBouncer in front.
    db_pool_size: int = 5
    db_max_overflow: int = 10
    db_pool_timeout: float = 10
    # 32+ bytes: HMAC-SHA256 keys shorter than the digest weaken the signature.
    jwt_secret: str = "development-only-secret-change-me-in-production"
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 30
    refresh_token_days: int = 30
    cors_origins: str = "http://localhost:3100"
    environment: str = "development"
    anthropic_api_key: str | None = None
    sms_provider: str = "console"

    # Phone push (see app/services/push.py). "console" logs what would be sent;
    # "fcm" sends through Firebase Cloud Messaging, which reaches Android
    # directly and iPhones through the APNs key uploaded to the Firebase
    # project. `fcm_credentials_file` is the service-account JSON from
    # Firebase → Project settings → Service accounts. "off" sends nothing.
    push_provider: str = "console"
    fcm_credentials_file: str | None = None
    #: A push older than this is dropped rather than sent: "new job nearby"
    #: twenty minutes late is noise, and the in-app copy is still there.
    push_max_age_minutes: int = 10

    # Client ids accepted for social sign-in, comma separated. Apple and Google
    # issue a different id per platform, so an app, an Android build and the
    # web are three audiences for the same person. Empty disables that provider.
    google_client_ids: str = ""
    apple_client_ids: str = ""

    # Commission the platform takes from every completed job.
    platform_fee_rate: float = 0.08
    currency: str = "TZS"

    # Uploads. The backend is swappable (see app/services/storage); `media_root`
    # only matters to the filesystem one.
    storage_backend: str = "local"
    media_root: str = "./var/media"
    #: How long a minted media URL stays good. Short, because the link is the
    #: permission: anyone holding one can fetch the object until it expires.
    media_url_ttl_seconds: int = 900
    max_photo_mb: int = 8
    max_document_mb: int = 12
    #: How many uploads one account may hold that nothing references yet. The
    #: size cap bounds a single file; this bounds how many a client can leave
    #: lying around, which is the same disk from a different direction.
    max_unattached_uploads: int = 25

    @property
    def cors_origin_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @property
    def is_production(self) -> bool:
        return self.environment == "production"

    @model_validator(mode="after")
    def _check_production_secrets(self) -> "Settings":
        """A weak or default signing key must never reach production."""
        if self.is_production:
            if "change-me" in self.jwt_secret or len(self.jwt_secret) < 32:
                raise ValueError(
                    "JWT_SECRET must be set to a random value of at least 32 characters "
                    "in production"
                )
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()

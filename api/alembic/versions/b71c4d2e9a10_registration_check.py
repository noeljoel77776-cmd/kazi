"""registration check: citizenship document and home location

Revision ID: b71c4d2e9a10
Revises: e3f7ddb2e96a
Create Date: 2026-10-10 20:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql


revision: str = "b71c4d2e9a10"
down_revision: Union[str, Sequence[str], None] = "e3f7ddb2e96a"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

identity_status = postgresql.ENUM(
    "unsubmitted", "pending", "approved", "rejected", name="identity_status", create_type=False
)
citizenship_document = postgresql.ENUM(
    "national_id", "passport", "voter_id", "birth_certificate",
    name="citizenship_document",
    create_type=False,
)


def upgrade() -> None:
    bind = op.get_bind()
    identity_status.create(bind, checkfirst=True)
    citizenship_document.create(bind, checkfirst=True)

    op.add_column(
        "users",
        sa.Column("identity_status", identity_status, nullable=False, server_default="unsubmitted"),
    )
    op.add_column("users", sa.Column("identity_note", sa.Text(), nullable=True))
    op.create_index("ix_users_identity_status", "users", ["identity_status"])
    # Everyone already on KAZI was let in under the old rules; only accounts
    # created from now on go through the check.
    op.execute("UPDATE users SET identity_status = 'approved'")

    op.create_table(
        "account_verifications",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("user_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False),
        sa.Column("document_type", citizenship_document, nullable=False),
        sa.Column("document_media_id", sa.String(32), sa.ForeignKey("media_assets.id"), nullable=False),
        sa.Column("document_number", sa.String(64), nullable=True),
        sa.Column("lat", sa.Float(), nullable=False),
        sa.Column("lng", sa.Float(), nullable=False),
        sa.Column("accuracy_m", sa.Float(), nullable=True),
        sa.Column("gps_lat", sa.Float(), nullable=True),
        sa.Column("gps_lng", sa.Float(), nullable=True),
        sa.Column("place_label", sa.String(255), nullable=True),
        sa.Column("status", identity_status, nullable=False, server_default="pending"),
        sa.Column("reviewer_id", sa.String(32), sa.ForeignKey("users.id"), nullable=True),
        sa.Column("review_note", sa.Text(), nullable=True),
        sa.Column("submitted_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("decided_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_account_verifications_user_id", "account_verifications", ["user_id"])
    op.create_index("ix_account_verifications_status", "account_verifications", ["status"])


def downgrade() -> None:
    op.drop_index("ix_account_verifications_status", table_name="account_verifications")
    op.drop_index("ix_account_verifications_user_id", table_name="account_verifications")
    op.drop_table("account_verifications")
    op.drop_index("ix_users_identity_status", table_name="users")
    op.drop_column("users", "identity_note")
    op.drop_column("users", "identity_status")
    bind = op.get_bind()
    citizenship_document.drop(bind, checkfirst=True)
    identity_status.drop(bind, checkfirst=True)

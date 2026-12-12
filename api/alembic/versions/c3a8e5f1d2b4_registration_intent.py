"""registration: task provider or worker

Revision ID: c3a8e5f1d2b4
Revises: b71c4d2e9a10
Create Date: 2026-10-10 21:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "c3a8e5f1d2b4"
down_revision: Union[str, Sequence[str], None] = "b71c4d2e9a10"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("users", sa.Column("intent", sa.String(8), nullable=True))
    op.add_column(
        "account_verifications",
        sa.Column("intent", sa.String(8), nullable=False, server_default="hire"),
    )
    # Existing workers registered to work; everyone else to hire.
    op.execute(
        "UPDATE users SET intent = CASE WHEN 'worker' = ANY(roles) THEN 'work' ELSE 'hire' END"
    )


def downgrade() -> None:
    op.drop_column("account_verifications", "intent")
    op.drop_column("users", "intent")

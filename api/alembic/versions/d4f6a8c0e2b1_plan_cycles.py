"""plans: weekly or monthly, and a free first period

Revision ID: d4f6a8c0e2b1
Revises: c9e2a4b6d8f0
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "d4f6a8c0e2b1"
down_revision = "c9e2a4b6d8f0"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("subscriptions", sa.Column("cycle", sa.String(8), nullable=False, server_default="month"))
    op.add_column("subscriptions", sa.Column("trial", sa.Boolean(), nullable=False, server_default="false"))


def downgrade() -> None:
    op.drop_column("subscriptions", "trial")
    op.drop_column("subscriptions", "cycle")

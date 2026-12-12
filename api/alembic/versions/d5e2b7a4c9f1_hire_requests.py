"""hire requests: a dispatch offer the customer addressed to one worker

Revision ID: d5e2b7a4c9f1
Revises: c3a8e5f1d2b4
"""

import sqlalchemy as sa
from alembic import op

revision = "d5e2b7a4c9f1"
down_revision = "c3a8e5f1d2b4"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "job_offers",
        sa.Column("direct", sa.Boolean(), nullable=False, server_default=sa.false()),
    )


def downgrade() -> None:
    op.drop_column("job_offers", "direct")

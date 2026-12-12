"""worker listening_at: when the worker's app last asked for offers

Revision ID: a7c4e9b1d3f2
Revises: d5e2b7a4c9f1
"""

import sqlalchemy as sa
from alembic import op

revision = "a7c4e9b1d3f2"
down_revision = "d5e2b7a4c9f1"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("worker_profiles", sa.Column("listening_at", sa.DateTime(timezone=True), nullable=True))


def downgrade() -> None:
    op.drop_column("worker_profiles", "listening_at")

"""cancel reason codes

Revision ID: d4e8b2c6a9f1
Revises: c3d9a1f7e5b2
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "d4e8b2c6a9f1"
down_revision = "c3d9a1f7e5b2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Which listed reason was picked (services/cancel_reasons.py), beside the
    # readable text already kept in cancel_reason — so cancellations can be
    # counted by cause.
    op.add_column("jobs", sa.Column("cancel_code", sa.String(32), nullable=True))
    # Who cancelled: the customer, the worker or staff.
    op.add_column("jobs", sa.Column("cancelled_by", sa.String(16), nullable=True))


def downgrade() -> None:
    op.drop_column("jobs", "cancelled_by")
    op.drop_column("jobs", "cancel_code")

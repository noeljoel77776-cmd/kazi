"""where an SOS was raised

Revision ID: e7a1c3d5b8f2
Revises: d4e8b2c6a9f1
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "e7a1c3d5b8f2"
down_revision = "d4e8b2c6a9f1"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # The phone's position when an SOS was raised, as numbers the safety
    # panel can put on a map (the text in `body` is for reading).
    op.add_column("complaints", sa.Column("lat", sa.Float(), nullable=True))
    op.add_column("complaints", sa.Column("lng", sa.Float(), nullable=True))
    # When someone on the safety team took it on.
    op.add_column("complaints", sa.Column("acknowledged_at", sa.DateTime(timezone=True), nullable=True))


def downgrade() -> None:
    op.drop_column("complaints", "acknowledged_at")
    op.drop_column("complaints", "lng")
    op.drop_column("complaints", "lat")

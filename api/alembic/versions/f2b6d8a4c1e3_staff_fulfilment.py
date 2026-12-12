"""staff fulfilment: KAZI team profiles, crews and crew payouts

Revision ID: f2b6d8a4c1e3
Revises: e7a1c3d5b8f2
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "f2b6d8a4c1e3"
down_revision = "e7a1c3d5b8f2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # A staff member's "KAZI Team" profile: how they bid on and take jobs with
    # people they trust. Never listed, matched or offered jobs automatically.
    op.add_column(
        "worker_profiles",
        sa.Column("is_team", sa.Boolean(), nullable=False, server_default=sa.false()),
    )
    # Who is going for a team job: [{"name", "phone", "lead"}].
    op.add_column("jobs", sa.Column("crew", sa.JSON(), nullable=True))
    # How a team job's payout was shared among the crew.
    op.create_table(
        "crew_payouts",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("job_id", sa.String(32), sa.ForeignKey("jobs.id", ondelete="CASCADE"), nullable=False, index=True),
        sa.Column("staff_id", sa.String(32), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("name", sa.String(120), nullable=False),
        sa.Column("phone", sa.String(32), nullable=True),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("crew_payouts")
    op.drop_column("jobs", "crew")
    op.drop_column("worker_profiles", "is_team")

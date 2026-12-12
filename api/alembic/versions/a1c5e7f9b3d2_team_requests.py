"""team requests: one request, many workers

Revision ID: a1c5e7f9b3d2
Revises: f2b6d8a4c1e3
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "a1c5e7f9b3d2"
down_revision = "f2b6d8a4c1e3"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # A customer asking for several people at once — 12 cleaners, or 4
    # painters and 2 movers. Each place is an ordinary job in the group.
    op.create_table(
        "job_groups",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("reference", sa.String(16), nullable=False, unique=True),
        sa.Column("customer_id", sa.String(32), sa.ForeignKey("users.id"), nullable=False, index=True),
        sa.Column("title", sa.String(120), nullable=False),
        sa.Column("description", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.add_column("jobs", sa.Column("group_id", sa.String(32), sa.ForeignKey("job_groups.id", ondelete="SET NULL"), nullable=True))
    op.create_index("ix_jobs_group_id", "jobs", ["group_id"])
    # Which line of the request (a kind of work) and which place within it.
    op.add_column("jobs", sa.Column("group_role", sa.Integer(), nullable=True))
    op.add_column("jobs", sa.Column("group_slot", sa.Integer(), nullable=True))


def downgrade() -> None:
    op.drop_column("jobs", "group_slot")
    op.drop_column("jobs", "group_role")
    op.drop_index("ix_jobs_group_id", "jobs")
    op.drop_column("jobs", "group_id")
    op.drop_table("job_groups")

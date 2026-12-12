"""plans: pay per job, or a monthly subscription

Revision ID: b3d7f1a9c5e4
Revises: a1c5e7f9b3d2
Create Date: 2026-10-13
"""

import sqlalchemy as sa
from alembic import op

revision = "b3d7f1a9c5e4"
down_revision = "a1c5e7f9b3d2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # KAZI Plus (customers: no service fee) or KAZI Pro (workers: no
    # commission), paid monthly. Anyone without one pays per job.
    op.create_table(
        "subscriptions",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("user_id", sa.String(32), sa.ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True),
        sa.Column("plan", sa.String(16), nullable=False),
        # active, ended (cancelled and run out) or lapsed (renewal failed)
        sa.Column("status", sa.String(16), nullable=False),
        sa.Column("price", sa.Integer(), nullable=False),
        sa.Column("payment_method_id", sa.String(32), sa.ForeignKey("payment_methods.id", ondelete="SET NULL"), nullable=True),
        sa.Column("auto_renew", sa.Boolean(), nullable=False, server_default=sa.true()),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("current_period_end", sa.DateTime(timezone=True), nullable=False),
        sa.Column("ended_at", sa.DateTime(timezone=True), nullable=True),
    )
    # Every monthly charge, for the user's record and KAZI's books.
    op.create_table(
        "subscription_charges",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("subscription_id", sa.String(32), sa.ForeignKey("subscriptions.id", ondelete="CASCADE"), nullable=False, index=True),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(16), nullable=False),
        sa.Column("provider_ref", sa.String(128), nullable=True),
        sa.Column("failure_reason", sa.Text(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
    )
    # The customer's service fee on a job, apart from the worker's commission
    # (platform_fee is now their sum).
    op.add_column("payments", sa.Column("customer_fee", sa.Integer(), nullable=False, server_default="0"))


def downgrade() -> None:
    op.drop_column("payments", "customer_fee")
    op.drop_table("subscription_charges")
    op.drop_table("subscriptions")

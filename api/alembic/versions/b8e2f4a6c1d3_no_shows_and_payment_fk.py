"""no-show count on workers; deleting a saved payment method keeps the payments

Revision ID: b8e2f4a6c1d3
Revises: a7c4e9b1d3f2
"""

import sqlalchemy as sa
from alembic import op

revision = "b8e2f4a6c1d3"
down_revision = "a7c4e9b1d3f2"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("worker_profiles", sa.Column("no_show_count", sa.Integer(), nullable=False, server_default="0"))
    # A payment outlives the saved number it was made with: forgetting the
    # number must not be blocked by, or erase, the record of the payment.
    op.drop_constraint("payments_payment_method_id_fkey", "payments", type_="foreignkey")
    op.create_foreign_key(
        "payments_payment_method_id_fkey", "payments", "payment_methods",
        ["payment_method_id"], ["id"], ondelete="SET NULL",
    )


def downgrade() -> None:
    op.drop_constraint("payments_payment_method_id_fkey", "payments", type_="foreignkey")
    op.create_foreign_key("payments_payment_method_id_fkey", "payments", "payment_methods", ["payment_method_id"], ["id"])
    op.drop_column("worker_profiles", "no_show_count")

from sqlalchemy.orm import Session
from app.models import AuditLog, User


def log_action(db: Session, user: User, action: str, details: str = "") -> None:
    """Record an immutable audit log entry for every significant club action."""
    entry = AuditLog(
        club_id=user.club_id,
        user_id=user.id,
        user_name=user.full_name or user.username,
        user_role=user.role,
        action=action,
        details=details,
    )
    db.add(entry)
    db.commit()

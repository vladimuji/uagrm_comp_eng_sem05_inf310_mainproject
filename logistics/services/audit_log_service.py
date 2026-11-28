"""SQL Server access for audit-log reads and explicit system-event records."""

import json
from datetime import date, datetime

from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_result_sets,
    execute_single_result_set,
    execute_single_row,
)

MAX_SQL_INT = 2147483647
AUDIT_EXPORT_COLUMNS = (
    "id",
    "changed_at",
    "event_type",
    "action_name",
    "operation",
    "table_name",
    "row_id",
    "actor_name",
    "actor_id",
    "ip_address",
    "result_status",
    "is_critical",
    "context_json",
    "trigger_chain",
    "old_values",
    "new_values",
)


def _validate_audit_id(audit_log_id):
    if (
        isinstance(audit_log_id, bool)
        or not isinstance(audit_log_id, int)
        or audit_log_id <= 0
        or audit_log_id > MAX_SQL_INT
    ):
        raise ValueError("audit_log_id must be a positive integer.")


def _validate_date(value, parameter_name):
    if value is None:
        return
    if not isinstance(value, date) or isinstance(value, datetime):
        raise ValueError("{} must be a date.".format(parameter_name))


def _normalize_filter_text(value, parameter_name, max_length):
    if value is None:
        return None
    if not isinstance(value, str):
        raise ValueError("{} must be text.".format(parameter_name))
    value = value.strip()
    if len(value) > max_length:
        raise ValueError(
            "{} cannot exceed {} characters.".format(
                parameter_name,
                max_length,
            )
        )
    if not value:
        return None
    if parameter_name == "event_type" and value.upper() == "ALL":
        return "ALL"
    return value


def _validated_filters(from_date, to_date, event_type, actor_name):
    _validate_date(from_date, "from_date")
    _validate_date(to_date, "to_date")
    if from_date is not None and to_date is not None and from_date > to_date:
        raise ValueError("from_date must not be after to_date.")
    event_type = _normalize_filter_text(event_type, "event_type", 20)
    actor_name = _normalize_filter_text(actor_name, "actor_name", 200)
    return from_date, to_date, event_type, actor_name


def _validated_pagination(page_number, page_size):
    if (
        isinstance(page_number, bool)
        or not isinstance(page_number, int)
        or page_number < 1
        or page_number > MAX_SQL_INT
    ):
        raise ValueError("page_number must be a positive integer.")
    if (
        isinstance(page_size, bool)
        or not isinstance(page_size, int)
        or page_size < 1
        or page_size > 500
    ):
        raise ValueError("page_size must be between 1 and 500.")
    if (page_number - 1) * page_size > MAX_SQL_INT:
        raise ValueError("The requested page offset is too large.")


def list_audit_events(
    from_date=None,
    to_date=None,
    event_type=None,
    actor_name=None,
    page_number=1,
    page_size=20,
):
    from_date, to_date, event_type, actor_name = _validated_filters(
        from_date,
        to_date,
        event_type,
        actor_name,
    )
    _validated_pagination(page_number, page_size)
    result_sets = execute_result_sets(
        "EXEC dbo.sp_audit_log_list "
        "@from_date=%s, @to_date=%s, @event_type=%s, @actor_name=%s, "
        "@page_number=%s, @page_size=%s",
        [from_date, to_date, event_type, actor_name, page_number, page_size],
    )
    if (
        len(result_sets) != 2
        or len(result_sets[0]) != 1
        or "total_records" not in result_sets[0][0]
    ):
        raise SqlResultShapeError(
            "Expected a total row and an audit-event page."
        )
    return {
        "total_records": result_sets[0][0]["total_records"],
        "results": result_sets[1],
    }


def get_audit_log_kpis():
    result_sets = execute_result_sets("EXEC dbo.sp_audit_log_get_kpis")
    if len(result_sets) != 2 or len(result_sets[0]) != 1:
        raise SqlResultShapeError(
            "Expected one audit KPI row and an event-type distribution."
        )
    return {
        "kpis": result_sets[0][0],
        "event_types": result_sets[1],
    }


def list_audit_log_users():
    return execute_single_result_set("EXEC dbo.sp_audit_log_get_users")


def get_audit_event(audit_log_id):
    _validate_audit_id(audit_log_id)
    return execute_single_row(
        "EXEC dbo.sp_audit_log_get_by_id @audit_log_id=%s",
        [audit_log_id],
    )


def export_audit_events(
    from_date=None,
    to_date=None,
    event_type=None,
    actor_name=None,
):
    from_date, to_date, event_type, actor_name = _validated_filters(
        from_date,
        to_date,
        event_type,
        actor_name,
    )
    return execute_single_result_set(
        "EXEC dbo.sp_audit_log_export_data "
        "@from_date=%s, @to_date=%s, @event_type=%s, @actor_name=%s",
        [from_date, to_date, event_type, actor_name],
    )


def _normalize_json(value, parameter_name):
    if value is None:
        return None
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (json.JSONDecodeError, TypeError):
            raise ValueError("{} must contain valid JSON.".format(parameter_name))
        if not isinstance(parsed, (dict, list)):
            raise ValueError(
                "{} must be a JSON object or array.".format(parameter_name)
            )
        value = parsed
    elif not isinstance(value, (dict, list)):
        raise ValueError(
            "{} must be a JSON object or array.".format(parameter_name)
        )
    try:
        return json.dumps(
            value,
            ensure_ascii=False,
            separators=(",", ":"),
            allow_nan=False,
        )
    except (TypeError, ValueError):
        raise ValueError(
            "{} must be JSON serializable.".format(parameter_name)
        )


def _normalize_event_text(value, parameter_name, max_length, required=False):
    if value is None:
        if required:
            raise ValueError("{} is required.".format(parameter_name))
        return None
    if not isinstance(value, str):
        raise ValueError("{} must be text.".format(parameter_name))
    value = value.strip()
    if not value:
        if required:
            raise ValueError("{} is required.".format(parameter_name))
        return None
    if len(value) > max_length:
        raise ValueError(
            "{} cannot exceed {} characters.".format(
                parameter_name,
                max_length,
            )
        )
    return value


def record_audit_event(
    event_type,
    action_name=None,
    table_name=None,
    operation=None,
    row_id=None,
    result_status="OK",
    is_critical=False,
    actor_name=None,
    actor_id=None,
    ip_address=None,
    context_json=None,
    trigger_chain=None,
    old_values=None,
    new_values=None,
):
    """Record an explicitly prepared event; callers must redact sensitive data."""
    event_type = _normalize_event_text(
        event_type,
        "event_type",
        20,
        required=True,
    )
    action_name = _normalize_event_text(action_name, "action_name", 200)
    table_name = _normalize_event_text(table_name, "table_name", 50)
    operation = _normalize_event_text(operation, "operation", 10)
    row_id = _normalize_event_text(row_id, "row_id", 100)
    result_status = _normalize_event_text(
        result_status,
        "result_status",
        20,
        required=True,
    )
    actor_name = _normalize_event_text(actor_name, "actor_name", 200)
    ip_address = _normalize_event_text(ip_address, "ip_address", 45)
    trigger_chain = _normalize_event_text(
        trigger_chain,
        "trigger_chain",
        300,
    )
    if (
        isinstance(actor_id, bool)
        or (
            actor_id is not None
            and (
                not isinstance(actor_id, int)
                or actor_id < 1
                or actor_id > MAX_SQL_INT
            )
        )
    ):
        raise ValueError("actor_id must be a positive integer.")
    if not isinstance(is_critical, bool):
        raise ValueError("is_critical must be a boolean.")
    context_json = _normalize_json(context_json, "context_json")
    old_values = _normalize_json(old_values, "old_values")
    new_values = _normalize_json(new_values, "new_values")
    return execute_single_row(
        "EXEC dbo.sp_audit_log_record_event "
        "@event_type=%s, @action_name=%s, @table_name=%s, @operation=%s, "
        "@row_id=%s, @result_status=%s, @is_critical=%s, "
        "@actor_name=%s, @actor_id=%s, @ip_address=%s, "
        "@context_json=%s, @trigger_chain=%s, @old_values=%s, "
        "@new_values=%s",
        [
            event_type,
            action_name,
            table_name,
            operation,
            row_id,
            result_status,
            is_critical,
            actor_name,
            actor_id,
            ip_address,
            context_json,
            trigger_chain,
            old_values,
            new_values,
        ],
    )

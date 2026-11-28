"""SQL Server access for staff directory operations."""

from logistics.services.sql_result_service import (
    execute_single_result_set,
    execute_single_row,
)
from logistics.services.sql_node_service import sp_get_all_nodes

MAX_SQL_INT = 2147483647


def _validate_staff_id(staff_id):
    if (
        isinstance(staff_id, bool)
        or not isinstance(staff_id, int)
        or staff_id <= 0
        or staff_id > MAX_SQL_INT
    ):
        raise ValueError("staff_id must be a positive integer.")


def _validate_node_id(node_id):
    if node_id is None:
        return
    if (
        isinstance(node_id, bool)
        or not isinstance(node_id, int)
        or node_id <= 0
        or node_id > MAX_SQL_INT
    ):
        raise ValueError("node_id must be a positive integer.")


def _validate_text(value, name, max_length, required=False):
    if value is None and not required:
        return None
    if not isinstance(value, str):
        raise ValueError("{} must be text.".format(name))
    value = value.strip()
    if required and not value:
        raise ValueError("{} is required.".format(name))
    if len(value) > max_length:
        raise ValueError(
            "{} must not exceed {} characters.".format(name, max_length)
        )
    return value


def list_staff():
    return execute_single_result_set("EXEC dbo.sp_staff_list")


def list_staff_nodes():
    return sp_get_all_nodes()


def create_staff(
    first_name,
    last_name,
    ci,
    email,
    password_hash,
    is_admin,
    node_id,
    primary_mobile,
    address=None,
):
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    email = _validate_text(email, "email", 254, required=True)
    password_hash = _validate_text(
        password_hash,
        "password_hash",
        128,
        required=True,
    )
    if password_hash.startswith("!"):
        raise ValueError("password_hash must be a usable Django password hash.")
    if not isinstance(is_admin, bool):
        raise ValueError("is_admin must be a boolean.")
    _validate_node_id(node_id)
    if (is_admin and node_id is not None) or (not is_admin and node_id is None):
        raise ValueError(
            "General administrators cannot have a node; regional staff require one."
        )
    primary_mobile = _validate_text(
        primary_mobile,
        "primary_mobile",
        20,
        required=True,
    )
    address = _validate_text(address, "address", 200)
    return execute_single_row(
        "EXEC dbo.sp_staff_create "
        "@first_name=%s, @last_name=%s, @ci=%s, @email=%s, "
        "@password_hash=%s, @is_admin=%s, @node_id=%s, "
        "@primary_mobile=%s, @address=%s",
        [
            first_name,
            last_name,
            ci,
            email,
            password_hash,
            is_admin,
            node_id,
            primary_mobile,
            address,
        ],
    )


def update_staff(
    staff_id,
    first_name,
    last_name,
    ci,
    email,
    is_admin,
    node_id,
):
    _validate_staff_id(staff_id)
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    email = _validate_text(email, "email", 254, required=True)
    if not isinstance(is_admin, bool):
        raise ValueError("is_admin must be a boolean.")
    _validate_node_id(node_id)
    if (is_admin and node_id is not None) or (not is_admin and node_id is None):
        raise ValueError(
            "General administrators cannot have a node; regional staff require one."
        )
    return execute_single_row(
        "EXEC dbo.sp_staff_update "
        "@staff_id=%s, @first_name=%s, @last_name=%s, @ci=%s, "
        "@email=%s, @is_admin=%s, @node_id=%s",
        [
            staff_id,
            first_name,
            last_name,
            ci,
            email,
            is_admin,
            node_id,
        ],
    )


def delete_staff(staff_id):
    _validate_staff_id(staff_id)
    return execute_single_row(
        "EXEC dbo.sp_staff_delete @staff_id=%s",
        [staff_id],
    )


def get_staff_kpis():
    return execute_single_row("EXEC dbo.sp_staff_get_kpis")

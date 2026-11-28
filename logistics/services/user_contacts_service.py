"""SQL Server access for users' multi-value phone and address contacts."""

from logistics.services.sql_result_service import (
    execute_single_result_set,
    execute_single_row,
)

MAX_SQL_INT = 2147483647


def _validate_user_id(user_id):
    if (
        isinstance(user_id, bool)
        or not isinstance(user_id, int)
        or user_id <= 0
        or user_id > MAX_SQL_INT
    ):
        raise ValueError("user_id must be a positive integer.")


def _validate_contact(value, name, max_length):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("{} is required.".format(name))
    value = value.strip()
    if len(value) > max_length:
        raise ValueError(
            "{} must not exceed {} characters.".format(name, max_length)
        )
    return value


def _validate_is_primary(is_primary):
    if not isinstance(is_primary, bool):
        raise ValueError("is_primary must be a boolean.")


def get_user_mobiles(user_id):
    _validate_user_id(user_id)
    return execute_single_result_set(
        "EXEC dbo.sp_user_mobiles_get @user_id=%s",
        [user_id],
    )


def add_user_mobile(user_id, mobile, is_primary=False):
    _validate_user_id(user_id)
    mobile = _validate_contact(mobile, "mobile", 20)
    _validate_is_primary(is_primary)
    return execute_single_row(
        "EXEC dbo.sp_user_mobile_add "
        "@user_id=%s, @mobile=%s, @is_primary=%s",
        [user_id, mobile, is_primary],
    )


def delete_user_mobile(user_id, mobile):
    _validate_user_id(user_id)
    mobile = _validate_contact(mobile, "mobile", 20)
    return execute_single_row(
        "EXEC dbo.sp_user_mobile_delete @user_id=%s, @mobile=%s",
        [user_id, mobile],
    )


def get_user_addresses(user_id):
    _validate_user_id(user_id)
    return execute_single_result_set(
        "EXEC dbo.sp_user_addresses_get @user_id=%s",
        [user_id],
    )


def add_user_address(user_id, address, is_primary=False):
    _validate_user_id(user_id)
    address = _validate_contact(address, "address", 200)
    _validate_is_primary(is_primary)
    return execute_single_row(
        "EXEC dbo.sp_user_address_add "
        "@user_id=%s, @address=%s, @is_primary=%s",
        [user_id, address, is_primary],
    )


def delete_user_address(user_id, address):
    _validate_user_id(user_id)
    address = _validate_contact(address, "address", 200)
    return execute_single_row(
        "EXEC dbo.sp_user_address_delete @user_id=%s, @address=%s",
        [user_id, address],
    )

"""SQL Server access for customer directory operations."""

from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_single_result_set,
    execute_single_row,
    execute_result_sets,
)

MAX_SQL_INT = 2147483647


def _validate_customer_id(customer_id):
    if (
        isinstance(customer_id, bool)
        or not isinstance(customer_id, int)
        or customer_id <= 0
        or customer_id > MAX_SQL_INT
    ):
        raise ValueError("customer_id must be a positive integer.")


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


def list_customers():
    return execute_single_result_set("EXEC dbo.sp_customer_list")


def get_customer(customer_id):
    _validate_customer_id(customer_id)
    result_sets = execute_result_sets(
        "EXEC dbo.sp_customer_get_by_id @customer_id=%s",
        [customer_id],
    )
    if len(result_sets) != 4:
        raise SqlResultShapeError(
            "Expected four customer detail result sets; received {}.".format(
                len(result_sets)
            )
        )
    if len(result_sets[0]) != 1:
        raise SqlResultShapeError(
            "Expected one customer profile row; received {}.".format(
                len(result_sets[0])
            )
        )
    return {
        "customer": result_sets[0][0],
        "mobiles": result_sets[1],
        "addresses": result_sets[2],
        "services": result_sets[3],
    }


def create_customer(
    first_name,
    last_name,
    ci,
    email,
    primary_mobile,
    secondary_mobile,
    address,
):
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    email = _validate_text(email, "email", 254)
    primary_mobile = _validate_text(
        primary_mobile,
        "primary_mobile",
        20,
        required=True,
    )
    secondary_mobile = _validate_text(
        secondary_mobile,
        "secondary_mobile",
        20,
    )
    address = _validate_text(address, "address", 200, required=True)

    return execute_single_row(
        "EXEC dbo.sp_customer_create "
        "@first_name=%s, @last_name=%s, @ci=%s, @email=%s, "
        "@primary_mobile=%s, @secondary_mobile=%s, @address=%s",
        [
            first_name,
            last_name,
            ci,
            email,
            primary_mobile,
            secondary_mobile,
            address,
        ],
    )


def update_customer(customer_id, first_name, last_name, email, ci):
    _validate_customer_id(customer_id)
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    email = _validate_text(email, "email", 254)
    ci = _validate_text(ci, "ci", 20, required=True)
    return execute_single_row(
        "EXEC dbo.sp_customer_update "
        "@customer_id=%s, @first_name=%s, @last_name=%s, "
        "@email=%s, @ci=%s",
        [customer_id, first_name, last_name, email, ci],
    )


def delete_customer(customer_id):
    _validate_customer_id(customer_id)
    return execute_single_row(
        "EXEC dbo.sp_customer_delete @customer_id=%s",
        [customer_id],
    )


def get_customer_kpis():
    return execute_single_row("EXEC dbo.sp_customer_get_kpis")

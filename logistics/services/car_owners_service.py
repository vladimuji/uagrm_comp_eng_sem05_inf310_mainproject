"""SQL Server access for truck-owner directory operations."""

from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_single_result_set,
    execute_single_row,
    execute_result_sets,
)

MAX_SQL_INT = 2147483647


def _validate_car_owner_id(car_owner_id):
    if (
        isinstance(car_owner_id, bool)
        or not isinstance(car_owner_id, int)
        or car_owner_id <= 0
        or car_owner_id > MAX_SQL_INT
    ):
        raise ValueError("car_owner_id must be a positive integer.")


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


def list_car_owners():
    return execute_single_result_set("EXEC dbo.sp_car_owner_list")


def get_car_owner(car_owner_id):
    _validate_car_owner_id(car_owner_id)
    result_sets = execute_result_sets(
        "EXEC dbo.sp_car_owner_get_by_id @car_owner_id=%s",
        [car_owner_id],
    )
    if len(result_sets) != 4:
        raise SqlResultShapeError(
            "Expected four car-owner detail result sets; received {}.".format(
                len(result_sets)
            )
        )
    if len(result_sets[0]) != 1:
        raise SqlResultShapeError(
            "Expected one car-owner profile row; received {}.".format(
                len(result_sets[0])
            )
        )
    return {
        "car_owner": result_sets[0][0],
        "mobiles": result_sets[1],
        "addresses": result_sets[2],
        "cars": result_sets[3],
    }


def create_car_owner(
    first_name,
    last_name,
    ci,
    crpva,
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
    crpva = _validate_text(crpva, "crpva", 50, required=True)
    email = _validate_text(email, "email", 254)
    primary_mobile = _validate_text(
        primary_mobile,
        "primary_mobile",
        20,
        required=True,
    )
    secondary_mobile = _validate_text(secondary_mobile, "secondary_mobile", 20)
    address = _validate_text(address, "address", 200, required=True)
    return execute_single_row(
        "EXEC dbo.sp_car_owner_create "
        "@first_name=%s, @last_name=%s, @ci=%s, @crpva=%s, @email=%s, "
        "@primary_mobile=%s, @secondary_mobile=%s, @address=%s",
        [
            first_name,
            last_name,
            ci,
            crpva,
            email,
            primary_mobile,
            secondary_mobile,
            address,
        ],
    )


def update_car_owner(car_owner_id, first_name, last_name, ci, crpva, email):
    _validate_car_owner_id(car_owner_id)
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    crpva = _validate_text(crpva, "crpva", 50, required=True)
    email = _validate_text(email, "email", 254)
    return execute_single_row(
        "EXEC dbo.sp_car_owner_update "
        "@car_owner_id=%s, @first_name=%s, @last_name=%s, @ci=%s, "
        "@crpva=%s, @email=%s",
        [car_owner_id, first_name, last_name, ci, crpva, email],
    )


def delete_car_owner(car_owner_id):
    _validate_car_owner_id(car_owner_id)
    return execute_single_row(
        "EXEC dbo.sp_car_owner_delete @car_owner_id=%s",
        [car_owner_id],
    )


def get_car_owner_kpis():
    return execute_single_row("EXEC dbo.sp_car_owner_get_kpis")

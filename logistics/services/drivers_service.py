"""SQL Server access for driver directory operations."""

from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_single_result_set,
    execute_single_row,
    execute_result_sets,
)

MAX_SQL_INT = 2147483647


def _validate_driver_id(driver_id):
    if (
        isinstance(driver_id, bool)
        or not isinstance(driver_id, int)
        or driver_id <= 0
        or driver_id > MAX_SQL_INT
    ):
        raise ValueError("driver_id must be a positive integer.")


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


def list_drivers():
    return execute_single_result_set("EXEC dbo.sp_driver_list")


def get_driver(driver_id):
    _validate_driver_id(driver_id)
    result_sets = execute_result_sets(
        "EXEC dbo.sp_driver_get_by_id @driver_id=%s",
        [driver_id],
    )
    if len(result_sets) != 3:
        raise SqlResultShapeError(
            "Expected three driver detail result sets; received {}.".format(
                len(result_sets)
            )
        )
    if len(result_sets[0]) != 1:
        raise SqlResultShapeError(
            "Expected one driver profile row; received {}.".format(
                len(result_sets[0])
            )
        )
    return {
        "driver": result_sets[0][0],
        "mobiles": result_sets[1],
        "addresses": result_sets[2],
    }


def create_driver(
    first_name,
    last_name,
    ci,
    email,
    license,
    primary_mobile,
    address,
    car_plate=None,
):
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    email = _validate_text(email, "email", 254)
    license = _validate_text(license, "license", 50, required=True)
    primary_mobile = _validate_text(
        primary_mobile,
        "primary_mobile",
        20,
        required=True,
    )
    address = _validate_text(address, "address", 200, required=True)
    car_plate = _validate_text(car_plate, "car_plate", 20)
    return execute_single_row(
        "EXEC dbo.sp_driver_create "
        "@first_name=%s, @last_name=%s, @ci=%s, @email=%s, "
        "@license=%s, @primary_mobile=%s, @address=%s, @car_plate=%s",
        [
            first_name,
            last_name,
            ci,
            email,
            license,
            primary_mobile,
            address,
            car_plate,
        ],
    )


def update_driver(driver_id, first_name, last_name, ci, email, license):
    _validate_driver_id(driver_id)
    first_name = _validate_text(first_name, "first_name", 150, required=True)
    last_name = _validate_text(
        "" if last_name is None else last_name,
        "last_name",
        150,
    )
    ci = _validate_text(ci, "ci", 20, required=True)
    email = _validate_text(email, "email", 254)
    license = _validate_text(license, "license", 50, required=True)
    return execute_single_row(
        "EXEC dbo.sp_driver_update "
        "@driver_id=%s, @first_name=%s, @last_name=%s, @ci=%s, "
        "@email=%s, @license=%s",
        [driver_id, first_name, last_name, ci, email, license],
    )


def delete_driver(driver_id):
    _validate_driver_id(driver_id)
    return execute_single_row(
        "EXEC dbo.sp_driver_delete @driver_id=%s",
        [driver_id],
    )


def get_driver_kpis():
    return execute_single_row("EXEC dbo.sp_driver_get_kpis")


def list_unassigned_cars():
    return execute_single_result_set("EXEC dbo.sp_car_list_unassigned")

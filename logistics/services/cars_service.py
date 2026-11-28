"""SQL Server access for fleet vehicle operations."""

from logistics.services.sql_result_service import (
    execute_single_result_set,
    execute_single_row,
)

MAX_SQL_INT = 2147483647


def _validate_positive_integer(value, parameter_name):
    if (
        isinstance(value, bool)
        or not isinstance(value, int)
        or value <= 0
        or value > MAX_SQL_INT
    ):
        raise ValueError("{} must be a positive integer.".format(parameter_name))


def _validate_optional_positive_integer(value, parameter_name):
    if value is not None:
        _validate_positive_integer(value, parameter_name)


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


def _validate_boolean(value, name):
    if not isinstance(value, bool):
        raise ValueError("{} must be a boolean.".format(name))


def list_cars():
    return execute_single_result_set("EXEC dbo.sp_car_list")


def get_car(plate):
    plate = _validate_text(plate, "plate", 20, required=True)
    return execute_single_row(
        "EXEC dbo.sp_car_get_by_plate @plate=%s",
        [plate],
    )


def create_car(
    plate,
    brand,
    model,
    color,
    capacity,
    car_owner_id,
    driver_id=None,
    in_maintenance=False,
):
    plate = _validate_text(plate, "plate", 20, required=True)
    brand = _validate_text(brand, "brand", 50, required=True)
    model = _validate_text(model, "model", 50, required=True)
    color = _validate_text(color, "color", 30, required=True)
    capacity = _validate_text(capacity, "capacity", 30, required=True)
    _validate_positive_integer(car_owner_id, "car_owner_id")
    _validate_optional_positive_integer(driver_id, "driver_id")
    _validate_boolean(in_maintenance, "in_maintenance")
    return execute_single_row(
        "EXEC dbo.sp_car_create "
        "@plate=%s, @brand=%s, @model=%s, @color=%s, @capacity=%s, "
        "@car_owner_id=%s, @driver_id=%s, @in_maintenance=%s",
        [
            plate,
            brand,
            model,
            color,
            capacity,
            car_owner_id,
            driver_id,
            in_maintenance,
        ],
    )


def update_car(plate, brand, model, color, capacity, in_maintenance):
    plate = _validate_text(plate, "plate", 20, required=True)
    brand = _validate_text(brand, "brand", 50, required=True)
    model = _validate_text(model, "model", 50, required=True)
    color = _validate_text(color, "color", 30, required=True)
    capacity = _validate_text(capacity, "capacity", 30, required=True)
    _validate_boolean(in_maintenance, "in_maintenance")
    return execute_single_row(
        "EXEC dbo.sp_car_update "
        "@plate=%s, @brand=%s, @model=%s, @color=%s, @capacity=%s, "
        "@in_maintenance=%s",
        [plate, brand, model, color, capacity, in_maintenance],
    )


def assign_car_driver(plate, driver_id):
    plate = _validate_text(plate, "plate", 20, required=True)
    _validate_positive_integer(driver_id, "driver_id")
    return execute_single_row(
        "EXEC dbo.sp_car_assign_driver @plate=%s, @driver_id=%s",
        [plate, driver_id],
    )


def unassign_car_driver(plate):
    plate = _validate_text(plate, "plate", 20, required=True)
    return execute_single_row(
        "EXEC dbo.sp_car_unassign_driver @plate=%s",
        [plate],
    )


def delete_car(plate):
    plate = _validate_text(plate, "plate", 20, required=True)
    return execute_single_row(
        "EXEC dbo.sp_car_delete @plate=%s",
        [plate],
    )


def get_car_kpis():
    return execute_single_row("EXEC dbo.sp_car_get_kpis")


def list_car_owner_options():
    return execute_single_result_set("EXEC dbo.sp_car_owner_list_simple")

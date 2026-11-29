"""SQL Server access for geographic-zone operations."""

from decimal import Decimal, InvalidOperation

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


def _validate_base_fare(value):
    if isinstance(value, bool):
        raise ValueError("base_fare must be a valid non-negative amount.")
    try:
        base_fare = Decimal(str(value))
    except (InvalidOperation, TypeError, ValueError):
        raise ValueError("base_fare must be a valid non-negative amount.")
    if (
        not base_fare.is_finite()
        or base_fare < 0
        or base_fare.as_tuple().exponent < -2
        or base_fare >= Decimal("10000000000")
    ):
        raise ValueError("base_fare must fit DECIMAL(12, 2).")
    return base_fare


def list_zones():
    return execute_single_result_set("EXEC dbo.sp_zone_list")


def list_coverage_types():
    return execute_single_result_set(
        "SELECT id AS coverage_type_id, description AS coverage_type "
        "FROM dbo.coverage_type WHERE deleted_at IS NULL "
        "ORDER BY description, id"
    )


def create_zone(
    zone_name,
    coverage_type_id,
    description,
    base_fare,
    latitude=None,
    longitude=None,
):
    zone_name = _validate_text(zone_name, "zone_name", 100, required=True)
    _validate_positive_integer(coverage_type_id, "coverage_type_id")
    description = _validate_text(
        description,
        "description",
        200,
        required=True,
    )
    base_fare = _validate_base_fare(base_fare)
    latitude = _validate_text(latitude, "latitude", 50)
    longitude = _validate_text(longitude, "longitude", 50)
    return execute_single_row(
        "EXEC dbo.sp_zone_create "
        "@zone_name=%s, @coverage_type_id=%s, @description=%s, "
        "@base_fare=%s, @latitude=%s, @longitude=%s",
        [
            zone_name,
            coverage_type_id,
            description,
            base_fare,
            latitude,
            longitude,
        ],
    )


def update_zone(
    zone_id,
    zone_name,
    coverage_type_id,
    description,
    base_fare,
    latitude=None,
    longitude=None,
):
    _validate_positive_integer(zone_id, "zone_id")
    zone_name = _validate_text(zone_name, "zone_name", 100, required=True)
    _validate_positive_integer(coverage_type_id, "coverage_type_id")
    description = _validate_text(
        description,
        "description",
        200,
        required=True,
    )
    base_fare = _validate_base_fare(base_fare)
    latitude = _validate_text(latitude, "latitude", 50)
    longitude = _validate_text(longitude, "longitude", 50)
    return execute_single_row(
        "EXEC dbo.sp_zone_update "
        "@zone_id=%s, @zone_name=%s, @coverage_type_id=%s, "
        "@description=%s, @base_fare=%s, @latitude=%s, @longitude=%s",
        [
            zone_id,
            zone_name,
            coverage_type_id,
            description,
            base_fare,
            latitude,
            longitude,
        ],
    )


def delete_zone(zone_id):
    _validate_positive_integer(zone_id, "zone_id")
    return execute_single_row(
        "EXEC dbo.sp_zone_delete @zone_id=%s",
        [zone_id],
    )


def get_zone_kpis():
    return execute_single_row("EXEC dbo.sp_zone_get_kpis")

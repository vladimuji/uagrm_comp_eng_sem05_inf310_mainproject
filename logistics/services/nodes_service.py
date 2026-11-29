"""SQL Server access for geographic-node operations."""

import math

from logistics.services.sql_node_service import (
    STATUS_NOT_FOUND,
    STATUS_OK,
    sp_create_node,
    sp_delete_node,
    sp_get_all_nodes,
)
from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_single_result_set,
    execute_single_row,
)

MAX_SQL_INT = 2147483647


class NodeNotFoundError(Exception):
    """Raised when a node operation targets no active node."""


def _validate_node_id(node_id):
    if (
        isinstance(node_id, bool)
        or not isinstance(node_id, int)
        or node_id <= 0
        or node_id > MAX_SQL_INT
    ):
        raise ValueError("node_id must be a positive integer.")


def _validate_text(value, name, max_length):
    if not isinstance(value, str):
        raise ValueError("{} must be text.".format(name))
    value = value.strip()
    if not value:
        raise ValueError("{} is required.".format(name))
    if len(value) > max_length:
        raise ValueError("{} must not exceed {} characters.".format(name, max_length))
    return value


def _validate_coordinate(value, name, minimum, maximum):
    if isinstance(value, bool):
        raise ValueError("{} must be a valid coordinate.".format(name))
    try:
        coordinate = float(value)
    except (TypeError, ValueError):
        raise ValueError("{} must be a valid coordinate.".format(name))
    if not math.isfinite(coordinate) or not minimum <= coordinate <= maximum:
        raise ValueError("{} is outside the valid coordinate range.".format(name))
    return coordinate


def list_nodes():
    return sp_get_all_nodes()


def get_node(node_id):
    _validate_node_id(node_id)
    return next(
        (node for node in list_nodes() if node["id"] == node_id),
        None,
    )


def list_listed_nodes():
    return execute_single_result_set(
        "SELECT id, city_name, state, latitude, longitude, listed "
        "FROM dbo.fn_nodes_get_listed() ORDER BY state, city_name, id"
    )


def create_node(city_name, state, latitude, longitude, listed=False):
    city_name = _validate_text(city_name, "city_name", 50)
    state = _validate_text(state, "state", 100)
    latitude = _validate_coordinate(latitude, "latitude", -90, 90)
    longitude = _validate_coordinate(longitude, "longitude", -180, 180)
    if not isinstance(listed, bool):
        raise ValueError("listed must be a boolean.")
    result = sp_create_node(
        city_name,
        state,
        latitude,
        longitude,
        listed,
    )
    if result is None or "node_id" not in result:
        raise SqlResultShapeError(
            "Expected sp_insert_node to return a node_id row."
        )
    return result


def update_node(node_id, city_name, state, latitude, longitude):
    _validate_node_id(node_id)
    city_name = _validate_text(city_name, "city_name", 50)
    state = _validate_text(state, "state", 100)
    latitude = _validate_coordinate(latitude, "latitude", -90, 90)
    longitude = _validate_coordinate(longitude, "longitude", -180, 180)
    return execute_single_row(
        "EXEC dbo.sp_node_update "
        "@id=%s, @city_name=%s, @state=%s, @latitude=%s, @longitude=%s",
        [node_id, city_name, state, latitude, longitude],
    )


def toggle_node_listed(node_id, listed):
    _validate_node_id(node_id)
    if not isinstance(listed, bool):
        raise ValueError("listed must be a boolean.")
    return execute_single_row(
        "EXEC dbo.sp_node_toggle_listed @id=%s, @listed=%s",
        [node_id, listed],
    )


def delete_node(node_id):
    _validate_node_id(node_id)
    status = sp_delete_node(node_id)
    if status == STATUS_NOT_FOUND:
        raise NodeNotFoundError("No active node was found.")
    if status != STATUS_OK:
        raise SqlResultShapeError(
            "sp_delete_node returned an unexpected status: {}.".format(status)
        )
    return {"node_id": node_id, "status": status}


def get_node_kpis():
    return execute_single_row("EXEC dbo.sp_node_get_kpis")

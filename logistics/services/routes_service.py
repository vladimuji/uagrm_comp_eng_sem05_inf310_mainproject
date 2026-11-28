"""SQL Server access for directed road-edge and route operations."""

import json
from datetime import time
from decimal import Decimal, InvalidOperation

from logistics.services.sql_result_service import (
    SqlResultShapeError,
    execute_single_result_set,
    execute_single_row,
    execute_result_sets,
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


def _validate_decimal(value, name):
    if isinstance(value, bool):
        raise ValueError("{} must be a non-negative amount.".format(name))
    try:
        amount = Decimal(str(value))
    except (InvalidOperation, TypeError, ValueError):
        raise ValueError("{} must be a non-negative amount.".format(name))
    if (
        not amount.is_finite()
        or amount < 0
        or amount.as_tuple().exponent < -2
        or amount >= Decimal("10000000000")
    ):
        raise ValueError("{} must fit DECIMAL(12, 2).".format(name))
    return amount


def _validate_time(value):
    if not isinstance(value, time):
        raise ValueError("time_lapse must be a time value.")
    if value.tzinfo is not None:
        raise ValueError("time_lapse cannot include a timezone.")
    return value


def _validate_boolean(value, name):
    if not isinstance(value, bool):
        raise ValueError("{} must be a boolean.".format(name))


def _normalize_google_json(value):
    if value is None:
        return "{}"
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (json.JSONDecodeError, TypeError):
            raise ValueError("google_json must contain valid JSON.")
        if not isinstance(parsed, (dict, list)):
            raise ValueError("google_json must be a JSON object or array.")
        return value
    if not isinstance(value, (dict, list)):
        raise ValueError("google_json must be a JSON object or array.")
    try:
        return json.dumps(
            value,
            ensure_ascii=False,
            separators=(",", ":"),
            allow_nan=False,
        )
    except (TypeError, ValueError):
        raise ValueError("google_json must be JSON serializable.")


def _validate_edge_values(
    origin_node,
    destination_node,
    range_km,
    time_lapse,
    gas_cost,
    cash_cost,
    locked_road,
    google_json,
):
    _validate_positive_integer(origin_node, "origin_node")
    _validate_positive_integer(destination_node, "destination_node")
    if origin_node == destination_node:
        raise ValueError("origin_node and destination_node must differ.")
    range_km = _validate_decimal(range_km, "range_km")
    time_lapse = _validate_time(time_lapse)
    gas_cost = _validate_decimal(gas_cost, "gas_cost")
    cash_cost = _validate_decimal(cash_cost, "cash_cost")
    _validate_boolean(locked_road, "locked_road")
    google_json = _normalize_google_json(google_json)
    return (
        range_km,
        time_lapse,
        gas_cost,
        cash_cost,
        locked_road,
        google_json,
    )


def list_edges():
    return execute_single_result_set("EXEC dbo.sp_edge_list")


def get_edge(origin_node, destination_node):
    _validate_positive_integer(origin_node, "origin_node")
    _validate_positive_integer(destination_node, "destination_node")
    rows = execute_single_result_set(
        "EXEC dbo.sp_edge_get @origin_node=%s, @destination_node=%s",
        [origin_node, destination_node],
    )
    if not rows:
        raise SqlResultShapeError("Expected route details for the edge.")
    edge_fields = (
        "origin_node",
        "origin_city",
        "destination_node",
        "destination_city",
        "range_km",
        "time_lapse",
        "gas_cost",
        "cash_cost",
        "total_cost",
        "locked_road",
        "google_json",
    )
    if any(field not in rows[0] for field in edge_fields):
        raise SqlResultShapeError(
            "The edge detail result is missing required columns."
        )
    leg_fields = {
        "leg",
        "route_found",
        "leg_range_km",
        "leg_time_lapse",
        "leg_gas_cost",
        "leg_cash_cost",
        "leg_total_cost",
        "leg_locked_road",
    }
    if any(not leg_fields.issubset(row) for row in rows):
        raise SqlResultShapeError(
            "The route-cost result is missing required columns."
        )
    edge = {field: rows[0][field] for field in edge_fields}
    legs = [
        {
            "leg": row["leg"],
            "route_found": row["route_found"],
            "range_km": row["leg_range_km"],
            "time_lapse": row["leg_time_lapse"],
            "gas_cost": row["leg_gas_cost"],
            "cash_cost": row["leg_cash_cost"],
            "total_cost": row["leg_total_cost"],
            "locked_road": row["leg_locked_road"],
        }
        for row in rows
    ]
    return {"edge": edge, "direct_route_costs": legs}


def create_edge(
    origin_node,
    destination_node,
    range_km,
    time_lapse,
    gas_cost,
    cash_cost,
    locked_road=False,
    google_json=None,
):
    values = _validate_edge_values(
        origin_node,
        destination_node,
        range_km,
        time_lapse,
        gas_cost,
        cash_cost,
        locked_road,
        google_json,
    )
    return execute_single_row(
        "EXEC dbo.sp_edge_create "
        "@origin_node=%s, @destination_node=%s, @range_km=%s, "
        "@time_lapse=%s, @gas_cost=%s, @cash_cost=%s, "
        "@locked_road=%s, @google_json=%s",
        [
            origin_node,
            destination_node,
            *values,
        ],
    )


def update_edge(
    old_origin_node,
    old_destination_node,
    origin_node,
    destination_node,
    range_km,
    time_lapse,
    gas_cost,
    cash_cost,
    locked_road,
    google_json=None,
):
    _validate_positive_integer(old_origin_node, "old_origin_node")
    _validate_positive_integer(old_destination_node, "old_destination_node")
    values = _validate_edge_values(
        origin_node,
        destination_node,
        range_km,
        time_lapse,
        gas_cost,
        cash_cost,
        locked_road,
        google_json,
    )
    return execute_single_row(
        "EXEC dbo.sp_edge_update "
        "@old_origin_node=%s, @old_destination_node=%s, "
        "@origin_node=%s, @destination_node=%s, @range_km=%s, "
        "@time_lapse=%s, @gas_cost=%s, @cash_cost=%s, "
        "@locked_road=%s, @google_json=%s",
        [
            old_origin_node,
            old_destination_node,
            origin_node,
            destination_node,
            *values,
        ],
    )


def delete_edge(origin_node, destination_node):
    _validate_positive_integer(origin_node, "origin_node")
    _validate_positive_integer(destination_node, "destination_node")
    return execute_single_row(
        "EXEC dbo.sp_edge_delete "
        "@origin_node=%s, @destination_node=%s",
        [origin_node, destination_node],
    )


def toggle_edge_locked(origin_node, destination_node, locked_road):
    _validate_positive_integer(origin_node, "origin_node")
    _validate_positive_integer(destination_node, "destination_node")
    _validate_boolean(locked_road, "locked_road")
    return execute_single_row(
        "EXEC dbo.sp_edge_toggle_locked "
        "@origin_node=%s, @destination_node=%s, @locked_road=%s",
        [origin_node, destination_node, locked_road],
    )


def get_edge_kpis():
    return execute_single_row("EXEC dbo.sp_edge_get_kpis")


def list_active_edge_alerts():
    return execute_single_result_set("EXEC dbo.sp_edge_list_active_alerts")


def calculate_optimal_route(origin_node, destination_node, weight_grams):
    _validate_positive_integer(origin_node, "origin_node")
    _validate_positive_integer(destination_node, "destination_node")
    if origin_node == destination_node:
        raise ValueError("origin_node and destination_node must differ.")
    if (
        isinstance(weight_grams, bool)
        or not isinstance(weight_grams, int)
        or not 1 <= weight_grams <= 30000
    ):
        raise ValueError("weight_grams must be between 1 and 30000.")

    result_sets = execute_result_sets(
        "EXEC dbo.sp_route_calculate_optimal "
        "@origin_node=%s, @destination_node=%s, @weight_grams=%s",
        [origin_node, destination_node, weight_grams],
    )
    if len(result_sets) != 2:
        raise SqlResultShapeError(
            "Expected two optimal-route result sets; received {}.".format(
                len(result_sets)
            )
        )
    if len(result_sets[0]) != 1:
        raise SqlResultShapeError(
            "Expected one optimal-route summary row; received {}.".format(
                len(result_sets[0])
            )
        )
    return {
        "summary": result_sets[0][0],
        "segments": result_sets[1],
    }

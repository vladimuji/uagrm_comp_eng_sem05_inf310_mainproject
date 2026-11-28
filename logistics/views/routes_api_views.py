import json
import logging
import math
import re
from decimal import Decimal, InvalidOperation

from django.db import DatabaseError
from django.http import JsonResponse
from django.utils.dateparse import parse_time
from django.views import View

from logistics.services import routes_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

ROUTE_ERROR_STATUSES = {
    54014: 404,
    54015: 400,
    54016: 400,
    54017: 404,
    54018: 404,
    54019: 409,
    54020: 400,
    54021: 400,
    54022: 404,
    54023: 404,
    54024: 404,
    54025: 409,
    54026: 404,
    54027: 400,
    54028: 404,
    54029: 400,
    54030: 400,
    54031: 400,
    54032: 400,
    54033: 404,
    54034: 500,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((540\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = ROUTE_ERROR_STATUSES.get(error_code)
    if status_code is None:
        return None

    message_match = re.search(
        r"\[SQL Server\](.*?)\s+\(" + str(error_code) + r"\)",
        error_text,
        re.DOTALL,
    )
    message = (
        message_match.group(1).strip()
        if message_match
        else "SQL Server rechazó la operación."
    )
    return error_code, status_code, message


def _request_payload(request):
    try:
        payload = json.loads(request.body or b"{}")
    except (json.JSONDecodeError, UnicodeDecodeError):
        raise ValueError("Request body must contain valid JSON.")
    if not isinstance(payload, dict):
        raise ValueError("Request body must be a JSON object.")
    return payload


def _parse_positive_integer(value, name):
    if isinstance(value, bool):
        raise ValueError("{} must be a positive integer.".format(name))
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        raise ValueError("{} must be a positive integer.".format(name))
    if (
        parsed <= 0
        or parsed > routes_service.MAX_SQL_INT
        or str(parsed) != str(value).strip()
    ):
        raise ValueError("{} must be a positive integer.".format(name))
    return parsed


def _parse_decimal(payload, key):
    value = payload.get(key)
    if isinstance(value, bool):
        raise ValueError("'{}' must be a non-negative amount.".format(key))
    try:
        amount = Decimal(str(value))
    except (InvalidOperation, TypeError, ValueError):
        raise ValueError("'{}' must be a non-negative amount.".format(key))
    if (
        not amount.is_finite()
        or amount < 0
        or amount.as_tuple().exponent < -2
        or amount >= Decimal("10000000000")
    ):
        raise ValueError("'{}' must fit DECIMAL(12, 2).".format(key))
    return amount


def _parse_time(payload):
    value = payload.get("time_lapse")
    parsed = parse_time(value) if isinstance(value, str) else None
    if parsed is None:
        raise ValueError("'time_lapse' must be an ISO time.")
    return parsed


def _parse_boolean(payload, key, default=None):
    value = payload.get(key, default)
    if not isinstance(value, bool):
        raise ValueError("'{}' must be a boolean.".format(key))
    return value


def _parse_google_json(payload):
    value = payload.get("google_json")
    if value is None:
        return {}
    if isinstance(value, str):
        try:
            value = json.loads(value)
        except json.JSONDecodeError:
            raise ValueError("'google_json' must contain valid JSON.")
    if not isinstance(value, (dict, list)):
        raise ValueError("'google_json' must be a JSON object or array.")

    def validate_finite_json(item):
        if isinstance(item, float) and not math.isfinite(item):
            raise ValueError("'google_json' must be a valid JSON value.")
        if isinstance(item, dict):
            for nested_item in item.values():
                validate_finite_json(nested_item)
        elif isinstance(item, list):
            for nested_item in item:
                validate_finite_json(nested_item)

    validate_finite_json(value)
    return value


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Route SQL operation failed")
        return JsonResponse(
            {"error": "Route operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    if status_code >= 500:
        logger.exception("Route SQL operation failed with rule %s", error_code)
    else:
        logger.warning("Route operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class RoutesApiView(View):
    def dispatch(self, request, *args, **kwargs):
        if not request.user.is_authenticated:
            return JsonResponse({"error": "Authentication required"}, status=401)
        if not request.user.is_staff:
            return JsonResponse({"error": "Staff access required"}, status=403)
        return super().dispatch(request, *args, **kwargs)

    def _respond(self, callback, status=200):
        try:
            return JsonResponse(callback(), safe=False, status=status)
        except ValueError as error:
            return JsonResponse({"error": str(error)}, status=400)
        except SqlResultShapeError:
            logger.exception("Route SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Route data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, origin_node=None, destination_node=None):
        if origin_node is None:
            return self._respond(routes_service.list_edges)
        return self._respond(
            lambda: routes_service.get_edge(
                _parse_positive_integer(origin_node, "origin_node"),
                _parse_positive_integer(destination_node, "destination_node"),
            )
        )

    def post(self, request):
        def create_edge():
            payload = _request_payload(request)
            return routes_service.create_edge(
                origin_node=_parse_positive_integer(
                    payload.get("origin_node"),
                    "origin_node",
                ),
                destination_node=_parse_positive_integer(
                    payload.get("destination_node"),
                    "destination_node",
                ),
                range_km=_parse_decimal(payload, "range_km"),
                time_lapse=_parse_time(payload),
                gas_cost=_parse_decimal(payload, "gas_cost"),
                cash_cost=_parse_decimal(payload, "cash_cost"),
                locked_road=_parse_boolean(
                    payload,
                    "locked_road",
                    default=False,
                ),
                google_json=_parse_google_json(payload),
            )

        return self._respond(create_edge, status=201)

    def put(self, request, origin_node, destination_node):
        def update_edge():
            payload = _request_payload(request)
            return routes_service.update_edge(
                old_origin_node=_parse_positive_integer(
                    origin_node,
                    "old_origin_node",
                ),
                old_destination_node=_parse_positive_integer(
                    destination_node,
                    "old_destination_node",
                ),
                origin_node=_parse_positive_integer(
                    payload.get("origin_node"),
                    "origin_node",
                ),
                destination_node=_parse_positive_integer(
                    payload.get("destination_node"),
                    "destination_node",
                ),
                range_km=_parse_decimal(payload, "range_km"),
                time_lapse=_parse_time(payload),
                gas_cost=_parse_decimal(payload, "gas_cost"),
                cash_cost=_parse_decimal(payload, "cash_cost"),
                locked_road=_parse_boolean(payload, "locked_road"),
                google_json=_parse_google_json(payload),
            )

        return self._respond(update_edge)

    def delete(self, request, origin_node, destination_node):
        return self._respond(
            lambda: routes_service.delete_edge(
                _parse_positive_integer(origin_node, "origin_node"),
                _parse_positive_integer(destination_node, "destination_node"),
            )
        )


class RouteKpisApiView(RoutesApiView):
    def get(self, request):
        return self._respond(routes_service.get_edge_kpis)


class ActiveRouteAlertsApiView(RoutesApiView):
    def get(self, request):
        return self._respond(routes_service.list_active_edge_alerts)


class EdgeLockApiView(RoutesApiView):
    def patch(self, request, origin_node, destination_node):
        def toggle_locked():
            payload = _request_payload(request)
            return routes_service.toggle_edge_locked(
                _parse_positive_integer(origin_node, "origin_node"),
                _parse_positive_integer(destination_node, "destination_node"),
                _parse_boolean(payload, "locked_road"),
            )

        return self._respond(toggle_locked)


class OptimalRouteApiView(RoutesApiView):
    def post(self, request):
        def calculate_route():
            payload = _request_payload(request)
            return routes_service.calculate_optimal_route(
                origin_node=_parse_positive_integer(
                    payload.get("origin_node"),
                    "origin_node",
                ),
                destination_node=_parse_positive_integer(
                    payload.get("destination_node"),
                    "destination_node",
                ),
                weight_grams=_parse_positive_integer(
                    payload.get("weight_grams"),
                    "weight_grams",
                ),
            )

        return self._respond(calculate_route)

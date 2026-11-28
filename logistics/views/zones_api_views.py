import json
import logging
import re
from decimal import Decimal, InvalidOperation

from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import zones_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

ZONE_ERROR_STATUSES = {
    54001: 400,
    54002: 404,
    54003: 400,
    54004: 404,
    54005: 404,
    54006: 404,
    54007: 409,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((540\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = ZONE_ERROR_STATUSES.get(error_code)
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
        or parsed > zones_service.MAX_SQL_INT
        or str(parsed) != str(value).strip()
    ):
        raise ValueError("{} must be a positive integer.".format(name))
    return parsed


def _parse_text(payload, key, max_length, required=False):
    value = payload.get(key)
    if value is None and not required:
        return None
    if not isinstance(value, str):
        raise ValueError("'{}' must be text.".format(key))
    value = value.strip()
    if required and not value:
        raise ValueError("'{}' is required.".format(key))
    if len(value) > max_length:
        raise ValueError("'{}' exceeds {} characters.".format(key, max_length))
    return value or None


def _parse_base_fare(value):
    if isinstance(value, bool):
        raise ValueError("'base_fare' must be a valid non-negative amount.")
    try:
        base_fare = Decimal(str(value))
    except (InvalidOperation, TypeError, ValueError):
        raise ValueError("'base_fare' must be a valid non-negative amount.")
    if (
        not base_fare.is_finite()
        or base_fare < 0
        or base_fare.as_tuple().exponent < -2
        or base_fare >= Decimal("10000000000")
    ):
        raise ValueError("'base_fare' must fit DECIMAL(12, 2).")
    return base_fare


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Zone SQL operation failed")
        return JsonResponse(
            {"error": "Zone operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Zone operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class ZonesApiView(View):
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
            logger.exception("Zone SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Zone data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, zone_id=None):
        if zone_id is None:
            return self._respond(zones_service.list_zones)
        return JsonResponse(
            {"error": "Zone detail is included in the zone list"},
            status=404,
        )

    def post(self, request):
        def create_zone():
            payload = _request_payload(request)
            return zones_service.create_zone(
                zone_name=_parse_text(
                    payload,
                    "zone_name",
                    100,
                    required=True,
                ),
                coverage_type_id=_parse_positive_integer(
                    payload.get("coverage_type_id"),
                    "coverage_type_id",
                ),
                description=_parse_text(
                    payload,
                    "description",
                    200,
                    required=True,
                ),
                base_fare=_parse_base_fare(payload.get("base_fare")),
                latitude=_parse_text(payload, "latitude", 50),
                longitude=_parse_text(payload, "longitude", 50),
            )

        return self._respond(create_zone, status=201)

    def put(self, request, zone_id):
        def update_zone():
            payload = _request_payload(request)
            return zones_service.update_zone(
                zone_id=_parse_positive_integer(zone_id, "zone_id"),
                zone_name=_parse_text(
                    payload,
                    "zone_name",
                    100,
                    required=True,
                ),
                coverage_type_id=_parse_positive_integer(
                    payload.get("coverage_type_id"),
                    "coverage_type_id",
                ),
                description=_parse_text(
                    payload,
                    "description",
                    200,
                    required=True,
                ),
                base_fare=_parse_base_fare(payload.get("base_fare")),
                latitude=_parse_text(payload, "latitude", 50),
                longitude=_parse_text(payload, "longitude", 50),
            )

        return self._respond(update_zone)

    def delete(self, request, zone_id):
        return self._respond(
            lambda: zones_service.delete_zone(
                _parse_positive_integer(zone_id, "zone_id")
            )
        )


class ZoneKpisApiView(ZonesApiView):
    def get(self, request):
        return self._respond(zones_service.get_zone_kpis)


class ZoneCoverageTypesApiView(ZonesApiView):
    def get(self, request):
        return self._respond(zones_service.list_coverage_types)

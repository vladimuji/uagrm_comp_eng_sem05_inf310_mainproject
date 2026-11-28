import json
import logging
import re

from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import cars_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

CAR_ERROR_STATUSES = {
    53002: 404,
    53003: 400,
    53004: 409,
    53005: 404,
    53006: 404,
    53007: 409,
    53008: 409,
    53009: 400,
    53010: 404,
    53011: 409,
    53012: 400,
    53013: 404,
    53014: 409,
    53015: 404,
    53016: 409,
    53017: 409,
    53018: 404,
    53019: 409,
    53020: 409,
    53021: 404,
    53022: 409,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((530\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = CAR_ERROR_STATUSES.get(error_code)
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
        or parsed > cars_service.MAX_SQL_INT
        or str(parsed) != str(value).strip()
    ):
        raise ValueError("{} must be a positive integer.".format(name))
    return parsed


def _parse_optional_positive_integer(value, name):
    if value in (None, ""):
        return None
    return _parse_positive_integer(value, name)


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
    return value


def _parse_maintenance(payload, default=None):
    value = payload.get("in_maintenance", default)
    if not isinstance(value, bool):
        raise ValueError("'in_maintenance' must be a boolean.")
    return value


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Vehicle SQL operation failed")
        return JsonResponse(
            {"error": "Vehicle operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Vehicle operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class CarsApiView(View):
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
            logger.exception("Vehicle SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Vehicle data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, plate=None):
        if plate is None:
            return self._respond(cars_service.list_cars)
        return self._respond(lambda: cars_service.get_car(plate))

    def post(self, request):
        def create_car():
            payload = _request_payload(request)
            return cars_service.create_car(
                plate=_parse_text(payload, "plate", 20, required=True),
                brand=_parse_text(payload, "brand", 50, required=True),
                model=_parse_text(payload, "model", 50, required=True),
                color=_parse_text(payload, "color", 30, required=True),
                capacity=_parse_text(payload, "capacity", 30, required=True),
                car_owner_id=_parse_positive_integer(
                    payload.get("car_owner_id"),
                    "car_owner_id",
                ),
                driver_id=_parse_optional_positive_integer(
                    payload.get("driver_id"),
                    "driver_id",
                ),
                in_maintenance=_parse_maintenance(payload, default=False),
            )

        return self._respond(create_car, status=201)

    def put(self, request, plate):
        def update_car():
            payload = _request_payload(request)
            return cars_service.update_car(
                plate=plate,
                brand=_parse_text(payload, "brand", 50, required=True),
                model=_parse_text(payload, "model", 50, required=True),
                color=_parse_text(payload, "color", 30, required=True),
                capacity=_parse_text(payload, "capacity", 30, required=True),
                in_maintenance=_parse_maintenance(payload),
            )

        return self._respond(update_car)

    def delete(self, request, plate):
        return self._respond(lambda: cars_service.delete_car(plate))


class CarKpisApiView(CarsApiView):
    def get(self, request):
        return self._respond(cars_service.get_car_kpis)


class CarOwnerOptionsApiView(CarsApiView):
    def get(self, request):
        return self._respond(cars_service.list_car_owner_options)


class CarDriverAssignmentApiView(CarsApiView):
    def post(self, request, plate):
        def assign_driver():
            payload = _request_payload(request)
            driver_id = _parse_positive_integer(
                payload.get("driver_id"),
                "driver_id",
            )
            return cars_service.assign_car_driver(plate, driver_id)

        return self._respond(assign_driver)


class CarDriverUnassignmentApiView(CarsApiView):
    def post(self, request, plate):
        return self._respond(lambda: cars_service.unassign_car_driver(plate))

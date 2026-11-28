import json
import logging
import re

from django.core.exceptions import ValidationError
from django.core.validators import validate_email
from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import drivers_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

DRIVER_ERROR_STATUSES = {
    52019: 404,
    52020: 400,
    52021: 409,
    52022: 409,
    52023: 409,
    52024: 404,
    52025: 409,
    52026: 404,
    52027: 409,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((520\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = DRIVER_ERROR_STATUSES.get(error_code)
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


def _parse_driver_id(value):
    if isinstance(value, bool):
        raise ValueError("driver_id must be a positive integer.")
    try:
        driver_id = int(value)
    except (TypeError, ValueError):
        raise ValueError("driver_id must be a positive integer.")
    if (
        driver_id <= 0
        or driver_id > drivers_service.MAX_SQL_INT
        or str(driver_id) != str(value).strip()
    ):
        raise ValueError("driver_id must be a positive integer.")
    return driver_id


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


def _parse_email(payload):
    email = _parse_text(payload, "email", 254)
    if email:
        try:
            validate_email(email)
        except ValidationError:
            raise ValueError("'email' must be a valid email address.")
    return email


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Driver SQL operation failed")
        return JsonResponse(
            {"error": "Driver operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Driver operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class DriversApiView(View):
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
            logger.exception("Driver SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Driver data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, driver_id=None):
        if driver_id is None:
            return self._respond(drivers_service.list_drivers)
        return self._respond(
            lambda: drivers_service.get_driver(_parse_driver_id(driver_id))
        )

    def post(self, request):
        def create_driver():
            payload = _request_payload(request)
            return drivers_service.create_driver(
                first_name=_parse_text(
                    payload,
                    "first_name",
                    150,
                    required=True,
                ),
                last_name=_parse_text(payload, "last_name", 150) or "",
                ci=_parse_text(payload, "ci", 20, required=True),
                email=_parse_email(payload),
                license=_parse_text(
                    payload,
                    "license",
                    50,
                    required=True,
                ),
                primary_mobile=_parse_text(
                    payload,
                    "primary_mobile",
                    20,
                    required=True,
                ),
                address=_parse_text(
                    payload,
                    "address",
                    200,
                    required=True,
                ),
                car_plate=_parse_text(payload, "car_plate", 20),
            )

        return self._respond(create_driver, status=201)

    def put(self, request, driver_id):
        def update_driver():
            payload = _request_payload(request)
            return drivers_service.update_driver(
                driver_id=_parse_driver_id(driver_id),
                first_name=_parse_text(
                    payload,
                    "first_name",
                    150,
                    required=True,
                ),
                last_name=_parse_text(payload, "last_name", 150) or "",
                ci=_parse_text(payload, "ci", 20, required=True),
                email=_parse_email(payload),
                license=_parse_text(
                    payload,
                    "license",
                    50,
                    required=True,
                ),
            )

        return self._respond(update_driver)

    def delete(self, request, driver_id):
        return self._respond(
            lambda: drivers_service.delete_driver(
                _parse_driver_id(driver_id)
            )
        )


class DriverKpisApiView(DriversApiView):
    def get(self, request):
        return self._respond(drivers_service.get_driver_kpis)


class UnassignedCarsApiView(DriversApiView):
    def get(self, request):
        return self._respond(drivers_service.list_unassigned_cars)

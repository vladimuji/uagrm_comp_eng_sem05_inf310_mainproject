import json
import logging
import re

from django.core.exceptions import ValidationError
from django.core.validators import validate_email
from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import car_owners_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

CAR_OWNER_ERROR_STATUSES = {
    52028: 404,
    52029: 400,
    52030: 409,
    52031: 409,
    52032: 404,
    52033: 409,
    52034: 409,
    52035: 404,
    52036: 409,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((520\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = CAR_OWNER_ERROR_STATUSES.get(error_code)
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


def _parse_car_owner_id(value):
    if isinstance(value, bool):
        raise ValueError("car_owner_id must be a positive integer.")
    try:
        car_owner_id = int(value)
    except (TypeError, ValueError):
        raise ValueError("car_owner_id must be a positive integer.")
    if (
        car_owner_id <= 0
        or car_owner_id > car_owners_service.MAX_SQL_INT
        or str(car_owner_id) != str(value).strip()
    ):
        raise ValueError("car_owner_id must be a positive integer.")
    return car_owner_id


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
        logger.exception("Car-owner SQL operation failed")
        return JsonResponse(
            {"error": "Car-owner operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Car-owner operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class CarOwnersApiView(View):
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
            logger.exception("Car-owner SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Car-owner data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, car_owner_id=None):
        if car_owner_id is None:
            return self._respond(car_owners_service.list_car_owners)
        return self._respond(
            lambda: car_owners_service.get_car_owner(
                _parse_car_owner_id(car_owner_id)
            )
        )

    def post(self, request):
        def create_car_owner():
            payload = _request_payload(request)
            return car_owners_service.create_car_owner(
                first_name=_parse_text(
                    payload,
                    "first_name",
                    150,
                    required=True,
                ),
                last_name=_parse_text(payload, "last_name", 150) or "",
                ci=_parse_text(payload, "ci", 20, required=True),
                crpva=_parse_text(payload, "crpva", 50, required=True),
                email=_parse_email(payload),
                primary_mobile=_parse_text(
                    payload,
                    "primary_mobile",
                    20,
                    required=True,
                ),
                secondary_mobile=_parse_text(
                    payload,
                    "secondary_mobile",
                    20,
                ),
                address=_parse_text(
                    payload,
                    "address",
                    200,
                    required=True,
                ),
            )

        return self._respond(create_car_owner, status=201)

    def put(self, request, car_owner_id):
        def update_car_owner():
            payload = _request_payload(request)
            return car_owners_service.update_car_owner(
                car_owner_id=_parse_car_owner_id(car_owner_id),
                first_name=_parse_text(
                    payload,
                    "first_name",
                    150,
                    required=True,
                ),
                last_name=_parse_text(payload, "last_name", 150) or "",
                ci=_parse_text(payload, "ci", 20, required=True),
                crpva=_parse_text(payload, "crpva", 50, required=True),
                email=_parse_email(payload),
            )

        return self._respond(update_car_owner)

    def delete(self, request, car_owner_id):
        return self._respond(
            lambda: car_owners_service.delete_car_owner(
                _parse_car_owner_id(car_owner_id)
            )
        )


class CarOwnerKpisApiView(CarOwnersApiView):
    def get(self, request):
        return self._respond(car_owners_service.get_car_owner_kpis)

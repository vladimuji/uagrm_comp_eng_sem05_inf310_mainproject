import json
import logging
import re

from django.contrib.auth import get_user_model
from django.contrib.auth.hashers import make_password
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError
from django.core.validators import validate_email
from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import staff_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

STAFF_ERROR_STATUSES = {
    52037: 400,
    52038: 400,
    52039: 400,
    52040: 404,
    52041: 409,
    52042: 409,
    52043: 404,
    52044: 409,
    52045: 409,
    52046: 400,
    52047: 404,
    52048: 404,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((520\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = STAFF_ERROR_STATUSES.get(error_code)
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


def _parse_staff_id(value):
    if isinstance(value, bool):
        raise ValueError("staff_id must be a positive integer.")
    try:
        staff_id = int(value)
    except (TypeError, ValueError):
        raise ValueError("staff_id must be a positive integer.")
    if (
        staff_id <= 0
        or staff_id > staff_service.MAX_SQL_INT
        or str(staff_id) != str(value).strip()
    ):
        raise ValueError("staff_id must be a positive integer.")
    return staff_id


def _parse_node_id(payload):
    value = payload.get("node_id")
    if value in (None, ""):
        return None
    if isinstance(value, bool):
        raise ValueError("'node_id' must be a positive integer.")
    try:
        node_id = int(value)
    except (TypeError, ValueError):
        raise ValueError("'node_id' must be a positive integer.")
    if (
        node_id <= 0
        or node_id > staff_service.MAX_SQL_INT
        or str(node_id) != str(value).strip()
    ):
        raise ValueError("'node_id' must be a positive integer.")
    return node_id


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
    email = _parse_text(payload, "email", 254, required=True)
    try:
        validate_email(email)
    except ValidationError:
        raise ValueError("'email' must be a valid email address.")
    return email


def _parse_is_admin(payload):
    value = payload.get("is_admin")
    if not isinstance(value, bool):
        raise ValueError("'is_admin' must be a boolean.")
    return value


def _parse_role_assignment(payload):
    is_admin = _parse_is_admin(payload)
    node_id = _parse_node_id(payload)
    if (is_admin and node_id is not None) or (not is_admin and node_id is None):
        raise ValueError(
            "General administrators cannot have a node; regional staff require one."
        )
    return is_admin, node_id


def _parse_password(payload, email, first_name, last_name):
    password = _parse_text(payload, "password", 1024, required=True)
    user = get_user_model()(
        username=email,
        email=email,
        first_name=first_name,
        last_name=last_name,
    )
    try:
        validate_password(password, user=user)
    except ValidationError as error:
        raise ValueError(" ".join(error.messages))
    password_hash = make_password(password)
    if len(password_hash) > 128:
        raise ValueError("Generated password hash exceeds SQL Server limit.")
    return password_hash


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Staff SQL operation failed")
        return JsonResponse(
            {"error": "Staff operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Staff operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class StaffApiView(View):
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
            logger.exception("Staff SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Staff data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, staff_id=None):
        if staff_id is not None:
            return JsonResponse(
                {"error": "Staff detail is not provided by the SQL contract"},
                status=404,
            )
        return self._respond(staff_service.list_staff)

    def post(self, request):
        def create_staff():
            payload = _request_payload(request)
            first_name = _parse_text(
                payload,
                "first_name",
                150,
                required=True,
            )
            last_name = _parse_text(payload, "last_name", 150) or ""
            email = _parse_email(payload)
            is_admin, node_id = _parse_role_assignment(payload)
            return staff_service.create_staff(
                first_name=first_name,
                last_name=last_name,
                ci=_parse_text(payload, "ci", 20, required=True),
                email=email,
                password_hash=_parse_password(
                    payload,
                    email,
                    first_name,
                    last_name,
                ),
                is_admin=is_admin,
                node_id=node_id,
                primary_mobile=_parse_text(
                    payload,
                    "primary_mobile",
                    20,
                    required=True,
                ),
                address=_parse_text(payload, "address", 200),
            )

        return self._respond(create_staff, status=201)

    def put(self, request, staff_id):
        def update_staff():
            payload = _request_payload(request)
            is_admin, node_id = _parse_role_assignment(payload)
            return staff_service.update_staff(
                staff_id=_parse_staff_id(staff_id),
                first_name=_parse_text(
                    payload,
                    "first_name",
                    150,
                    required=True,
                ),
                last_name=_parse_text(payload, "last_name", 150) or "",
                ci=_parse_text(payload, "ci", 20, required=True),
                email=_parse_email(payload),
                is_admin=is_admin,
                node_id=node_id,
            )

        return self._respond(update_staff)

    def delete(self, request, staff_id):
        return self._respond(
            lambda: staff_service.delete_staff(_parse_staff_id(staff_id))
        )


class StaffKpisApiView(StaffApiView):
    def get(self, request):
        return self._respond(staff_service.get_staff_kpis)


class StaffNodesApiView(StaffApiView):
    def get(self, request):
        return self._respond(staff_service.list_staff_nodes)

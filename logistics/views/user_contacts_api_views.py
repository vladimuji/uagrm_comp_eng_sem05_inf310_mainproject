import json
import logging
import re

from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import user_contacts_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

CONTACT_ERROR_STATUSES = {
    52001: 400,
    52002: 404,
    52003: 409,
    52004: 404,
    52005: 400,
    52006: 404,
    52007: 409,
    52008: 404,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((520\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = CONTACT_ERROR_STATUSES.get(error_code)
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


def _parse_contact(payload, key, max_length):
    value = payload.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError("'{}' is required.".format(key))
    value = value.strip()
    if len(value) > max_length:
        raise ValueError("'{}' exceeds {} characters.".format(key, max_length))
    return value


def _parse_is_primary(payload):
    value = payload.get("is_primary", False)
    if not isinstance(value, bool):
        raise ValueError("'is_primary' must be a boolean.")
    return value


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("User contact SQL operation failed")
        return JsonResponse(
            {"error": "User contact operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("User contact operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class UserContactsApiView(View):
    contact_key = None
    contact_max_length = None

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
            logger.exception("User contact SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "User contact data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, user_id):
        return self._respond(lambda: self.get_contacts(user_id))

    def post(self, request, user_id):
        def create_contact():
            payload = _request_payload(request)
            contact = _parse_contact(
                payload,
                self.contact_key,
                self.contact_max_length,
            )
            return self.add_contact(
                user_id,
                contact,
                _parse_is_primary(payload),
            )

        return self._respond(create_contact, status=201)

    def delete(self, request, user_id):
        def remove_contact():
            payload = _request_payload(request)
            contact = _parse_contact(
                payload,
                self.contact_key,
                self.contact_max_length,
            )
            return self.delete_contact(user_id, contact)

        return self._respond(remove_contact)


class UserMobilesApiView(UserContactsApiView):
    contact_key = "mobile"
    contact_max_length = 20

    def get_contacts(self, user_id):
        return user_contacts_service.get_user_mobiles(user_id)

    def add_contact(self, user_id, contact, is_primary):
        return user_contacts_service.add_user_mobile(
            user_id,
            contact,
            is_primary,
        )

    def delete_contact(self, user_id, contact):
        return user_contacts_service.delete_user_mobile(user_id, contact)


class UserAddressesApiView(UserContactsApiView):
    contact_key = "address"
    contact_max_length = 200

    def get_contacts(self, user_id):
        return user_contacts_service.get_user_addresses(user_id)

    def add_contact(self, user_id, contact, is_primary):
        return user_contacts_service.add_user_address(
            user_id,
            contact,
            is_primary,
        )

    def delete_contact(self, user_id, contact):
        return user_contacts_service.delete_user_address(user_id, contact)

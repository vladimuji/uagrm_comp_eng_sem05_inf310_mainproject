import json
import logging
import re

from django.db import DatabaseError
from django.http import JsonResponse
from django.views import View

from logistics.services import nodes_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

NODE_ERROR_STATUSES = {
    54008: 400,
    54009: 404,
    54010: 400,
    54011: 404,
    54012: 400,
    54013: 409,
}


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((540\d{2})\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = NODE_ERROR_STATUSES.get(error_code)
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


def _parse_node_id(value):
    if isinstance(value, bool):
        raise ValueError("node_id must be a positive integer.")
    try:
        node_id = int(value)
    except (TypeError, ValueError):
        raise ValueError("node_id must be a positive integer.")
    if (
        node_id <= 0
        or node_id > nodes_service.MAX_SQL_INT
        or str(node_id) != str(value).strip()
    ):
        raise ValueError("node_id must be a positive integer.")
    return node_id


def _parse_text(payload, key, max_length):
    value = payload.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError("'{}' is required.".format(key))
    value = value.strip()
    if len(value) > max_length:
        raise ValueError("'{}' exceeds {} characters.".format(key, max_length))
    return value


def _parse_coordinate(payload, key, minimum, maximum):
    value = payload.get(key)
    if isinstance(value, bool):
        raise ValueError("'{}' must be a valid coordinate.".format(key))
    try:
        coordinate = float(value)
    except (TypeError, ValueError):
        raise ValueError("'{}' must be a valid coordinate.".format(key))
    if not minimum <= coordinate <= maximum:
        raise ValueError("'{}' is outside the valid coordinate range.".format(key))
    return coordinate


def _parse_listed(payload, default=None):
    value = payload.get("listed", default)
    if not isinstance(value, bool):
        raise ValueError("'listed' must be a boolean.")
    return value


def _database_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Node SQL operation failed")
        return JsonResponse(
            {"error": "Node operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Node operation rejected by SQL rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


class NodesApiView(View):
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
        except nodes_service.NodeNotFoundError as error:
            return JsonResponse({"error": str(error)}, status=404)
        except SqlResultShapeError:
            logger.exception("Node SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Node data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _database_error_response(error)

    def get(self, request, node_id=None):
        if node_id is None:
            return self._respond(nodes_service.list_nodes)

        def find_node():
            node = nodes_service.get_node(_parse_node_id(node_id))
            if node is None:
                raise nodes_service.NodeNotFoundError(
                    "No active node was found."
                )
            return node

        return self._respond(find_node)

    def post(self, request):
        def create_node():
            payload = _request_payload(request)
            return nodes_service.create_node(
                city_name=_parse_text(payload, "city_name", 50),
                state=_parse_text(payload, "state", 100),
                latitude=_parse_coordinate(payload, "latitude", -90, 90),
                longitude=_parse_coordinate(payload, "longitude", -180, 180),
                listed=_parse_listed(payload, default=False),
            )

        return self._respond(create_node, status=201)

    def put(self, request, node_id):
        def update_node():
            payload = _request_payload(request)
            return nodes_service.update_node(
                node_id=_parse_node_id(node_id),
                city_name=_parse_text(payload, "city_name", 50),
                state=_parse_text(payload, "state", 100),
                latitude=_parse_coordinate(payload, "latitude", -90, 90),
                longitude=_parse_coordinate(payload, "longitude", -180, 180),
            )

        return self._respond(update_node)

    def delete(self, request, node_id):
        return self._respond(
            lambda: nodes_service.delete_node(_parse_node_id(node_id))
        )


class ListedNodesApiView(NodesApiView):
    def get(self, request):
        return self._respond(nodes_service.list_listed_nodes)


class NodeKpisApiView(NodesApiView):
    def get(self, request):
        return self._respond(nodes_service.get_node_kpis)


class NodeListedApiView(NodesApiView):
    def patch(self, request, node_id):
        def toggle_listed():
            payload = _request_payload(request)
            listed = _parse_listed(payload)
            return nodes_service.toggle_node_listed(
                _parse_node_id(node_id),
                listed,
            )

        return self._respond(toggle_listed)

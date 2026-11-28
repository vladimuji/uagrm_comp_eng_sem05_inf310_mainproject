from types import SimpleNamespace
from unittest.mock import call, MagicMock, Mock, patch

from django.http import HttpResponse
from django.test import RequestFactory, SimpleTestCase

from logistics.middleware import (
    DatabaseAuditContextMiddleware,
    _SESSION_CONTEXT_SQL,
)


class DatabaseAuditContextMiddlewareTests(SimpleTestCase):
    def setUp(self):
        self.request_factory = RequestFactory()

    @patch("logistics.middleware.connection")
    def test_authenticated_request_sets_and_clears_context(self, db_connection):
        db_connection.vendor = "microsoft"
        cursor = MagicMock()
        cursor_context = MagicMock()
        cursor_context.__enter__.return_value = cursor
        db_connection.cursor.return_value = cursor_context

        request = self.request_factory.post(
            "/api/example/",
            REMOTE_ADDR="192.0.2.10",
            HTTP_X_FORWARDED_FOR="198.51.100.55",
        )
        request.user = SimpleNamespace(
            is_authenticated=True,
            username="staff-user",
            pk=42,
        )
        get_response = Mock(return_value=HttpResponse(status=204))

        response = DatabaseAuditContextMiddleware(get_response)(request)

        self.assertEqual(response.status_code, 204)
        self.assertEqual(cursor.execute.call_args_list, [
            call(_SESSION_CONTEXT_SQL, [
                "staff-user",
                42,
                "192.0.2.10",
            ]),
            call(_SESSION_CONTEXT_SQL, [None, None, None]),
        ])
        get_response.assert_called_once_with(request)

    @patch("logistics.middleware.connection")
    def test_context_is_cleared_when_view_raises(self, db_connection):
        db_connection.vendor = "microsoft"
        cursor = MagicMock()
        cursor_context = MagicMock()
        cursor_context.__enter__.return_value = cursor
        db_connection.cursor.return_value = cursor_context

        request = self.request_factory.post("/api/example/")
        request.user = SimpleNamespace(
            is_authenticated=True,
            username="staff-user",
            pk=42,
        )
        get_response = Mock(side_effect=RuntimeError("view failed"))

        with self.assertRaisesRegex(RuntimeError, "view failed"):
            DatabaseAuditContextMiddleware(get_response)(request)

        self.assertEqual(cursor.execute.call_count, 2)
        self.assertEqual(
            cursor.execute.call_args_list[-1],
            call(_SESSION_CONTEXT_SQL, [None, None, None]),
        )

    @patch("logistics.middleware.connection")
    def test_non_sql_server_requests_do_not_set_session_context(
        self,
        db_connection,
    ):
        db_connection.vendor = "sqlite"
        get_response = Mock(return_value=HttpResponse(status=200))
        request = self.request_factory.get("/dashboard/")
        request.user = SimpleNamespace(
            is_authenticated=True,
            username="staff-user",
            pk=42,
        )

        response = DatabaseAuditContextMiddleware(get_response)(request)

        self.assertEqual(response.status_code, 200)
        db_connection.cursor.assert_not_called()
        get_response.assert_called_once_with(request)

    @patch("logistics.middleware.connection")
    def test_anonymous_requests_do_not_set_session_context(self, db_connection):
        db_connection.vendor = "microsoft"
        get_response = Mock(return_value=HttpResponse(status=200))
        request = self.request_factory.post("/login/")
        request.user = SimpleNamespace(is_authenticated=False)

        response = DatabaseAuditContextMiddleware(get_response)(request)

        self.assertEqual(response.status_code, 200)
        db_connection.cursor.assert_not_called()

    @patch("logistics.middleware.connection")
    def test_failed_cleanup_closes_connection_and_surfaces_error(
        self,
        db_connection,
    ):
        db_connection.vendor = "microsoft"
        cursor = MagicMock()
        cursor.execute.side_effect = [None, RuntimeError("cleanup failed")]
        cursor_context = MagicMock()
        cursor_context.__enter__.return_value = cursor
        db_connection.cursor.return_value = cursor_context

        request = self.request_factory.get("/dashboard/")
        request.user = SimpleNamespace(
            is_authenticated=True,
            username="staff-user",
            pk=42,
        )

        with self.assertRaisesRegex(RuntimeError, "cleanup failed"):
            DatabaseAuditContextMiddleware(
                Mock(return_value=HttpResponse(status=200))
            )(request)

        db_connection.close.assert_called_once_with()

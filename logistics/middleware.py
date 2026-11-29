from django.db import connection


_SESSION_CONTEXT_SQL = (
    "EXEC sys.sp_set_session_context @key=N'actor_name', @value=%s; "
    "EXEC sys.sp_set_session_context @key=N'actor_id', @value=%s; "
    "EXEC sys.sp_set_session_context @key=N'ip_address', @value=%s"
)


class DatabaseAuditContextMiddleware:
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        user = getattr(request, "user", None)
        if (
            connection.vendor != "microsoft"
            or user is None
            or not user.is_authenticated
        ):
            return self.get_response(request)

        context_values = [
            user.username,
            user.pk,
            request.META.get("REMOTE_ADDR"),
        ]
        try:
            with connection.cursor() as cursor:
                cursor.execute(_SESSION_CONTEXT_SQL, context_values)
            return self.get_response(request)
        finally:
            try:
                with connection.cursor() as cursor:
                    cursor.execute(
                        _SESSION_CONTEXT_SQL,
                        [None, None, None],
                    )
            except Exception:
                connection.close()
                raise

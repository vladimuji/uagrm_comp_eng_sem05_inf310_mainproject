import csv
import io
import json
import logging
import re
from datetime import date, datetime
from decimal import Decimal
from html import escape

from django.core.serializers.json import DjangoJSONEncoder
from django.db import DatabaseError
from django.http import HttpResponse, JsonResponse
from django.utils.dateparse import parse_date
from django.views import View
from openpyxl import Workbook
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import LongTable, Paragraph, SimpleDocTemplate, Spacer
from reportlab.platypus import TableStyle

from logistics.services import audit_log_service
from logistics.services.sql_result_service import SqlResultShapeError

logger = logging.getLogger(__name__)

AUDIT_ERROR_STATUSES = {
    57001: 400,
    57002: 400,
    57003: 400,
    57004: 400,
    57005: 404,
    57006: 400,
}

AUDIT_EXPORT_FORMATS = {
    "csv": ("text/csv; charset=utf-8", "audit-log.csv"),
    "xlsx": (
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        "audit-log.xlsx",
    ),
    "json": ("application/json; charset=utf-8", "audit-log.json"),
    "pdf": ("application/pdf", "audit-log.pdf"),
}

AUDIT_EXPORT_LABELS = {
    "id": "ID",
    "changed_at": "Fecha UTC",
    "event_type": "Tipo",
    "action_name": "Acción",
    "operation": "Operación",
    "table_name": "Tabla",
    "row_id": "ID de fila",
    "actor_name": "Actor",
    "actor_id": "ID de actor",
    "ip_address": "IP",
    "result_status": "Resultado",
    "is_critical": "Crítico",
    "context_json": "Contexto JSON",
    "trigger_chain": "Cadena de triggers",
    "old_values": "Valores anteriores",
    "new_values": "Valores nuevos",
}

EXCEL_MAX_CELL_CHARACTERS = 32767
EXCEL_MAX_DATA_ROWS = 1048575


def _parse_sql_business_error(error):
    error_text = " ".join(str(argument) for argument in error.args)
    match = re.search(r"\((5700[1-6])\)", error_text)
    if match is None:
        return None

    error_code = int(match.group(1))
    status_code = AUDIT_ERROR_STATUSES.get(error_code)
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
        else "SQL Server rechazó la operación de auditoría."
    )
    return error_code, status_code, message


def _business_error_response(error):
    business_error = _parse_sql_business_error(error)
    if business_error is None:
        logger.exception("Audit-log SQL operation failed")
        return JsonResponse(
            {"error": "Audit-log operation could not be completed"},
            status=500,
        )

    error_code, status_code, message = business_error
    logger.warning("Audit-log SQL operation rejected by rule %s", error_code)
    return JsonResponse(
        {"error": message, "code": error_code},
        status=status_code,
    )


def _parse_query_date(request, parameter_name):
    value = request.GET.get(parameter_name)
    if value in (None, ""):
        return None
    parsed = parse_date(value)
    if parsed is None:
        raise ValueError(
            "'{}' must be an ISO date.".format(parameter_name)
        )
    return parsed


def _parse_query_integer(request, parameter_name, default, maximum):
    value = request.GET.get(parameter_name)
    if value in (None, ""):
        return default
    try:
        parsed = int(value)
    except (TypeError, ValueError):
        raise ValueError(
            "'{}' must be an integer.".format(parameter_name)
        )
    if (
        isinstance(value, bool)
        or parsed < 1
        or parsed > maximum
        or str(parsed) != value.strip()
    ):
        raise ValueError(
            "'{}' is outside the allowed range.".format(parameter_name)
        )
    return parsed


def _audit_filters(request):
    return {
        "from_date": _parse_query_date(request, "from_date"),
        "to_date": _parse_query_date(request, "to_date"),
        "event_type": request.GET.get("event_type"),
        "actor_name": request.GET.get("actor_name"),
    }


def _format_value(value):
    if value is None:
        return ""
    if isinstance(value, datetime):
        return value.isoformat(sep=" ")
    if isinstance(value, date):
        return value.isoformat()
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (dict, list)):
        return json.dumps(value, ensure_ascii=False, cls=DjangoJSONEncoder)
    return str(value)


def _spreadsheet_safe_value(value):
    if isinstance(value, str):
        if value.lstrip().startswith(("=", "+", "-", "@")):
            return "'" + value
        return value
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, (dict, list)):
        value = json.dumps(value, ensure_ascii=False, cls=DjangoJSONEncoder)
        if value.lstrip().startswith(("=", "+", "-", "@")):
            return "'" + value
        return value
    return value


def _attachment(content, export_format):
    content_type, filename = AUDIT_EXPORT_FORMATS[export_format]
    response = HttpResponse(content, content_type=content_type)
    response["Content-Disposition"] = (
        'attachment; filename="{}"'.format(filename)
    )
    return response


def _export_csv(rows):
    buffer = io.StringIO(newline="")
    writer = csv.writer(buffer)
    columns = audit_log_service.AUDIT_EXPORT_COLUMNS
    writer.writerow([AUDIT_EXPORT_LABELS[column] for column in columns])
    for row in rows:
        writer.writerow([
            _spreadsheet_safe_value(_format_value(row.get(column)))
            for column in columns
        ])
    return _attachment(buffer.getvalue().encode("utf-8-sig"), "csv")


def _export_xlsx(rows):
    if len(rows) > EXCEL_MAX_DATA_ROWS:
        raise ValueError(
            "Excel supports at most {} audit events per worksheet; "
            "use CSV or JSON.".format(EXCEL_MAX_DATA_ROWS)
        )

    workbook = Workbook(write_only=True)
    worksheet = workbook.create_sheet("Audit Log")
    columns = audit_log_service.AUDIT_EXPORT_COLUMNS
    worksheet.append([AUDIT_EXPORT_LABELS[column] for column in columns])
    for row in rows:
        values = []
        for column in columns:
            value = _spreadsheet_safe_value(row.get(column))
            if isinstance(value, str) and len(value) > EXCEL_MAX_CELL_CHARACTERS:
                raise ValueError(
                    "Excel cells support at most {} characters; "
                    "use CSV or JSON for this export.".format(
                        EXCEL_MAX_CELL_CHARACTERS
                    )
                )
            values.append(value)
        worksheet.append(values)

    output = io.BytesIO()
    workbook.save(output)
    return _attachment(output.getvalue(), "xlsx")


def _pdf_paragraph_text(value):
    text = _format_value(value)
    text = "".join(
        character
        for character in text
        if character in "\t\n\r" or ord(character) >= 32
    )
    return escape(text).replace("\n", "<br/>").replace("\t", "&nbsp;&nbsp;")


def _export_pdf(rows):
    output = io.BytesIO()
    document = SimpleDocTemplate(
        output,
        pagesize=landscape(A4),
        rightMargin=10 * mm,
        leftMargin=10 * mm,
        topMargin=12 * mm,
        bottomMargin=12 * mm,
        title="Log de Auditoría",
    )
    styles = getSampleStyleSheet()
    value_style = ParagraphStyle(
        "AuditValue",
        parent=styles["BodyText"],
        fontSize=7,
        leading=9,
        splitLongWords=True,
    )
    story = [
        Paragraph("Log de Auditoría", styles["Title"]),
        Paragraph(
            "Eventos exportados: {}".format(len(rows)),
            styles["Normal"],
        ),
        Spacer(1, 6 * mm),
    ]

    for row in rows:
        heading = "Evento #{} — {}".format(
            _format_value(row.get("id")),
            _format_value(row.get("action_name")),
        )
        story.append(Paragraph(_pdf_paragraph_text(heading), styles["Heading3"]))
        table_data = [[
            Paragraph("<b>Campo</b>", value_style),
            Paragraph("<b>Valor</b>", value_style),
        ]]
        for column in audit_log_service.AUDIT_EXPORT_COLUMNS:
            table_data.append([
                Paragraph(
                    _pdf_paragraph_text(AUDIT_EXPORT_LABELS[column]),
                    value_style,
                ),
                Paragraph(
                    _pdf_paragraph_text(row.get(column)),
                    value_style,
                ),
            ])
        table = LongTable(
            table_data,
            colWidths=[38 * mm, 239 * mm],
            repeatRows=1,
        )
        table.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#e9ecef")),
            ("GRID", (0, 0), (-1, -1), 0.25, colors.HexColor("#adb5bd")),
            ("VALIGN", (0, 0), (-1, -1), "TOP"),
            ("LEFTPADDING", (0, 0), (-1, -1), 4),
            ("RIGHTPADDING", (0, 0), (-1, -1), 4),
            ("TOPPADDING", (0, 0), (-1, -1), 3),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
        ]))
        story.extend([table, Spacer(1, 5 * mm)])

    document.build(story)
    return _attachment(output.getvalue(), "pdf")


def _build_export(rows, export_format):
    if export_format == "csv":
        return _export_csv(rows)
    if export_format == "xlsx":
        return _export_xlsx(rows)
    if export_format == "json":
        content = json.dumps(
            rows,
            ensure_ascii=False,
            cls=DjangoJSONEncoder,
        ).encode("utf-8")
        return _attachment(content, "json")
    if export_format == "pdf":
        return _export_pdf(rows)
    raise ValueError("format must be csv, xlsx, json, or pdf.")


class AuditLogApiView(View):
    def dispatch(self, request, *args, **kwargs):
        if not request.user.is_authenticated:
            return JsonResponse({"error": "Authentication required"}, status=401)
        if not request.user.is_staff:
            return JsonResponse({"error": "Staff permission required"}, status=403)
        return super().dispatch(request, *args, **kwargs)

    def _execute(self, callback):
        try:
            return callback()
        except ValueError as error:
            return JsonResponse({"error": str(error)}, status=400)
        except SqlResultShapeError:
            logger.exception("Audit-log SQL result had an unexpected shape")
            return JsonResponse(
                {"error": "Audit-log data could not be loaded"},
                status=500,
            )
        except DatabaseError as error:
            return _business_error_response(error)

    def _respond(self, callback):
        result = self._execute(callback)
        if isinstance(result, HttpResponse):
            return result
        return JsonResponse(result, safe=False)

    def get_data(self, request, **kwargs):
        raise NotImplementedError

    def get(self, request, *args, **kwargs):
        return self._respond(
            lambda: self.get_data(request, **kwargs)
        )


class AuditLogListApiView(AuditLogApiView):
    def get_data(self, request):
        filters = _audit_filters(request)
        return audit_log_service.list_audit_events(
            **filters,
            page_number=_parse_query_integer(
                request,
                "page_number",
                default=1,
                maximum=audit_log_service.MAX_SQL_INT,
            ),
            page_size=_parse_query_integer(
                request,
                "page_size",
                default=20,
                maximum=500,
            ),
        )


class AuditLogKpisApiView(AuditLogApiView):
    def get_data(self, request):
        return audit_log_service.get_audit_log_kpis()


class AuditLogUsersApiView(AuditLogApiView):
    def get_data(self, request):
        return audit_log_service.list_audit_log_users()


class AuditLogDetailApiView(AuditLogApiView):
    def get_data(self, request, audit_log_id):
        return audit_log_service.get_audit_event(audit_log_id)


class AuditLogExportApiView(AuditLogApiView):
    def get(self, request, *args, **kwargs):
        return self._execute(lambda: self._export(request))

    def _export(self, request):
        export_format = request.GET.get("format", "csv").strip().lower()
        if export_format not in AUDIT_EXPORT_FORMATS:
            raise ValueError("format must be csv, xlsx, json, or pdf.")
        rows = audit_log_service.export_audit_events(**_audit_filters(request))
        return _build_export(rows, export_format)

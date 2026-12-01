(function () {
  "use strict";

  var urls = document.getElementById("audit-log-api-urls");
  if (!urls) return;

  var pageNumber = 1;
  var pageSize = 20;
  var listRequestId = 0;
  var numberFormatter = new Intl.NumberFormat("es-BO", { maximumFractionDigits: 0 });

  function element(id) {
    return document.getElementById(id);
  }

  function setText(id, value) {
    var target = element(id);
    if (target) target.textContent = value;
  }

  function showMessage(target, message) {
    target.textContent = message;
    target.classList.remove("d-none");
  }

  function hideMessage(target) {
    target.textContent = "";
    target.classList.add("d-none");
  }

  function setFeedback(message, isError) {
    var feedback = element("audit-log-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function formatNumber(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function formatDateTime(value) {
    if (!value) return "No disponible";
    var parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return String(value);
    return new Intl.DateTimeFormat("es-BO", {
      dateStyle: "short",
      timeStyle: "medium",
    }).format(parsed);
  }

  async function requestJson(url, options) {
    var response = await fetch(url, Object.assign({
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    }, options || {}));
    var payload;
    try {
      payload = await response.json();
    } catch (error) {
      throw new Error("El servidor devolvió una respuesta no válida.");
    }
    if (!response.ok) {
      throw new Error(payload && payload.error ? payload.error : "Error HTTP " + response.status + ".");
    }
    return payload;
  }

  function apiUrl(template, id) {
    return template.replace(/0\/$/, String(id) + "/");
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function loadKpis() {
    return requestJson(urls.dataset.kpisUrl).then(function (payload) {
      if (!payload || !payload.kpis || !Array.isArray(payload.event_types)) {
        throw new Error("El formato de KPIs no es válido.");
      }
      var kpis = payload.kpis;
      setText("audit-kpi-today", formatNumber(kpis.events_today || 0) + " eventos");
      var yesterday = Number(kpis.events_yesterday || 0);
      var today = Number(kpis.events_today || 0);
      var comparison = yesterday > 0
        ? ((today - yesterday) * 100 / yesterday).toFixed(1).replace(/\.0$/, "") + "% vs ayer"
        : "Sin comparación con ayer";
      setText("audit-kpi-yesterday", comparison);
      setText("audit-kpi-critical", formatNumber(kpis.critical_events || 0) + " eventos");
      setText("audit-kpi-trigger", formatNumber(kpis.trigger_events || 0) + " eventos");
      setText("audit-kpi-sessions", formatNumber(kpis.active_sessions || 0) + " sesiones");

      var distribution = element("audit-event-distribution");
      distribution.textContent = "";
      if (!payload.event_types.length) {
        distribution.textContent = "Sin eventos registrados hoy.";
        return;
      }
      payload.event_types.forEach(function (row) {
        var item = document.createElement("div");
        item.className = "d-flex justify-content-between border-bottom py-2";
        var label = document.createElement("span");
        label.textContent = row.event_type || "Sin tipo";
        var count = document.createElement("strong");
        count.textContent = formatNumber(row.event_count || 0);
        item.appendChild(label);
        item.appendChild(count);
        distribution.appendChild(item);
      });
    }).catch(function (error) {
      setText("audit-kpi-today", "No disponible");
      setText("audit-kpi-critical", "No disponible");
      setText("audit-kpi-trigger", "No disponible");
      setText("audit-kpi-sessions", "No disponible");
      setText("audit-kpi-yesterday", error.message);
      element("audit-event-distribution").textContent = "No disponible";
      setFeedback("No se pudieron cargar los indicadores: " + error.message, true);
    });
  }

  function loadUsers() {
    return requestJson(urls.dataset.usersUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de usuarios no es válido.");
      var select = element("audit-filter-user");
      rows.forEach(function (row) {
        if (!row.actor_name) return;
        var option = document.createElement("option");
        option.value = row.actor_name;
        option.textContent = row.actor_name +
          " (" + formatNumber(row.event_count || 0) + " eventos)";
        select.appendChild(option);
      });
    }).catch(function (error) {
      setFeedback("No se pudieron cargar los usuarios: " + error.message, true);
    });
  }

  function typeBadge(type) {
    var normalized = String(type || "").toUpperCase();
    var classes = {
      ERROR: "badge-danger",
      DELETE: "badge-danger",
      TRIGGER: "badge-warning text-dark",
      UPDATE: "badge-info",
      INSERT: "badge-success",
      LOGIN: "badge-dark",
      LOGOUT: "badge-secondary",
      SP: "badge-primary",
    };
    return "badge " + (classes[normalized] || "badge-secondary");
  }

  function resultBadge(result) {
    var normalized = String(result || "").toUpperCase();
    if (normalized === "OK") return '<span class="badge badge-success">OK</span>';
    if (normalized === "REJECT" || normalized === "FAIL") return '<span class="badge badge-danger">' + normalized + "</span>";
    return '<span class="badge badge-secondary">' + (result || "N/D") + "</span>";
  }

  function appendCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value === null || value === undefined || value === "" ? "No disponible" : String(value);
    row.appendChild(cell);
  }

  function filterParams() {
    var params = new URLSearchParams();
    var fromDate = element("audit-filter-from").value;
    var toDate = element("audit-filter-to").value;
    var eventType = element("audit-filter-type").value;
    var actorName = element("audit-filter-user").value;
    if (fromDate) params.set("from_date", fromDate);
    if (toDate) params.set("to_date", toDate);
    if (eventType) params.set("event_type", eventType);
    if (actorName) params.set("actor_name", actorName);
    params.set("page_number", String(pageNumber));
    params.set("page_size", String(pageSize));
    return params;
  }

  async function loadEvents() {
    var requestId = ++listRequestId;
    var body = element("audit-events-body");
    body.innerHTML = '<tr><td colspan="8" class="text-center text-muted py-4">Cargando eventos...</td></tr>';
    setText("audit-record-count", "Cargando...");

    var params = filterParams();
    var fromDate = element("audit-filter-from").value;
    var toDate = element("audit-filter-to").value;
    if (fromDate && toDate && fromDate > toDate) {
      body.innerHTML = '<tr><td colspan="8" class="text-center text-danger py-4">La fecha inicial no puede ser posterior a la final.</td></tr>';
      setText("audit-record-count", "Filtros inválidos");
      setText("audit-page-info", "Página " + pageNumber);
      element("audit-page-prev").disabled = true;
      element("audit-page-next").disabled = true;
      return;
    }

    try {
      var payload = await requestJson(urls.dataset.listUrl + "?" + params.toString());
      if (requestId !== listRequestId) return;
      if (!payload || !Array.isArray(payload.results)) {
        throw new Error("El formato del listado no es válido.");
      }
      body.textContent = "";
      if (!payload.results.length) {
        body.innerHTML = '<tr><td colspan="8" class="text-center text-muted py-4">No hay eventos con los filtros seleccionados.</td></tr>';
      } else {
        payload.results.forEach(function (event) {
          var row = document.createElement("tr");
          appendCell(row, "#" + event.id, "text-center small text-muted");

          var dateCell = document.createElement("td");
          dateCell.className = "small text-nowrap";
          dateCell.textContent = formatDateTime(event.changed_at);
          row.appendChild(dateCell);

          var typeCell = document.createElement("td");
          typeCell.className = "text-center";
          typeCell.innerHTML = '<span class="' + typeBadge(event.event_type) + '">' + (event.event_type || "N/D") + "</span>";
          row.appendChild(typeCell);

          appendCell(row, event.action_name || event.operation || "Sin acción", "small font-weight-bold");
          appendCell(row, event.actor_name || "Sistema");
          appendCell(row, event.table_name || "No disponible", "small");

          var resultCell = document.createElement("td");
          resultCell.className = "text-center";
          resultCell.innerHTML = resultBadge(event.result_status);
          row.appendChild(resultCell);

          var actionCell = document.createElement("td");
          actionCell.className = "text-center";
          var button = document.createElement("button");
          button.type = "button";
          button.className = "btn btn-xs btn-outline-info py-0 px-1";
          button.dataset.auditDetailId = String(event.id);
          button.title = "Ver detalle";
          button.innerHTML = '<i class="fas fa-eye fa-xs"></i>';
          actionCell.appendChild(button);
          row.appendChild(actionCell);
          body.appendChild(row);
        });
      }

      var total = Number(payload.total_records || 0);
      var from = total ? ((pageNumber - 1) * pageSize + 1) : 0;
      var to = Math.min(pageNumber * pageSize, total);
      setText("audit-record-count", "Mostrando " + from + "–" + to + " de " + formatNumber(total));
      setText("audit-page-info", "Página " + pageNumber);
      element("audit-page-prev").disabled = pageNumber <= 1;
      element("audit-page-next").disabled = to >= total;
    } catch (error) {
      if (requestId !== listRequestId) return;
      body.innerHTML = '<tr><td colspan="8" class="text-center text-danger py-4">' +
        "No se pudieron cargar los eventos: " + error.message + "</td></tr>";
      setText("audit-record-count", "Error al cargar");
      setFeedback("No se pudieron cargar los eventos: " + error.message, true);
    }
  }

  function prettyValue(value) {
    if (value === null || value === undefined || value === "") return "No disponible";
    if (typeof value === "string") {
      try {
        return JSON.stringify(JSON.parse(value), null, 2);
      } catch (error) {
        return value;
      }
    }
    return JSON.stringify(value, null, 2);
  }

  async function openDetail(auditLogId) {
    hideMessage(element("audit-detail-error"));
    element("audit-detail-loading").classList.remove("d-none");
    element("audit-detail-content").classList.add("d-none");
    showModal("modalAuditDetail");

    try {
      var detail = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, auditLogId));
      setText("audit-detail-id", detail.id);
      setText("audit-detail-date", formatDateTime(detail.changed_at));
      setText("audit-detail-type", detail.event_type || "No disponible");
      setText("audit-detail-action", detail.action_name || "No disponible");
      setText("audit-detail-operation", detail.operation || "No disponible");
      setText(
        "audit-detail-row",
        (detail.table_name || "No disponible") + " / " + (detail.row_id || "No disponible")
      );
      setText(
        "audit-detail-actor",
        (detail.actor_name || "Sistema") +
        " / " + (detail.ip_address || "IP no disponible")
      );
      setText("audit-detail-result", detail.result_status || "No disponible");
      element("audit-detail-old").textContent = prettyValue(detail.old_values);
      element("audit-detail-new").textContent = prettyValue(detail.new_values);
      element("audit-detail-context").textContent = prettyValue(detail.context_json);
      element("audit-detail-chain").textContent = prettyValue(detail.trigger_chain);
      element("audit-detail-loading").classList.add("d-none");
      element("audit-detail-content").classList.remove("d-none");
    } catch (error) {
      element("audit-detail-loading").classList.add("d-none");
      showMessage(element("audit-detail-error"), "No se pudo cargar el detalle: " + error.message);
    }
  }

  element("audit-events-body").addEventListener("click", function (event) {
    var button = event.target.closest("[data-audit-detail-id]");
    if (!button) return;
    var auditLogId = Number(button.dataset.auditDetailId);
    if (Number.isInteger(auditLogId) && auditLogId > 0) openDetail(auditLogId);
  });

  element("audit-filter-apply").addEventListener("click", function () {
    pageNumber = 1;
    loadEvents();
  });

  element("audit-page-prev").addEventListener("click", function () {
    if (pageNumber <= 1) return;
    pageNumber -= 1;
    loadEvents();
  });

  element("audit-page-next").addEventListener("click", function () {
    pageNumber += 1;
    loadEvents();
  });

  element("audit-export-submit").addEventListener("click", function () {
    hideMessage(element("audit-export-error"));
    var params = filterParams();
    params.delete("page_number");
    params.delete("page_size");
    params.set("format", element("audit-export-format").value);
    var fromDate = element("audit-filter-from").value;
    var toDate = element("audit-filter-to").value;
    if (fromDate && toDate && fromDate > toDate) {
      showMessage(element("audit-export-error"), "La fecha inicial no puede ser posterior a la final.");
      return;
    }
    window.location.assign(urls.dataset.exportUrl + "?" + params.toString());
  });

  Promise.all([loadKpis(), loadUsers(), loadEvents()]);
})();

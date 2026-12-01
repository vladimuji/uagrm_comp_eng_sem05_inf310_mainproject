(function () {
  "use strict";

  var urls = document.getElementById("service-status-api-urls");
  if (!urls) return;

  var numberFormatter = new Intl.NumberFormat("es-BO", { maximumFractionDigits: 0 });

  function element(id) {
    return document.getElementById(id);
  }

  function setText(id, value) {
    var target = element(id);
    if (target) target.textContent = value;
  }

  function setFeedback(message, isError) {
    var feedback = element("service-status-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function formatNumber(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function formatPercentage(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) return "0%";
    return parsed.toFixed(1).replace(/\.0$/, "") + "%";
  }

  async function requestJson(url) {
    var response = await fetch(url, {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    });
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

  function statusBadgeClass(statusName) {
    var normalized = String(statusName || "").toLocaleLowerCase();
    if (normalized.indexOf("cancel") !== -1) return "badge-danger";
    if (normalized.indexOf("entreg") !== -1) return "badge-success";
    if (normalized.indexOf("tránsito") !== -1 || normalized.indexOf("transito") !== -1) return "badge-info";
    if (normalized.indexOf("asign") !== -1) return "badge-primary";
    return "badge-warning";
  }

  function activeBadge(isActive) {
    return isActive === true || isActive === 1
      ? '<span class="badge badge-success">Activo</span>'
      : '<span class="badge badge-secondary">Inactivo</span>';
  }

  function loadKpis() {
    return requestJson(urls.dataset.kpisUrl).then(function (kpis) {
      if (!kpis || typeof kpis !== "object") {
        throw new Error("El formato de los KPIs no es válido.");
      }
      var total = formatNumber(kpis.total_statuses);
      var active = formatNumber(kpis.active_statuses);
      var topName = kpis.highest_volume_status || "Sin datos operativos";
      var topCount = formatNumber(kpis.highest_volume_services || 0);
      var percentage = formatPercentage(kpis.highest_volume_percentage);

      setText("status-kpi-total", total + " estados");
      setText("status-kpi-total-detail", "Catálogo fijo del esquema");
      setText("status-kpi-active", active + " habilitados");
      setText(
        "status-kpi-active-detail",
        total === "0" ? "Sin estados registrados" : active + " de " + total + " activos"
      );
      setText("status-kpi-top", topName);
      setText("status-kpi-top-detail", topCount + " servicios · " + percentage + " del flujo operativo");
    }).catch(function (error) {
      setText("status-kpi-total", "No disponible");
      setText("status-kpi-active", "No disponible");
      setText("status-kpi-top", "No disponible");
      setText("status-kpi-top-detail", error.message);
      setFeedback("No se pudieron cargar los indicadores: " + error.message, true);
    });
  }

  function renderStatusTable(statuses) {
    var body = element("status-table-body");
    body.textContent = "";
    if (!statuses.length) {
      body.innerHTML = '<tr><td colspan="4" class="text-center text-muted">No hay estados registrados.</td></tr>';
      return;
    }

    statuses.forEach(function (status) {
      var row = document.createElement("tr");
      var order = status.sequence_order !== undefined
        ? status.sequence_order
        : status.status_id;
      row.innerHTML =
        '<td class="text-center font-weight-bold">' + order + "</td>" +
        '<td><span class="badge ' + statusBadgeClass(status.status_name) + ' px-2 py-1">' +
        String(status.status_name || "Estado " + status.status_id) + "</span></td>" +
        '<td class="text-center">' + activeBadge(status.is_active) + "</td>" +
        '<td>' + (status.status_id === 5
          ? "Puede cancelarse desde pendientes, asignados o en tránsito si no existen pagos."
          : "Estado fijo administrado por SQL Server.") + "</td>";
      body.appendChild(row);
    });
  }

  function renderFlow(statuses) {
    var container = element("status-flow");
    container.textContent = "";
    if (!statuses.length) {
      container.textContent = "No hay estados disponibles.";
      return;
    }

    statuses.forEach(function (status, index) {
      if (status.status_id === 5) return;
      var card = document.createElement("div");
      card.className = "border rounded bg-light text-center p-3 mb-2 mx-1 flex-fill";
      card.style.minWidth = "140px";
      card.innerHTML =
        '<span class="badge badge-light border mb-2">Paso ' + (index + 1) + "</span>" +
        '<h6 class="font-weight-bold text-gray-800 mb-0">' +
        String(status.status_name || "Estado " + status.status_id) + "</h6>";
      container.appendChild(card);

      if (status.status_id !== 4) {
        var arrow = document.createElement("div");
        arrow.className = "d-none d-md-flex align-items-center text-muted px-1";
        arrow.innerHTML = '<i class="fas fa-arrow-right"></i>';
        container.appendChild(arrow);
      }
    });

    var cancellation = statuses.find(function (status) { return status.status_id === 5; });
    if (cancellation) {
      var cancelCard = document.createElement("div");
      cancelCard.className = "border rounded border-danger bg-white text-center p-3 mb-2 mx-1";
      cancelCard.style.minWidth = "140px";
      cancelCard.innerHTML =
        '<span class="badge badge-danger mb-2">Cancelación</span>' +
        '<h6 class="font-weight-bold text-gray-800 mb-0">' +
        String(cancellation.status_name) + "</h6>";
      container.appendChild(cancelCard);
    }
  }

  function renderTransitions(transitions) {
    var body = element("transition-table-body");
    body.textContent = "";
    if (!transitions.length) {
      body.innerHTML = '<tr><td colspan="4" class="text-center text-muted">No hay transiciones registradas.</td></tr>';
      return;
    }

    transitions.forEach(function (transition) {
      var requirements = [];
      if (transition.requires_driver === true || transition.requires_driver === 1) {
        requirements.push("Conductor asignado");
      }
      if (transition.requires_no_payments === true || transition.requires_no_payments === 1) {
        requirements.push("Sin pagos registrados");
      }
      if (!requirements.length) requirements.push("Sin requisitos adicionales");

      var row = document.createElement("tr");
      row.innerHTML =
        "<td>" + String(transition.from_status || "Estado " + transition.from_status_id) + "</td>" +
        "<td>" + String(transition.to_status || "Estado " + transition.to_status_id) + "</td>" +
        "<td>" + requirements.join("<br>") + "</td>" +
        "<td>" + (transition.is_cancellation === true || transition.is_cancellation === 1
          ? '<span class="badge badge-danger">Cancelación</span>'
          : '<span class="badge badge-primary">Secuencia</span>') + "</td>";
      body.appendChild(row);
    });
  }

  function loadFlow() {
    return requestJson(urls.dataset.flowUrl).then(function (flow) {
      if (!flow || !Array.isArray(flow.statuses) || !Array.isArray(flow.transitions)) {
        throw new Error("El formato del flujo no es válido.");
      }
      renderStatusTable(flow.statuses);
      renderFlow(flow.statuses);
      renderTransitions(flow.transitions);

      if (window.jQuery && window.jQuery.fn.DataTable) {
        var table = window.jQuery("#dataTableStatuses");
        if (!window.jQuery.fn.DataTable.isDataTable(table)) {
          table.DataTable({
            language: {
              search: "Buscar estado:",
              lengthMenu: "Mostrar _MENU_ registros por página",
              zeroRecords: "No se encontraron estados",
              info: "Mostrando página _PAGE_ de _PAGES_",
              infoEmpty: "No hay registros disponibles",
              paginate: {
                first: "Primero",
                last: "Último",
                next: "Siguiente",
                previous: "Anterior"
              }
            },
            order: [[0, "asc"]],
          });
        }
      }
    }).catch(function (error) {
      element("status-table-body").innerHTML =
        '<tr><td colspan="4" class="text-center text-danger">' + error.message + "</td></tr>";
      element("status-flow").textContent = "No se pudo cargar el flujo.";
      element("transition-table-body").innerHTML =
        '<tr><td colspan="4" class="text-center text-danger">' + error.message + "</td></tr>";
      setFeedback("No se pudo cargar el catálogo ni el flujo: " + error.message, true);
    });
  }

  Promise.all([loadKpis(), loadFlow()]);
})();

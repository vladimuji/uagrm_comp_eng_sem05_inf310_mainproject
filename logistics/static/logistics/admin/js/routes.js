(function () {
  "use strict";

  var urls = document.getElementById("route-api-urls");
  if (!urls) return;

  var routes = [];
  var nodes = [];
  var editingKey = null;
  var editingGoogleJson = null;
  var moneyFormatter = new Intl.NumberFormat("es-BO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  var countFormatter = new Intl.NumberFormat("es-BO", {
    maximumFractionDigits: 0,
  });

  function element(id) {
    return document.getElementById(id);
  }

  function setText(id, value) {
    element(id).textContent = value;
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
    var feedback = element("route-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("route-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  async function requestJson(url, options) {
    var requestOptions = Object.assign({}, options || {});
    requestOptions.credentials = "same-origin";
    requestOptions.headers = Object.assign(
      { Accept: "application/json" },
      requestOptions.headers || {}
    );
    if (requestOptions.method && requestOptions.method !== "GET") {
      requestOptions.headers["Content-Type"] = "application/json";
      requestOptions.headers["X-CSRFToken"] = csrfToken();
    }

    var response = await fetch(url, requestOptions);
    var payload;
    try {
      payload = await response.json();
    } catch (error) {
      throw new Error("El servidor devolvió una respuesta no válida.");
    }
    if (!response.ok) {
      throw new Error(
        payload && payload.error
          ? payload.error
          : "Error HTTP " + response.status + "."
      );
    }
    return payload;
  }

  function numericValue(value, label) {
    if (value === null || value === undefined || value === "" || typeof value === "boolean") {
      throw new Error("La API devolvió un valor no válido para " + label + ".");
    }
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) {
      throw new Error("La API devolvió un valor no válido para " + label + ".");
    }
    return parsed;
  }

  function formatCount(value) {
    return countFormatter.format(numericValue(value, "el contador"));
  }

  function formatAmount(value) {
    return "Bs. " + moneyFormatter.format(numericValue(value, "el monto"));
  }

  function formatDistance(value) {
    return moneyFormatter.format(numericValue(value, "la distancia")) + " km";
  }

  function isTrue(value) {
    return value === true || value === 1 || value === "1";
  }

  function positiveId(value, label) {
    var parsed = numericValue(value, label);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      throw new Error("La API devolvió un identificador no válido para " + label + ".");
    }
    return parsed;
  }

  function edgeUrl(origin, destination, locked) {
    var template = locked
      ? urls.dataset.lockUrlTemplate
      : urls.dataset.detailUrlTemplate;
    var suffix = locked ? "locked/" : "";
    var ending = locked ? /0\/0\/locked\/$/ : /0\/0\/$/;
    if (!ending.test(template)) {
      throw new Error("La URL de rutas no tiene el formato esperado.");
    }
    return template.replace(
      ending,
      String(origin) + "/" + String(destination) + "/" + suffix
    );
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function destroyTable() {
    var table = element("dataTableRoutes");
    if (window.jQuery.fn.dataTable.isDataTable(table)) {
      window.jQuery(table).DataTable().destroy();
    }
  }

  function initializeTable() {
    window.jQuery("#dataTableRoutes").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ tramos",
        sZeroRecords: "No se encontraron tramos",
        sEmptyTable: "No hay tramos registrados",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ tramos",
        sInfoEmpty: "Mostrando 0 a 0 de 0 tramos",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar tramo o ciudad:",
        oPaginate: {
          sFirst: "Primero",
          sLast: "Último",
          sNext: "Siguiente",
          sPrevious: "Anterior",
        },
      },
    });
  }

  function appendCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value;
    row.appendChild(cell);
    return cell;
  }

  function addActionButton(cell, label, icon, action, route, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-sm px-2 py-0 mr-1";
    button.title = label;
    button.setAttribute(
      "aria-label",
      label + " " + route.origin_city + " a " + route.destination_city
    );
    button.dataset.routeAction = action;
    button.dataset.origin = String(route.origin_node);
    button.dataset.destination = String(route.destination_node);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    var text = document.createElement("span");
    text.className = "d-none d-md-inline";
    text.textContent = " " + label;
    button.appendChild(text);
    cell.appendChild(button);
    return button;
  }

  function renderEmptyRows(message, className) {
    destroyTable();
    var body = element("route-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("route-count-info", message);
  }

  function renderRoutes(rows) {
    if (!Array.isArray(rows)) {
      throw new Error("El formato de tramos recibido no es válido.");
    }
    rows.forEach(function (route) {
      if (
        !route ||
        typeof route.origin_city !== "string" ||
        typeof route.destination_city !== "string" ||
        typeof route.time_lapse !== "string" ||
        !route.time_lapse
      ) {
        throw new Error("La API devolvió un tramo incompleto.");
      }
      positiveId(route.origin_node, "origen");
      positiveId(route.destination_node, "destino");
      formatDistance(route.range_km);
      formatAmount(route.gas_cost);
      formatAmount(route.cash_cost);
      formatAmount(route.total_cost);
      if (
        route.return_total_cost !== null &&
        route.return_total_cost !== undefined
      ) {
        formatAmount(route.return_total_cost);
      }
    });

    destroyTable();
    var body = element("route-rows");
    body.textContent = "";
    routes = rows;

    if (!rows.length) {
      setText("route-count-info", "0 tramos");
      initializeTable();
      return;
    }

    var fragment = document.createDocumentFragment();
    rows.forEach(function (route) {
      var row = document.createElement("tr");
      var routeCell = document.createElement("td");
      var names = document.createElement("div");
      names.className = "font-weight-bold text-gray-800";
      names.textContent =
        route.origin_city + " (#" + route.origin_node + ") → " +
        route.destination_city + " (#" + route.destination_node + ")";
      routeCell.appendChild(names);
      row.appendChild(routeCell);
      appendCell(row, formatDistance(route.range_km));
      appendCell(row, String(route.time_lapse), "text-nowrap");
      appendCell(row, formatAmount(route.gas_cost), "text-primary font-weight-bold");
      appendCell(row, formatAmount(route.cash_cost), "text-dark font-weight-bold");

      var totalCell = document.createElement("td");
      var direct = document.createElement("span");
      direct.className = "badge badge-light border d-block text-left mb-1";
      direct.textContent = "Directo: " + formatAmount(route.total_cost);
      totalCell.appendChild(direct);
      var inverse = document.createElement("span");
      inverse.className = "badge badge-light border d-block text-left";
      inverse.textContent = route.return_total_cost === null ||
        route.return_total_cost === undefined
        ? "Inverso: no registrado"
        : "Inverso: " + formatAmount(route.return_total_cost);
      totalCell.appendChild(inverse);
      row.appendChild(totalCell);

      var statusCell = document.createElement("td");
      var locked = isTrue(route.locked_road);
      var status = document.createElement("span");
      status.className = "badge px-2 py-1 " +
        (locked ? "badge-danger" : "badge-success");
      status.textContent = locked ? "Bloqueado" : "Habilitado";
      statusCell.appendChild(status);
      row.appendChild(statusCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Detalle", "fa-eye", "detail", route, "info");
      addActionButton(actions, "Editar", "fa-pen", "edit", route, "warning");
      addActionButton(
        actions,
        locked ? "Desbloquear" : "Bloquear",
        locked ? "fa-unlock" : "fa-ban",
        "toggle",
        route,
        locked ? "success" : "secondary"
      );
      addActionButton(actions, "Dar de baja", "fa-trash", "delete", route, "danger");
      row.appendChild(actions);
      fragment.appendChild(row);
    });
    body.appendChild(fragment);
    setText("route-count-info", "Mostrando " + countFormatter.format(rows.length) + " tramos");
    initializeTable();
  }

  async function loadRoutes() {
    renderEmptyRows("Cargando tramos...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      renderRoutes(rows);
      return null;
    } catch (error) {
      routes = [];
      renderEmptyRows(
        "No se pudieron cargar los tramos: " + error.message,
        "text-center text-danger py-4"
      );
      return error.message;
    }
  }

  async function loadKpis() {
    var fields = [
      "route-kpi-total",
      "route-kpi-distance",
      "route-kpi-locked",
      "route-kpi-average-fuel",
    ];
    try {
      var data = await requestJson(urls.dataset.kpisUrl);
      setText("route-kpi-total", formatCount(data.total_edges));
      setText("route-kpi-distance", formatDistance(data.total_network_km));
      setText("route-kpi-locked", formatCount(data.locked_edges));
      setText("route-kpi-average-fuel", formatAmount(data.average_fuel_cost_per_edge));
      return null;
    } catch (error) {
      fields.forEach(function (id) { setText(id, "No disponible"); });
      return error.message;
    }
  }

  function renderAlerts(alerts) {
    if (!Array.isArray(alerts)) {
      throw new Error("El formato de alertas recibido no es válido.");
    }
    element("route-alert-message").className = "text-muted";
    var list = element("route-alert-rows");
    list.textContent = "";
    if (!alerts.length) {
      list.classList.add("d-none");
      setText("route-alert-message", "No hay bloqueos o restricciones activos.");
      return;
    }

    alerts.forEach(function (alert) {
      positiveId(alert.origin_node, "origen de alerta");
      positiveId(alert.destination_node, "destino de alerta");
      var item = document.createElement("li");
      item.className = "mb-1";
      var description = alert.description ? " — " + alert.description : "";
      var updated = alert.last_updated_at
        ? " (última actualización: " + alert.last_updated_at + ")"
        : "";
      item.textContent =
        alert.origin_city + " → " + alert.destination_city +
        ": " + (alert.alert_type || "Bloqueo/Restricción") +
        description + updated;
      list.appendChild(item);
    });
    list.classList.remove("d-none");
    setText(
      "route-alert-message",
      alerts.length === 1
        ? "Hay 1 tramo bloqueado."
        : "Hay " + countFormatter.format(alerts.length) + " tramos bloqueados."
    );
  }

  async function loadAlerts() {
    try {
      renderAlerts(await requestJson(urls.dataset.alertsUrl));
      return null;
    } catch (error) {
      element("route-alert-rows").textContent = "";
      element("route-alert-rows").classList.add("d-none");
      setText("route-alert-message", "No se pudieron cargar las alertas: " + error.message);
      element("route-alert-message").className = "text-danger";
      return error.message;
    }
  }

  function makeNodeLabel(node) {
    if (!node || typeof node.city_name !== "string") {
      throw new Error("La API devolvió un nodo sin nombre de ciudad.");
    }
    var id = positiveId(node.id, "nodo");
    return node.city_name + " (#" + id + ")" +
      (node.state ? " — " + node.state : "");
  }

  function populateNodeSelect(select) {
    select.textContent = "";
    var placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = "Selecciona una ciudad";
    select.appendChild(placeholder);
    nodes.forEach(function (node) {
      var option = document.createElement("option");
      option.value = String(positiveId(node.id, "nodo"));
      option.textContent = makeNodeLabel(node);
      select.appendChild(option);
    });
  }

  async function loadNodes() {
    try {
      var result = await requestJson(urls.dataset.nodeListUrl);
      if (!Array.isArray(result)) {
        throw new Error("El formato de nodos recibido no es válido.");
      }
      result.forEach(makeNodeLabel);
      nodes = result;
      populateNodeSelect(element("route-origin"));
      populateNodeSelect(element("route-destination"));
      element("route-new-button").disabled = nodes.length < 2;
      if (nodes.length < 2) {
        return "Se necesitan al menos dos nodos activos para administrar tramos.";
      }
      return null;
    } catch (error) {
      nodes = [];
      element("route-new-button").disabled = true;
      ["route-origin", "route-destination"].forEach(function (id) {
        var select = element(id);
        select.textContent = "";
        var option = document.createElement("option");
        option.value = "";
        option.textContent = "No se pudieron cargar los nodos";
        select.appendChild(option);
      });
      return error.message;
    }
  }

  function findRoute(origin, destination) {
    return routes.find(function (route) {
      return String(route.origin_node) === String(origin) &&
        String(route.destination_node) === String(destination);
    });
  }

  function openRouteForm(edge) {
    var form = element("route-form");
    form.reset();
    hideMessage(element("route-form-error"));
    clearFeedback();
    populateNodeSelect(element("route-origin"));
    populateNodeSelect(element("route-destination"));
    editingKey = edge
      ? {
          origin: positiveId(edge.origin_node, "origen"),
          destination: positiveId(edge.destination_node, "destino"),
        }
      : null;
    editingGoogleJson = edge ? edge.google_json : null;

    setText(
      "route-form-title",
      edge ? "Editar tramo dirigido" : "Registrar tramo dirigido"
    );
    setText(
      "route-form-submit-label",
      edge ? "Guardar cambios" : "Guardar tramo"
    );
    if (edge) {
      element("route-origin").value = String(edge.origin_node);
      element("route-destination").value = String(edge.destination_node);
      element("route-range").value = String(edge.range_km);
      element("route-time").value = String(edge.time_lapse);
      element("route-gas-cost").value = String(edge.gas_cost);
      element("route-cash-cost").value = String(edge.cash_cost);
      element("route-locked").value = isTrue(edge.locked_road) ? "true" : "false";
    }
    showModal("modalRouteForm");
  }

  function appendDetailLine(container, label, value, bold) {
    var line = document.createElement("div");
    line.className = "d-flex justify-content-between small" + (bold ? " font-weight-bold" : "");
    var title = document.createElement("span");
    title.textContent = label;
    var content = document.createElement("span");
    content.textContent = value;
    line.appendChild(title);
    line.appendChild(content);
    container.appendChild(line);
  }

  function renderLeg(container, leg) {
    if (!leg || typeof leg.leg !== "string") {
      throw new Error("La API devolvió un detalle de tramo no válido.");
    }
    var card = document.createElement("div");
    card.className = "card bg-light mb-3";
    var body = document.createElement("div");
    body.className = "card-body py-2";
    var heading = document.createElement("h6");
    heading.className = "font-weight-bold text-primary mb-2";
    heading.textContent = leg.leg;
    body.appendChild(heading);

    if (!isTrue(leg.route_found)) {
      appendDetailLine(body, "Disponibilidad", "No existe tramo directo registrado.");
    } else {
      appendDetailLine(body, "Distancia", formatDistance(leg.range_km));
      appendDetailLine(body, "Tiempo", String(leg.time_lapse));
      appendDetailLine(body, "Combustible", formatAmount(leg.gas_cost));
      appendDetailLine(body, "Otros costos agrupados", formatAmount(leg.cash_cost));
      appendDetailLine(body, "Total", formatAmount(leg.total_cost), true);
      if (isTrue(leg.locked_road)) {
        appendDetailLine(body, "Estado", "Bloqueado");
      }
    }
    card.appendChild(body);
    container.appendChild(card);
  }

  function showRouteDetail(result) {
    if (!result || !result.edge || !Array.isArray(result.direct_route_costs)) {
      throw new Error("El formato del detalle recibido no es válido.");
    }
    var edge = result.edge;
    setText(
      "route-detail-title",
      edge.origin_city + " (#" + edge.origin_node + ") → " +
      edge.destination_city + " (#" + edge.destination_node + ")"
    );
    var summary = element("route-detail-summary");
    summary.textContent = "";
    appendDetailLine(summary, "Distancia del tramo", formatDistance(edge.range_km));
    appendDetailLine(summary, "Tiempo estimado", String(edge.time_lapse));
    appendDetailLine(summary, "Combustible", formatAmount(edge.gas_cost));
    appendDetailLine(summary, "Otros costos agrupados", formatAmount(edge.cash_cost));
    appendDetailLine(summary, "Total", formatAmount(edge.total_cost), true);
    appendDetailLine(
      summary,
      "Estado",
      isTrue(edge.locked_road) ? "Bloqueado" : "Habilitado"
    );

    var legs = element("route-detail-legs");
    legs.textContent = "";
    result.direct_route_costs.forEach(function (leg) {
      renderLeg(legs, leg);
    });
    showModal("modalRouteDetail");
  }

  async function loadRouteDetail(origin, destination) {
    hideMessage(element("route-detail-error"));
    setText("route-detail-title", "Cargando detalle...");
    element("route-detail-summary").textContent = "";
    element("route-detail-legs").textContent = "";
    showModal("modalRouteDetail");
    try {
      var result = await requestJson(edgeUrl(origin, destination, false));
      showRouteDetail(result);
    } catch (error) {
      showMessage(element("route-detail-error"), "No se pudo cargar el detalle: " + error.message);
    }
  }

  async function openEditRoute(origin, destination) {
    hideMessage(element("route-form-error"));
    clearFeedback();
    try {
      var result = await requestJson(edgeUrl(origin, destination, false));
      if (!result || !result.edge) {
        throw new Error("El detalle del tramo no está disponible.");
      }
      openRouteForm(result.edge);
    } catch (error) {
      setFeedback("No se pudo cargar el tramo para editarlo: " + error.message, true);
    }
  }

  function openDeleteRoute(route) {
    hideMessage(element("route-delete-error"));
    setText(
      "route-delete-name",
      route.origin_city + " (#" + route.origin_node + ") → " +
      route.destination_city + " (#" + route.destination_node + ")"
    );
    element("route-delete-form").dataset.origin = String(route.origin_node);
    element("route-delete-form").dataset.destination = String(route.destination_node);
    showModal("modalDeleteRoute");
  }

  async function refreshAfterMutation(successMessage) {
    var results = await Promise.all([loadRoutes(), loadKpis(), loadAlerts()]);
    var failures = results.filter(Boolean);
    if (failures.length) {
      setFeedback(
        "La operación se completó, pero hubo un error al actualizar la pantalla: " +
          failures.join(" "),
        true
      );
      return;
    }
    setFeedback(successMessage, false);
  }

  element("route-new-button").addEventListener("click", function () {
    if (nodes.length < 2) {
      setFeedback("No se puede registrar un tramo sin al menos dos nodos activos.", true);
      return;
    }
    openRouteForm(null);
  });

  element("route-rows").addEventListener("click", async function (event) {
    var button = event.target.closest("[data-route-action]");
    if (!button) return;
    var origin = button.dataset.origin;
    var destination = button.dataset.destination;
    var route = findRoute(origin, destination);
    if (!route) {
      setFeedback("El tramo seleccionado ya no está disponible en la tabla.", true);
      return;
    }

    var action = button.dataset.routeAction;
    if (action === "detail") {
      await loadRouteDetail(origin, destination);
      return;
    }
    if (action === "edit") {
      await openEditRoute(origin, destination);
      return;
    }
    if (action === "delete") {
      openDeleteRoute(route);
      return;
    }
    if (action !== "toggle") return;

    var locked = !isTrue(route.locked_road);
    var verb = locked ? "bloquear" : "desbloquear";
    if (!window.confirm("¿Confirmas " + verb + " este tramo?")) return;
    button.disabled = true;
    clearFeedback();
    try {
      await requestJson(edgeUrl(origin, destination, true), {
        method: "PATCH",
        body: JSON.stringify({ locked_road: locked }),
      });
      await refreshAfterMutation(
        locked ? "Tramo bloqueado correctamente." : "Tramo desbloqueado correctamente."
      );
    } catch (error) {
      button.disabled = false;
      setFeedback("No se pudo cambiar el estado del tramo: " + error.message, true);
    }
  });

  element("route-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("route-form-error");
    hideMessage(errorBox);
    clearFeedback();

    var origin = Number(element("route-origin").value);
    var destination = Number(element("route-destination").value);
    if (!origin || !destination || origin === destination) {
      showMessage(errorBox, "Selecciona dos ciudades distintas.");
      return;
    }
    var payload = {
      origin_node: origin,
      destination_node: destination,
      range_km: element("route-range").value,
      time_lapse: element("route-time").value,
      gas_cost: element("route-gas-cost").value,
      cash_cost: element("route-cash-cost").value,
      locked_road: element("route-locked").value === "true",
    };
    if (editingKey) payload.google_json = editingGoogleJson;

    var submit = element("route-form-submit");
    submit.disabled = true;
    try {
      if (editingKey) {
        await requestJson(
          edgeUrl(editingKey.origin, editingKey.destination, false),
          { method: "PUT", body: JSON.stringify(payload) }
        );
      } else {
        await requestJson(urls.dataset.createUrl, {
          method: "POST",
          body: JSON.stringify(payload),
        });
      }
      var successMessage = editingKey
        ? "Tramo actualizado correctamente."
        : "Tramo registrado correctamente.";
      hideModal("modalRouteForm");
      editingKey = null;
      editingGoogleJson = null;
      await refreshAfterMutation(successMessage);
    } catch (error) {
      showMessage(errorBox, error.message);
    } finally {
      submit.disabled = false;
    }
  });

  element("route-delete-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    var errorBox = element("route-delete-error");
    hideMessage(errorBox);
    clearFeedback();
    var submit = element("route-delete-submit");
    submit.disabled = true;
    try {
      await requestJson(
        edgeUrl(form.dataset.origin, form.dataset.destination, false),
        { method: "DELETE" }
      );
      hideModal("modalDeleteRoute");
      await refreshAfterMutation("Tramo dado de baja lógicamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    } finally {
      submit.disabled = false;
    }
  });

  window.jQuery("#modalRouteForm").on("hidden.bs.modal", function () {
    editingKey = null;
    editingGoogleJson = null;
    element("route-form").reset();
    setText("route-form-title", "Registrar tramo dirigido");
    setText("route-form-submit-label", "Guardar tramo");
    hideMessage(element("route-form-error"));
  });

  window.jQuery("#modalDeleteRoute").on("hidden.bs.modal", function () {
    element("route-delete-form").dataset.origin = "";
    element("route-delete-form").dataset.destination = "";
    hideMessage(element("route-delete-error"));
  });

  Promise.all([loadRoutes(), loadKpis(), loadAlerts(), loadNodes()]).then(function (results) {
    var failures = results.filter(Boolean);
    if (failures.length) {
      setFeedback("No se pudo cargar toda la información: " + failures.join(" "), true);
    }
  });
})();

(function () {
  "use strict";

  var urls = document.getElementById("node-api-urls");
  if (!urls) return;

  var nodes = [];
  var editingNodeId = null;
  var activeFilter = "all";
  var numberFormatter = new Intl.NumberFormat("es-BO", { maximumFractionDigits: 0 });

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
    var feedback = element("node-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("node-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function nodeUrl(nodeId) {
    return urls.dataset.detailUrlTemplate.replace(/0\/$/, String(nodeId) + "/");
  }

  function listedUrl(nodeId) {
    return urls.dataset.toggleListedUrlTemplate.replace(
      /0\/listed\/$/,
      String(nodeId) + "/listed/"
    );
  }

  async function requestJson(url, options) {
    var requestOptions = options || {};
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
      throw new Error(payload && payload.error ? payload.error : "Error HTTP " + response.status + ".");
    }
    return payload;
  }

  function formatNumber(value) {
    if (value === null || value === undefined || value === "" || typeof value === "boolean") {
      throw new Error("La API devolvió un contador no válido.");
    }
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function isTrue(value) {
    return value === true || value === 1 || value === "1";
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function destroyTable() {
    var $ = window.jQuery;
    var table = element("dataTableCities");
    if ($.fn.dataTable.isDataTable(table)) {
      $(table).DataTable().destroy();
    }
  }

  function initializeTable() {
    window.jQuery("#dataTableCities").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ ciudades",
        sZeroRecords: "No se encontraron ciudades",
        sEmptyTable: "No hay ciudades registradas",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ ciudades",
        sInfoEmpty: "Mostrando 0 a 0 de 0 ciudades",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar ciudad o departamento:",
        oPaginate: {
          sFirst: "Primero",
          sLast: "Último",
          sNext: "Siguiente",
          sPrevious: "Anterior",
        },
      },
    });
  }

  function applyNodeFilter(filter) {
    activeFilter = filter;
    if (!window.jQuery.fn.dataTable.isDataTable(element("dataTableCities"))) return;
    var search = "";
    if (filter === "listed") search = "^Habilitada$";
    if (filter === "unlisted") search = "^No habilitada$";
    window.jQuery("#dataTableCities")
      .DataTable()
      .column(4)
      .search(search, true, false)
      .draw();
  }

  function renderEmptyRows(message, className) {
    destroyTable();
    var body = element("node-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 7;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("node-count-info", message);
  }

  function addActionButton(cell, label, icon, action, node, color, extraClass) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-sm px-2 py-0 mr-1 " + (extraClass || "");
    button.title = label;
    button.setAttribute("aria-label", label + " #" + node.id);
    button.dataset.nodeAction = action;
    button.dataset.nodeId = String(node.id);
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

  function appendCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value;
    row.appendChild(cell);
    return cell;
  }

  function renderNodes(rows) {
    destroyTable();
    var body = element("node-rows");
    body.textContent = "";

    if (!rows.length) {
      setText("node-count-info", "0 ciudades");
      initializeTable();
      applyNodeFilter(activeFilter);
      return;
    }

    rows.forEach(function (node) {
      var row = document.createElement("tr");
      appendCell(row, "#" + node.id, "font-weight-bold");
      appendCell(row, node.city_name || "No disponible", "font-weight-bold text-gray-800");
      appendCell(row, node.state || "No disponible");

      var coordinatesCell = document.createElement("td");
      var coordinates = document.createElement("code");
      coordinates.textContent = String(node.latitude) + ", " + String(node.longitude);
      coordinatesCell.appendChild(coordinates);
      row.appendChild(coordinatesCell);

      var enabled = isTrue(node.listed);
      var statusCell = document.createElement("td");
      statusCell.className = "text-center";
      var status = document.createElement("span");
      status.className = "badge px-2 py-1 " + (enabled ? "badge-success" : "badge-secondary");
      status.textContent = enabled ? "Habilitada" : "No habilitada";
      statusCell.appendChild(status);
      row.appendChild(statusCell);

      appendCell(
        row,
        formatNumber(node.connected_routes) + " rutas",
        "text-center font-weight-bold text-primary"
      );

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Detalle", "fa-eye", "detail", node, "info");
      addActionButton(actions, "Editar", "fa-pen", "edit", node, "warning");
      addActionButton(
        actions,
        enabled ? "Deshabilitar" : "Habilitar",
        enabled ? "fa-power-off" : "fa-check",
        "toggle-listed",
        node,
        enabled ? "danger" : "success"
      );
      addActionButton(actions, "Dar de baja", "fa-trash", "delete", node, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("node-count-info", "Mostrando " + numberFormatter.format(rows.length) + " ciudades");
    initializeTable();
    applyNodeFilter(activeFilter);
  }

  async function loadNodes() {
    renderEmptyRows("Cargando ciudades...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de ciudades no es válido.");
      nodes = rows;
      renderNodes(rows);
      return null;
    } catch (error) {
      nodes = [];
      renderEmptyRows("No se pudieron cargar las ciudades: " + error.message, "text-center text-danger py-4");
      return error.message;
    }
  }

  async function loadKpis() {
    try {
      var data = await requestJson(urls.dataset.kpisUrl);
      setText("node-kpi-total", formatNumber(data.total_nodes) + " Ciudades");
      setText("node-kpi-listed", formatNumber(data.listed_nodes) + " Ciudades");
      setText("node-kpi-unlisted", formatNumber(data.unlisted_nodes) + " Ciudades");
      setText("node-kpi-departments", formatNumber(data.departments_covered) + " Departamentos");
      return null;
    } catch (error) {
      [
        "node-kpi-total",
        "node-kpi-listed",
        "node-kpi-unlisted",
        "node-kpi-departments",
      ].forEach(function (id) { setText(id, "No disponible"); });
      return error.message;
    }
  }

  async function refreshAfterMutation(successMessage) {
    var errors = await Promise.all([loadNodes(), loadKpis()]);
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("La operación se completó, pero hubo un error al actualizar la pantalla: " +
        failures.join(" "), true);
      return;
    }
    setFeedback(successMessage, false);
  }

  function findNode(nodeId) {
    return nodes.find(function (node) {
      return String(node.id) === String(nodeId);
    });
  }

  function openNodeForm(node) {
    var form = element("node-form");
    var editing = Boolean(node);
    editingNodeId = editing ? node.id : null;
    form.reset();
    hideMessage(element("node-form-error"));
    clearFeedback();

    setText("node-form-title", editing ? "Editar " + node.city_name : "Registrar Nuevo Nodo de Ciudad");
    setText("node-form-submit-label", editing ? " Guardar cambios" : " Guardar Ciudad");
    element("node-listed-create-group").classList.toggle("d-none", editing);
    element("node-listed-edit-note").classList.toggle("d-none", !editing);

    if (editing) {
      element("node-city-name").value = node.city_name || "";
      var stateSelect = element("node-state");
      var hasState = Array.prototype.some.call(stateSelect.options, function (option) {
        return option.value === node.state;
      });
      if (!hasState && node.state) {
        var extraState = document.createElement("option");
        extraState.value = node.state;
        extraState.textContent = node.state + " (registrado)";
        extraState.dataset.extraState = "true";
        stateSelect.appendChild(extraState);
      }
      stateSelect.value = node.state || "";
      element("node-latitude").value = node.latitude;
      element("node-longitude").value = node.longitude;
    }
    showModal("modalNewCity");
  }

  function showNodeDetail(node) {
    hideMessage(element("node-detail-error"));
    setText("node-detail-name", node.city_name || "Ciudad sin nombre");
    setText("node-detail-id", "#" + node.id);
    setText("node-detail-state", node.state || "No disponible");
    setText("node-detail-latitude", String(node.latitude));
    setText("node-detail-longitude", String(node.longitude));
    setText("node-detail-listed", isTrue(node.listed) ? "Habilitada" : "No habilitada");
    setText("node-detail-routes", formatNumber(node.connected_routes));
    showModal("modalNodeDetail");
  }

  function openDelete(node) {
    hideMessage(element("delete-node-error"));
    element("delete-node-id").value = node.id;
    setText("delete-node-name", node.city_name + " (#" + node.id + ")");
    var connectedRoutes = Number(node.connected_routes);
    var warning = connectedRoutes > 0
      ? "Este nodo tiene " + formatNumber(node.connected_routes) +
        " rutas conectadas. La baja lógica no elimina esas aristas; revisa el grafo después de continuar."
      : "No se reportan rutas conectadas. La baja lógica deshabilita y oculta el nodo, pero no elimina aristas.";
    setText("delete-node-routes-warning", warning);
    showModal("modalDeleteNode");
  }

  element("node-rows").addEventListener("click", async function (event) {
    var button = event.target.closest("[data-node-action]");
    if (!button) return;
    var node = findNode(button.dataset.nodeId);
    if (!node) return;

    var action = button.dataset.nodeAction;
    if (action === "detail") showNodeDetail(node);
    if (action === "edit") openNodeForm(node);
    if (action === "delete") openDelete(node);
    if (action !== "toggle-listed") return;

    var listed = !isTrue(node.listed);
    button.disabled = true;
    clearFeedback();
    try {
      await requestJson(listedUrl(node.id), {
        method: "PATCH",
        body: JSON.stringify({ listed: listed }),
      });
      await refreshAfterMutation(listed ? "Ciudad habilitada para solicitudes." : "Ciudad deshabilitada para solicitudes.");
    } catch (error) {
      button.disabled = false;
      setFeedback("No se pudo cambiar la habilitación: " + error.message, true);
    }
  });

  element("node-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("node-form-error");
    hideMessage(errorBox);
    clearFeedback();

    var payload = {
      city_name: element("node-city-name").value,
      state: element("node-state").value,
      latitude: element("node-latitude").value,
      longitude: element("node-longitude").value,
    };

    try {
      if (editingNodeId !== null) {
        await requestJson(nodeUrl(editingNodeId), {
          method: "PUT",
          body: JSON.stringify(payload),
        });
      } else {
        payload.listed = element("checkListed").checked;
        await requestJson(urls.dataset.createUrl, {
          method: "POST",
          body: JSON.stringify(payload),
        });
      }
      var successMessage = editingNodeId !== null
        ? "Ciudad actualizada correctamente."
        : "Ciudad registrada correctamente.";
      hideModal("modalNewCity");
      editingNodeId = null;
      await refreshAfterMutation(successMessage);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  window.jQuery("#modalNewCity").on("hidden.bs.modal", function () {
    editingNodeId = null;
    element("node-form").reset();
    Array.prototype.forEach.call(
      element("node-state").querySelectorAll('[data-extra-state="true"]'),
      function (option) { option.remove(); }
    );
    element("node-listed-create-group").classList.remove("d-none");
    element("node-listed-edit-note").classList.add("d-none");
    setText("node-form-title", "Registrar Nuevo Nodo de Ciudad");
    setText("node-form-submit-label", " Guardar Ciudad");
    hideMessage(element("node-form-error"));
  });

  element("delete-node-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-node-error");
    hideMessage(errorBox);
    clearFeedback();
    var nodeId = element("delete-node-id").value;

    try {
      await requestJson(nodeUrl(nodeId), { method: "DELETE" });
      hideModal("modalDeleteNode");
      await refreshAfterMutation("Nodo dado de baja lógicamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  document.querySelectorAll("[data-node-filter]").forEach(function (link) {
    link.addEventListener("click", function (event) {
      event.preventDefault();
      applyNodeFilter(link.dataset.nodeFilter);
    });
  });

  element("print-nodes-list").addEventListener("click", function (event) {
    event.preventDefault();
    window.print();
  });

  Promise.all([loadNodes(), loadKpis()]).then(function (errors) {
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("No se pudo cargar toda la información: " + failures.join(" "), true);
    }
  });
})();

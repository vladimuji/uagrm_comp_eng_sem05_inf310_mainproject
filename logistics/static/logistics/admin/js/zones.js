(function () {
  "use strict";

  var urls = document.getElementById("zone-api-urls");
  if (!urls) return;

  var zones = [];
  var coverageTypes = [];
  var editingZoneId = null;
  var numberFormatter = new Intl.NumberFormat("es-BO", { maximumFractionDigits: 0 });
  var currencyFormatter = new Intl.NumberFormat("es-BO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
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
    var feedback = element("zone-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("zone-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function zoneUrl(zoneId) {
    return urls.dataset.detailUrlTemplate.replace(/0\/$/, String(zoneId) + "/");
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

  function formatCurrency(value) {
    if (value === null || value === undefined || value === "") return "No disponible";
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió una tarifa no válida.");
    return "Bs. " + currencyFormatter.format(parsed);
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function destroyTable() {
    var $ = window.jQuery;
    var table = element("dataTableZones");
    if ($.fn.dataTable.isDataTable(table)) {
      $(table).DataTable().destroy();
    }
  }

  function initializeTable() {
    window.jQuery("#dataTableZones").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ zonas",
        sZeroRecords: "No se encontraron zonas",
        sEmptyTable: "No hay zonas registradas",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ zonas",
        sInfoEmpty: "Mostrando 0 a 0 de 0 zonas",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar zona:",
        oPaginate: {
          sFirst: "Primero",
          sLast: "Último",
          sNext: "Siguiente",
          sPrevious: "Anterior",
        },
      },
    });
  }

  function renderEmptyRows(message, className) {
    destroyTable();
    var body = element("zone-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 7;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("zone-count-info", message);
  }

  function addActionButton(cell, label, icon, action, zoneId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + zoneId);
    button.dataset.zoneAction = action;
    button.dataset.zoneId = String(zoneId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function appendCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value;
    row.appendChild(cell);
    return cell;
  }

  function renderZones(rows) {
    destroyTable();
    var body = element("zone-rows");
    body.textContent = "";

    if (!rows.length) {
      setText("zone-count-info", "0 zonas");
      initializeTable();
      return;
    }

    rows.forEach(function (zone) {
      var row = document.createElement("tr");
      appendCell(row, String(zone.zone_id), "font-weight-bold");

      var nameCell = document.createElement("td");
      var name = document.createElement("div");
      name.className = "font-weight-bold text-gray-800";
      name.textContent = zone.zone_name || "No disponible";
      var coverageType = document.createElement("small");
      coverageType.className = "badge badge-primary";
      coverageType.textContent = zone.coverage_type || "Sin tipo de cobertura";
      nameCell.appendChild(name);
      nameCell.appendChild(coverageType);
      row.appendChild(nameCell);

      appendCell(row, zone.description || "Sin descripción");

      var coordinates = [zone.latitude, zone.longitude].map(function (value) {
        return value === null || value === undefined || value === "" ? "—" : String(value);
      });
      var coordinatesCell = document.createElement("td");
      var coordinatesCode = document.createElement("code");
      coordinatesCode.textContent = coordinates[0] === "—" && coordinates[1] === "—"
        ? "No registradas"
        : coordinates.join(", ");
      coordinatesCell.appendChild(coordinatesCode);
      row.appendChild(coordinatesCell);

      appendCell(row, formatCurrency(zone.base_fare), "font-weight-bold text-success");

      var servicesCell = document.createElement("td");
      var servicesBadge = document.createElement("span");
      servicesBadge.className = "badge badge-primary px-2 py-1";
      servicesBadge.textContent = formatNumber(zone.services_this_month) + " servicios";
      servicesCell.appendChild(servicesBadge);
      row.appendChild(servicesCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver detalle", "fa-eye", "detail", zone.zone_id, "info");
      addActionButton(actions, "Editar", "fa-pen", "edit", zone.zone_id, "warning");
      addActionButton(actions, "Dar de baja", "fa-trash", "delete", zone.zone_id, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("zone-count-info", "Mostrando " + numberFormatter.format(rows.length) + " zonas");
    initializeTable();
  }

  function renderCoverageTypes() {
    var select = element("zone-coverage-type");
    select.textContent = "";
    var placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = coverageTypes.length
      ? "-- Seleccionar tipo de cobertura --"
      : "No hay tipos de cobertura disponibles";
    select.appendChild(placeholder);

    coverageTypes.forEach(function (coverageType) {
      var option = document.createElement("option");
      option.value = coverageType.coverage_type_id;
      option.textContent = coverageType.coverage_type;
      select.appendChild(option);
    });
  }

  async function loadZones() {
    renderEmptyRows("Cargando zonas...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de zonas no es válido.");
      zones = rows;
      renderZones(rows);
      return null;
    } catch (error) {
      zones = [];
      renderEmptyRows("No se pudieron cargar las zonas: " + error.message, "text-center text-danger py-4");
      return error.message;
    }
  }

  async function loadKpis() {
    try {
      var data = await requestJson(urls.dataset.kpisUrl);
      var demandPercentage = Number(data.highest_demand_percentage);
      if (!Number.isFinite(demandPercentage)) {
        throw new Error("La API devolvió un porcentaje de demanda no válido.");
      }
      setText("zone-kpi-total", formatNumber(data.total_zones) + " Zonas");
      setText("zone-kpi-rings", formatNumber(data.ring_zones) + " Zonas");
      setText("zone-kpi-satellites", formatNumber(data.satellite_municipalities) + " Municipios");
      setText("zone-kpi-demand-zone", data.highest_demand_zone || "Sin datos");
      setText(
        "zone-kpi-demand-detail",
        formatNumber(data.highest_demand_services) + " servicios · " +
          demandPercentage.toFixed(2) + "% del total mensual"
      );
      return null;
    } catch (error) {
      [
        "zone-kpi-total",
        "zone-kpi-rings",
        "zone-kpi-satellites",
        "zone-kpi-demand-zone",
        "zone-kpi-demand-detail",
      ].forEach(function (id) { setText(id, "No disponible"); });
      return error.message;
    }
  }

  async function loadCoverageTypes() {
    try {
      var rows = await requestJson(urls.dataset.coverageTypesUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de tipos de cobertura no es válido.");
      if (!rows.length) throw new Error("No hay tipos de cobertura activos.");
      coverageTypes = rows;
      renderCoverageTypes();
      return null;
    } catch (error) {
      coverageTypes = [];
      renderCoverageTypes();
      return error.message;
    }
  }

  async function refreshAfterMutation(successMessage) {
    var results = await Promise.all([loadZones(), loadKpis()]);
    var failures = results.filter(Boolean);
    if (failures.length) {
      setFeedback("La operación se completó, pero hubo un error al actualizar la pantalla: " +
        failures.join(" "), true);
      return;
    }
    setFeedback(successMessage, false);
  }

  function openZoneForm(zone) {
    var form = element("zone-form");
    var editing = Boolean(zone);
    editingZoneId = editing ? zone.zone_id : null;
    form.reset();
    hideMessage(element("zone-form-error"));
    clearFeedback();
    setText("zone-form-title", editing ? "Editar zona " + zone.zone_name : "Registrar Nueva Zona Geográfica");
    setText("zone-form-submit-label", editing ? " Guardar cambios" : " Registrar Zona");

    if (editing) {
      element("zone-name").value = zone.zone_name || "";
      element("zone-coverage-type").value = String(zone.coverage_type_id);
      element("zone-base-fare").value = zone.base_fare;
      element("zone-description").value = zone.description || "";
      element("zone-latitude").value = zone.latitude || "";
      element("zone-longitude").value = zone.longitude || "";
    }
    showModal("modalNewZone");
  }

  function showZoneDetail(zone) {
    hideMessage(element("zone-detail-error"));
    setText("zone-detail-name", zone.zone_name || "Zona sin nombre");
    setText("zone-detail-id", String(zone.zone_id));
    setText("zone-detail-coverage-type", zone.coverage_type || "No disponible");
    setText("zone-detail-base-fare", formatCurrency(zone.base_fare));
    setText(
      "zone-detail-latitude",
      zone.latitude === null || zone.latitude === undefined || zone.latitude === ""
        ? "No registrada"
        : String(zone.latitude)
    );
    setText(
      "zone-detail-longitude",
      zone.longitude === null || zone.longitude === undefined || zone.longitude === ""
        ? "No registrada"
        : String(zone.longitude)
    );
    setText("zone-detail-services-month", formatNumber(zone.services_this_month) + " servicios");
    setText("zone-detail-description", zone.description || "Sin descripción");
    showModal("modalZoneDetail");
  }

  function openDelete(zone) {
    hideMessage(element("delete-zone-error"));
    element("delete-zone-id").value = zone.zone_id;
    setText("delete-zone-name", zone.zone_name || ("#" + zone.zone_id));
    showModal("modalDeleteZone");
  }

  element("zone-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-zone-action]");
    if (!button) return;
    var zone = zones.find(function (item) {
      return String(item.zone_id) === button.dataset.zoneId;
    });
    if (!zone) return;

    if (button.dataset.zoneAction === "detail") showZoneDetail(zone);
    if (button.dataset.zoneAction === "edit") openZoneForm(zone);
    if (button.dataset.zoneAction === "delete") openDelete(zone);
  });

  element("zone-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("zone-form-error");
    hideMessage(errorBox);
    clearFeedback();

    var payload = {
      zone_name: element("zone-name").value,
      coverage_type_id: element("zone-coverage-type").value,
      description: element("zone-description").value,
      base_fare: element("zone-base-fare").value,
      latitude: element("zone-latitude").value || null,
      longitude: element("zone-longitude").value || null,
    };

    try {
      if (editingZoneId !== null) {
        await requestJson(zoneUrl(editingZoneId), {
          method: "PUT",
          body: JSON.stringify(payload),
        });
      } else {
        await requestJson(urls.dataset.createUrl, {
          method: "POST",
          body: JSON.stringify(payload),
        });
      }
      var successMessage = editingZoneId !== null
        ? "Zona actualizada correctamente."
        : "Zona registrada correctamente.";
      hideModal("modalNewZone");
      editingZoneId = null;
      await refreshAfterMutation(successMessage);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  window.jQuery("#modalNewZone").on("hidden.bs.modal", function () {
    editingZoneId = null;
    element("zone-form").reset();
    setText("zone-form-title", "Registrar Nueva Zona Geográfica");
    setText("zone-form-submit-label", " Registrar Zona");
    hideMessage(element("zone-form-error"));
  });

  element("delete-zone-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-zone-error");
    hideMessage(errorBox);
    clearFeedback();
    var zoneId = element("delete-zone-id").value;

    try {
      await requestJson(zoneUrl(zoneId), { method: "DELETE" });
      hideModal("modalDeleteZone");
      await refreshAfterMutation("Zona dada de baja correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("print-zones-list").addEventListener("click", function (event) {
    event.preventDefault();
    window.print();
  });

  Promise.all([loadZones(), loadKpis(), loadCoverageTypes()]).then(function (results) {
    var failures = results.filter(Boolean);
    if (failures.length) {
      setFeedback("No se pudo cargar toda la información: " + failures.join(" "), true);
    }
  });
})();

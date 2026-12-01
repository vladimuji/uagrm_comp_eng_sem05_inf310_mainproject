(function () {
  "use strict";

  var urls = document.getElementById("vehicle-api-urls");
  if (!urls) return;

  var vehicles = [];
  var owners = [];
  var drivers = [];
  var driversLoadError = null;
  var selectedVehicle = null;
  var editingPlate = null;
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
    var feedback = element("vehicle-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("vehicle-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function vehicleUrl(template, plate) {
    return template.replace("__PLATE__", encodeURIComponent(plate));
  }

  function detailUrl(plate) {
    return vehicleUrl(urls.dataset.detailUrlTemplate, plate);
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

  function displayName(record) {
    return record.full_name ||
      [record.first_name, record.last_name].filter(Boolean).join(" ") ||
      "No disponible";
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function destroyTable() {
    var $ = window.jQuery;
    var table = element("dataTableVehicles");
    if ($.fn.dataTable.isDataTable(table)) {
      $(table).DataTable().destroy();
    }
  }

  function initializeTable() {
    window.jQuery("#dataTableVehicles").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ vehículos",
        sZeroRecords: "No se encontraron vehículos",
        sEmptyTable: "No hay vehículos registrados en la flota",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ vehículos",
        sInfoEmpty: "Mostrando 0 a 0 de 0 vehículos",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar camión (placa, marca, chofer):",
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
    var body = element("vehicle-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("vehicle-count-info", message);
  }

  function addActionButton(cell, label, icon, action, plate, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " " + plate);
    button.dataset.vehicleAction = action;
    button.dataset.vehiclePlate = plate;
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function makeCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value;
    row.appendChild(cell);
    return cell;
  }

  function statusBadge(vehicle) {
    var badge = document.createElement("span");
    var status = isTrue(vehicle.in_maintenance)
      ? "En mantenimiento"
      : (vehicle.operational_status || "Sin estado");
    var statusLower = String(status).toLowerCase();
    var color = isTrue(vehicle.in_maintenance) || statusLower.indexOf("mantenimiento") !== -1
      ? "badge-danger"
      : (statusLower.indexOf("ruta") !== -1 ? "badge-primary" : "badge-success");
    badge.className = "badge px-2 py-1 " + color;
    badge.textContent = status;
    return badge;
  }

  function renderVehicles(rows) {
    destroyTable();
    var body = element("vehicle-rows");
    body.textContent = "";

    if (!rows.length) {
      setText("vehicle-count-info", "0 vehículos");
      initializeTable();
      return;
    }

    rows.forEach(function (vehicle) {
      var row = document.createElement("tr");
      makeCell(row, vehicle.plate || "No disponible", "font-weight-bold");

      var modelCell = document.createElement("td");
      var model = document.createElement("div");
      model.className = "font-weight-bold text-gray-800";
      model.textContent = [vehicle.brand, vehicle.model].filter(Boolean).join(" ") || "No disponible";
      modelCell.appendChild(model);
      row.appendChild(modelCell);

      makeCell(row, vehicle.color || "No disponible");
      makeCell(row, vehicle.capacity || "No disponible");

      var ownerCell = document.createElement("td");
      var owner = document.createElement("strong");
      owner.className = "text-primary";
      owner.textContent = vehicle.owner_name || "No disponible";
      var crpva = document.createElement("small");
      crpva.className = "text-muted d-block";
      crpva.textContent = vehicle.crpva || "Sin CRPVA";
      ownerCell.appendChild(owner);
      ownerCell.appendChild(crpva);
      row.appendChild(ownerCell);

      var driverCell = document.createElement("td");
      var driverName = document.createElement("div");
      driverName.className = "font-weight-bold text-gray-800";
      driverName.textContent = vehicle.driver_name || "Sin conductor asignado";
      driverCell.appendChild(driverName);
      if (vehicle.driver_phone) {
        var phone = document.createElement("small");
        phone.className = "text-muted";
        phone.textContent = vehicle.driver_phone;
        driverCell.appendChild(phone);
      }
      row.appendChild(driverCell);

      var statusCell = document.createElement("td");
      statusCell.appendChild(statusBadge(vehicle));
      row.appendChild(statusCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver ficha técnica", "fa-eye", "detail", vehicle.plate, "info");
      addActionButton(actions, "Editar", "fa-pen", "edit", vehicle.plate, "warning");
      addActionButton(
        actions,
        vehicle.driver_id ? "Cambiar o desvincular conductor" : "Asignar conductor",
        vehicle.driver_id ? "fa-user-edit" : "fa-user-plus",
        "assign",
        vehicle.plate,
        vehicle.driver_id ? "warning" : "primary"
      );
      addActionButton(actions, "Dar de baja", "fa-trash", "delete", vehicle.plate, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("vehicle-count-info", "Mostrando " + numberFormatter.format(rows.length) + " vehículos");
    initializeTable();
  }

  function renderOwnerOptions() {
    var select = element("new-vehicle-owner");
    select.textContent = "";
    var placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = owners.length ? "-- Seleccionar propietario --" : "No hay propietarios disponibles";
    select.appendChild(placeholder);

    owners.forEach(function (owner) {
      var option = document.createElement("option");
      option.value = owner.car_owner_id;
      option.textContent = (owner.owner_name || displayName(owner)) +
        (owner.crpva ? " (" + owner.crpva + ")" : "");
      select.appendChild(option);
    });
  }

  function renderNewVehicleDriverOptions() {
    var select = element("new-vehicle-driver");
    select.textContent = "";
    var placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = driversLoadError
      ? "No se pudieron cargar conductores"
      : "-- Registrar sin conductor --";
    select.appendChild(placeholder);

    drivers.filter(function (driver) {
      return !driver.vehicle_plate;
    }).forEach(function (driver) {
      var option = document.createElement("option");
      option.value = driver.driver_id;
      option.textContent = displayName(driver) +
        (driver.license ? " (Lic. " + driver.license + ")" : "");
      select.appendChild(option);
    });
  }

  function loadKpis() {
    return requestJson(urls.dataset.kpisUrl).then(function (data) {
      if (data.operational_percentage === null || data.operational_percentage === undefined ||
          data.operational_percentage === "") {
        throw new Error("La API devolvió un porcentaje no válido.");
      }
      var percentage = Number(data.operational_percentage);
      if (!Number.isFinite(percentage)) throw new Error("La API devolvió un porcentaje no válido.");
      var boundedPercentage = Math.min(100, Math.max(0, percentage));
      setText("vehicle-kpi-total", formatNumber(data.total_cars) + " Camiones");
      setText("vehicle-kpi-operational", formatNumber(data.operational_cars) + " Camiones");
      setText("vehicle-kpi-available", formatNumber(data.available_without_driver) + " Camiones");
      setText("vehicle-kpi-maintenance", formatNumber(data.cars_in_maintenance) + " Camiones");
      setText("vehicle-kpi-percentage-label", boundedPercentage.toFixed(1) + "% de la flota");
      element("vehicle-kpi-progress").style.width = boundedPercentage + "%";
      element("vehicle-kpi-progress").setAttribute("aria-valuenow", String(boundedPercentage));
    }).catch(function (error) {
      [
        "vehicle-kpi-total",
        "vehicle-kpi-operational",
        "vehicle-kpi-available",
        "vehicle-kpi-maintenance",
        "vehicle-kpi-percentage-label",
      ].forEach(function (id) { setText(id, "No disponible"); });
      throw error;
    });
  }

  function loadVehicles() {
    renderEmptyRows("Cargando vehículos...");
    return requestJson(urls.dataset.listUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de vehículos no es válido.");
      vehicles = rows;
      renderVehicles(rows);
    }).catch(function (error) {
      vehicles = [];
      renderEmptyRows("No se pudieron cargar los vehículos: " + error.message, "text-center text-danger py-4");
      throw error;
    });
  }

  function loadOwners() {
    return requestJson(urls.dataset.ownerOptionsUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de propietarios no es válido.");
      owners = rows;
      renderOwnerOptions();
    }).catch(function (error) {
      owners = [];
      renderOwnerOptions();
      throw error;
    });
  }

  function loadDrivers() {
    return requestJson(urls.dataset.driversUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de conductores no es válido.");
      drivers = rows;
      driversLoadError = null;
      renderNewVehicleDriverOptions();
      return rows;
    }).catch(function (error) {
      drivers = [];
      driversLoadError = error;
      renderNewVehicleDriverOptions();
      throw error;
    });
  }

  function refreshAfterMutation(successMessage) {
    return Promise.allSettled([loadVehicles(), loadKpis(), loadDrivers()]).then(function (results) {
      var errors = results.filter(function (result) { return result.status === "rejected"; })
        .map(function (result) { return result.reason.message; });
      if (errors.length) {
        setFeedback("La operación se completó, pero hubo un error al actualizar la pantalla: " +
          errors.join(" "), true);
        return;
      }
      setFeedback(successMessage, false);
    });
  }

  function openVehicleForm(vehicle) {
    var form = element("new-vehicle-form");
    var editing = Boolean(vehicle);
    editingPlate = editing ? vehicle.plate : null;
    hideMessage(element("new-vehicle-error"));
    clearFeedback();
    form.reset();

    element("new-vehicle-plate").disabled = editing;
    element("new-vehicle-owner").disabled = editing;
    element("new-vehicle-driver").disabled = editing;
    element("vehicle-driver-form-group").classList.toggle("d-none", editing);
    element("vehicle-owner-edit-note").classList.toggle("d-none", !editing);
    setText("vehicle-form-title", editing ? "Editar vehículo " + vehicle.plate : "Registrar Nuevo Vehículo en Flota");
    setText("vehicle-form-submit-label", editing ? "Guardar cambios" : "Guardar Vehículo");

    if (editing) {
      element("new-vehicle-plate").value = vehicle.plate;
      element("new-vehicle-brand").value = vehicle.brand || "";
      element("new-vehicle-model").value = vehicle.model || "";
      element("new-vehicle-color").value = vehicle.color || "";
      element("new-vehicle-capacity").value = vehicle.capacity || "";
      element("new-vehicle-maintenance").checked = isTrue(vehicle.in_maintenance);
    } else {
      element("new-vehicle-owner").value = "";
      element("new-vehicle-driver").value = "";
    }
    showModal("modalNewVehicle");
  }

  async function showVehicleDetail(plate) {
    var errorBox = element("vehicle-detail-error");
    hideMessage(errorBox);
    element("vehicle-detail-content").classList.add("d-none");
    element("vehicle-detail-loading").classList.remove("d-none");
    setText("detail-vehicle-title-plate", plate);
    showModal("modalVehicleDetail");

    try {
      var vehicle = await requestJson(detailUrl(plate));
      if (!vehicle || typeof vehicle !== "object" || Array.isArray(vehicle)) {
        throw new Error("El formato de la ficha técnica no es válido.");
      }
      setText("detail-vehicle-plate", vehicle.plate || plate);
      setText("detail-vehicle-name", [vehicle.brand, vehicle.model].filter(Boolean).join(" ") || "No disponible");
      setText("detail-vehicle-capacity", vehicle.capacity || "No disponible");
      setText("detail-vehicle-color", vehicle.color || "No disponible");
      setText("detail-vehicle-owner", vehicle.owner_name || "No disponible");
      setText("detail-vehicle-crpva", vehicle.crpva || "No disponible");
      setText("detail-vehicle-owner-ci", vehicle.owner_ci || "No disponible");
      setText("detail-vehicle-driver", vehicle.driver_name || "Sin conductor asignado");
      setText("detail-vehicle-driver-license", vehicle.driver_license || "No disponible");
      setText("detail-vehicle-driver-phone", vehicle.driver_phone || "No disponible");

      var status = element("detail-vehicle-status");
      status.className = "badge " + (isTrue(vehicle.in_maintenance) ? "badge-danger" : "badge-success");
      status.textContent = vehicle.in_maintenance
        ? "En mantenimiento"
        : (vehicle.operational_status || "Sin estado");
      element("vehicle-detail-loading").classList.add("d-none");
      element("vehicle-detail-content").classList.remove("d-none");
    } catch (error) {
      element("vehicle-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar la ficha técnica: " + error.message);
    }
  }

  function openAssignment(vehicle) {
    selectedVehicle = vehicle;
    hideMessage(element("assign-driver-error"));
    clearFeedback();
    setText("assign-driver-plate", vehicle.plate + " (" +
      [vehicle.brand, vehicle.model].filter(Boolean).join(" ") + ")");

    var select = element("assign-driver-id");
    select.textContent = "";
    var submit = element("assign-driver-form").querySelector('button[type="submit"]');
    submit.disabled = Boolean(driversLoadError);
    if (driversLoadError) {
      showMessage(element("assign-driver-error"), "No se pudieron cargar los conductores: " + driversLoadError.message);
    }
    var unassignOption = document.createElement("option");
    unassignOption.value = "";
    unassignOption.textContent = "-- Desvincular conductor --";
    select.appendChild(unassignOption);

    var currentPlate = String(vehicle.plate).toLowerCase();
    var eligibleDrivers = drivers.filter(function (driver) {
      var assignedPlate = String(driver.vehicle_plate || "").toLowerCase();
      return !assignedPlate || assignedPlate === currentPlate;
    });
    eligibleDrivers.forEach(function (driver) {
      var option = document.createElement("option");
      option.value = driver.driver_id;
      option.textContent = displayName(driver) +
        (driver.license ? " (Lic. " + driver.license + ")" : "") +
        (String(driver.vehicle_plate || "").toLowerCase() === currentPlate ? " - actual" : "");
      select.appendChild(option);
      if (String(driver.driver_id) === String(vehicle.driver_id)) {
        option.selected = true;
      }
    });
    showModal("modalAssignDriver");
  }

  function openDelete(vehicle) {
    hideMessage(element("delete-vehicle-error"));
    element("delete-vehicle-plate").value = vehicle.plate;
    setText("delete-vehicle-confirmation", vehicle.plate);
    showModal("modalDeleteVehicle");
  }

  element("vehicle-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-vehicle-action]");
    if (!button) return;
    var vehicle = vehicles.find(function (item) {
      return String(item.plate) === button.dataset.vehiclePlate;
    });
    if (!vehicle) return;

    if (button.dataset.vehicleAction === "detail") showVehicleDetail(vehicle.plate);
    if (button.dataset.vehicleAction === "edit") openVehicleForm(vehicle);
    if (button.dataset.vehicleAction === "assign") openAssignment(vehicle);
    if (button.dataset.vehicleAction === "delete") openDelete(vehicle);
  });

  element("new-vehicle-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("new-vehicle-error");
    hideMessage(errorBox);
    clearFeedback();

    var payload = {
      brand: element("new-vehicle-brand").value,
      model: element("new-vehicle-model").value,
      color: element("new-vehicle-color").value,
      capacity: element("new-vehicle-capacity").value,
      in_maintenance: element("new-vehicle-maintenance").checked,
    };

    try {
      if (editingPlate) {
        await requestJson(detailUrl(editingPlate), {
          method: "PUT",
          body: JSON.stringify(payload),
        });
      } else {
        payload.plate = element("new-vehicle-plate").value.trim().toUpperCase();
        payload.car_owner_id = element("new-vehicle-owner").value;
        payload.driver_id = element("new-vehicle-driver").value || null;
        await requestJson(urls.dataset.createUrl, {
          method: "POST",
          body: JSON.stringify(payload),
        });
      }
      var successMessage = editingPlate
        ? "Vehículo actualizado correctamente."
        : "Vehículo registrado correctamente.";
      hideModal("modalNewVehicle");
      editingPlate = null;
      await refreshAfterMutation(successMessage);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  window.jQuery("#modalNewVehicle").on("hidden.bs.modal", function () {
    editingPlate = null;
    element("new-vehicle-plate").disabled = false;
    element("new-vehicle-owner").disabled = false;
    element("new-vehicle-driver").disabled = false;
    element("vehicle-driver-form-group").classList.remove("d-none");
    element("vehicle-owner-edit-note").classList.add("d-none");
    setText("vehicle-form-title", "Registrar Nuevo Vehículo en Flota");
    setText("vehicle-form-submit-label", "Guardar Vehículo");
    element("new-vehicle-form").reset();
    hideMessage(element("new-vehicle-error"));
  });

  element("assign-driver-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!selectedVehicle) return;
    var errorBox = element("assign-driver-error");
    hideMessage(errorBox);
    clearFeedback();
    var driverId = element("assign-driver-id").value;
    var endpoint = driverId
      ? vehicleUrl(urls.dataset.assignDriverUrlTemplate, selectedVehicle.plate)
      : vehicleUrl(urls.dataset.unassignDriverUrlTemplate, selectedVehicle.plate);

    try {
      await requestJson(endpoint, {
        method: "POST",
        body: driverId ? JSON.stringify({ driver_id: driverId }) : JSON.stringify({}),
      });
      hideModal("modalAssignDriver");
      selectedVehicle = null;
      await refreshAfterMutation(driverId ? "Conductor asignado correctamente." : "Conductor desvinculado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("delete-vehicle-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-vehicle-error");
    hideMessage(errorBox);
    clearFeedback();
    var plate = element("delete-vehicle-plate").value;

    try {
      await requestJson(detailUrl(plate), { method: "DELETE" });
      hideModal("modalDeleteVehicle");
      await refreshAfterMutation("Vehículo dado de baja correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("print-vehicles-list").addEventListener("click", function (event) {
    event.preventDefault();
    window.print();
  });

  Promise.allSettled([loadVehicles(), loadKpis(), loadOwners(), loadDrivers()]).then(function (results) {
    var errors = results.filter(function (result) { return result.status === "rejected"; })
      .map(function (result) { return result.reason.message; });
    if (errors.length) {
      setFeedback("No se pudo cargar toda la información: " + errors.join(" "), true);
    }
  });
})();

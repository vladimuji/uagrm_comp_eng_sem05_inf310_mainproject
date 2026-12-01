(function () {
  "use strict";

  var urls = document.getElementById("driver-api-urls");
  if (!urls) return;

  var allDrivers = [];
  var detailDriver = null;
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
    var feedback = element("driver-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("driver-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function formatNumber(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function detailUrl(driverId) {
    return urls.dataset.detailUrlTemplate.replace(/0\/$/, String(driverId) + "/");
  }

  function assignCarUrl(plate) {
    return urls.dataset.assignCarUrlTemplate.replace("__PLATE__", encodeURIComponent(plate));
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

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  function statusBadgeClass(status) {
    var normalized = String(status || "").toLocaleLowerCase();
    if (normalized.indexOf("ruta") !== -1) return "badge-primary";
    if (normalized.indexOf("dispon") !== -1) return "badge-success";
    if (normalized.indexOf("reserv") !== -1) return "badge-secondary";
    return "badge-info";
  }

  function loadKpis() {
    requestJson(urls.dataset.kpisUrl).then(function (data) {
      setText("driver-kpi-total", formatNumber(data.total_drivers) + " Choferes");
      setText("driver-kpi-with-car", formatNumber(data.drivers_with_car) + " Activos");
      setText("driver-kpi-in-transit", formatNumber(data.drivers_in_transit) + " Choferes");
      setText("driver-kpi-reserve", formatNumber(data.drivers_in_reserve) + " Choferes");
    }).catch(function (error) {
      [
        "driver-kpi-total",
        "driver-kpi-with-car",
        "driver-kpi-in-transit",
        "driver-kpi-reserve",
      ].forEach(function (id) { setText(id, "No disponible"); });
      setFeedback("No se pudieron cargar los indicadores de conductores: " + error.message, true);
    });
  }

  function fillUnassignedCarsSelect(selectId, placeholder) {
    var select = element(selectId);
    select.textContent = "";
    var first = document.createElement("option");
    first.value = "";
    first.textContent = placeholder;
    select.appendChild(first);

    return requestJson(urls.dataset.unassignedCarsUrl).then(function (cars) {
      if (!Array.isArray(cars)) throw new Error("El formato de camiones disponibles no es válido.");
      cars.forEach(function (car) {
        var opt = document.createElement("option");
        opt.value = car.plate;
        opt.textContent = [car.brand, car.model].filter(Boolean).join(" ") +
          " (Placa: " + car.plate + (car.capacity ? " - " + car.capacity + " Ton" : "") + ")";
        select.appendChild(opt);
      });
      return cars;
    });
  }

  function renderEmptyRows(message, className) {
    var body = element("drivers-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
  }

  function addActionButton(cell, label, icon, action, driverId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + driverId);
    button.dataset.driverAction = action;
    button.dataset.driverId = String(driverId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function renderDrivers(rows) {
    var body = element("drivers-rows");
    body.textContent = "";
    if (!rows.length) {
      renderEmptyRows("No se encontraron conductores.");
      setText("drivers-count-info", "0 conductores");
      return;
    }

    rows.forEach(function (driver) {
      var row = document.createElement("tr");

      var idCell = document.createElement("td");
      idCell.className = "font-weight-bold";
      idCell.textContent = "#D-" + driver.driver_id;
      row.appendChild(idCell);

      var ciCell = document.createElement("td");
      ciCell.textContent = driver.ci || "No disponible";
      row.appendChild(ciCell);

      var nameCell = document.createElement("td");
      var nameDiv = document.createElement("div");
      nameDiv.className = "font-weight-bold text-gray-800";
      nameDiv.textContent = driver.full_name || "No disponible";
      var emailSmall = document.createElement("small");
      emailSmall.className = "text-muted";
      emailSmall.textContent = driver.email || "Sin correo";
      nameCell.appendChild(nameDiv);
      nameCell.appendChild(emailSmall);
      row.appendChild(nameCell);

      var licenseCell = document.createElement("td");
      var licenseBadge = document.createElement("span");
      licenseBadge.className = "badge badge-primary px-2 py-1";
      licenseBadge.textContent = driver.license || "Sin licencia";
      licenseCell.appendChild(licenseBadge);
      row.appendChild(licenseCell);

      var phonesCell = document.createElement("td");
      if (driver.phone_list) {
        driver.phone_list.split(",").forEach(function (phone) {
          var badge = document.createElement("span");
          badge.className = "badge badge-light border text-dark p-1 mr-1 mb-1 d-inline-block";
          badge.textContent = phone.trim();
          phonesCell.appendChild(badge);
        });
      } else {
        phonesCell.textContent = "Sin teléfono";
      }
      row.appendChild(phonesCell);

      var vehicleCell = document.createElement("td");
      if (driver.vehicle_plate) {
        var plateEl = document.createElement("strong");
        plateEl.className = "text-dark";
        plateEl.textContent = driver.vehicle_plate;
        var modelEl = document.createElement("small");
        modelEl.className = "text-muted d-block";
        modelEl.textContent = [driver.brand, driver.model].filter(Boolean).join(" ");
        vehicleCell.appendChild(plateEl);
        vehicleCell.appendChild(modelEl);
      } else {
        var noCarBadge = document.createElement("span");
        noCarBadge.className = "badge badge-warning text-dark";
        noCarBadge.textContent = "Sin vehículo asignado";
        vehicleCell.appendChild(noCarBadge);
      }
      row.appendChild(vehicleCell);

      var statusCell = document.createElement("td");
      var statusBadge = document.createElement("span");
      statusBadge.className = "badge px-2 py-1 " + statusBadgeClass(driver.operational_status);
      statusBadge.textContent = driver.operational_status || "No disponible";
      statusCell.appendChild(statusBadge);
      row.appendChild(statusCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver Ficha", "fa-eye", "detail", driver.driver_id, "info");
      addActionButton(actions, "Contactos", "fa-address-book", "contacts", driver.driver_id, "secondary");
      if (!driver.vehicle_plate) {
        addActionButton(actions, "Asignar Camión", "fa-truck-pickup", "assign-car", driver.driver_id, "primary");
      }
      addActionButton(actions, "Editar", "fa-pen", "edit", driver.driver_id, "warning");
      addActionButton(actions, "Dar de baja", "fa-user-slash", "delete", driver.driver_id, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("drivers-count-info", "Mostrando " + numberFormatter.format(rows.length) + " conductores");
  }

  function applySearchFilter() {
    var term = element("driver-search").value.trim().toLocaleLowerCase();
    if (!term) {
      renderDrivers(allDrivers);
      return;
    }
    var filtered = allDrivers.filter(function (d) {
      return [d.full_name, d.ci, d.email, d.license, d.phone_list, d.vehicle_plate, d.operational_status]
        .some(function (val) {
          return String(val || "").toLocaleLowerCase().indexOf(term) !== -1;
        });
    });
    renderDrivers(filtered);
  }

  async function loadDrivers() {
    clearFeedback();
    renderEmptyRows("Cargando conductores...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de conductores no es válido.");
      allDrivers = rows;
      applySearchFilter();
    } catch (error) {
      renderEmptyRows("No se pudieron cargar los conductores: " + error.message, "text-center text-danger py-4");
      setText("drivers-count-info", "Error al cargar");
    }
  }

  async function showDriverDetail(driverId) {
    var errorBox = element("driver-detail-error");
    var content = element("driver-detail-content");
    hideMessage(errorBox);
    content.classList.add("d-none");
    element("driver-detail-loading").classList.remove("d-none");
    showModal("modalDriverDetail");

    try {
      var data = await requestJson(detailUrl(driverId));
      var d = data.driver || {};
      var fullName = [d.first_name, d.last_name].filter(Boolean).join(" ") || ("#" + driverId);
      detailDriver = { driver_id: d.driver_id || driverId, full_name: fullName };

      setText("detail-driver-name", fullName);
      setText("detail-driver-license", d.license || "Sin licencia");
      setText("detail-driver-ci", d.ci || "No disponible");
      setText("detail-driver-email", d.email || "Sin correo");

      var mobilesText = (data.mobiles || []).map(function (m) {
        return m.mobile + (m.is_primary ? " (Principal)" : "");
      }).join(" / ");
      setText("detail-driver-mobiles", mobilesText || "Sin teléfonos");

      var addressesText = (data.addresses || []).map(function (a) {
        return a.address + (a.is_primary ? " (Principal)" : "");
      }).join(" | ");
      setText("detail-driver-addresses", addressesText || "Sin direcciones");

      var vehicleText = d.plate
        ? [d.brand, d.model].filter(Boolean).join(" ") + " (" + d.plate + ")"
        : "Sin vehículo asignado";
      setText("detail-driver-vehicle", vehicleText);

      var ownerName = [d.owner_first_name, d.owner_last_name].filter(Boolean).join(" ");
      setText("detail-driver-owner", ownerName || (d.plate ? "No registrado" : "No aplica"));
      setText("detail-driver-completed", formatNumber(d.completed_services || 0) + " viajes");

      element("driver-detail-loading").classList.add("d-none");
      content.classList.remove("d-none");
    } catch (error) {
      element("driver-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar la ficha: " + error.message);
    }
  }

  function openEdit(driver) {
    hideMessage(element("edit-driver-error"));
    element("edit-driver-id").value = driver.driver_id;
    element("edit-driver-first-name").value = driver.first_name || "";
    element("edit-driver-last-name").value = driver.last_name || "";
    element("edit-driver-ci").value = driver.ci || "";
    element("edit-driver-license").value = driver.license || "";
    element("edit-driver-email").value = driver.email || "";
    showModal("modalEditDriver");
  }

  function openAssignCar(driver) {
    hideMessage(element("assign-driver-car-error"));
    element("assign-car-driver-id").value = driver.driver_id;
    setText("assign-car-driver-name", driver.full_name || ("#" + driver.driver_id));
    showModal("modalAssignDriverCar");
    fillUnassignedCarsSelect("assign-car-plate-select", "Seleccionar camión disponible")
      .then(function (cars) {
        if (!cars.length) {
          showMessage(element("assign-driver-car-error"), "No hay camiones disponibles sin conductor.");
        }
      })
      .catch(function (error) {
        showMessage(element("assign-driver-car-error"), error.message);
      });
  }

  function openDelete(driver) {
    hideMessage(element("delete-driver-error"));
    element("delete-driver-id").value = driver.driver_id;
    setText("delete-driver-name", driver.full_name || ("#" + driver.driver_id));
    showModal("modalDeleteDriver");
  }

  function openContacts(driver) {
    if (!window.UserContactsModal) return;
    window.UserContactsModal.open(driver.driver_id, driver.full_name, function () {
      loadDrivers();
    });
  }

  element("driver-search").addEventListener("input", applySearchFilter);

  element("drivers-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-driver-action]");
    if (!button) return;
    var driver = allDrivers.find(function (d) {
      return String(d.driver_id) === button.dataset.driverId;
    });
    if (!driver) return;

    var action = button.dataset.driverAction;
    if (action === "detail") showDriverDetail(driver.driver_id);
    if (action === "contacts") openContacts(driver);
    if (action === "assign-car") openAssignCar(driver);
    if (action === "edit") openEdit(driver);
    if (action === "delete") openDelete(driver);
  });

  element("detail-driver-contacts-btn").addEventListener("click", function () {
    if (!detailDriver || !window.UserContactsModal) return;
    hideModal("modalDriverDetail");
    window.UserContactsModal.open(detailDriver.driver_id, detailDriver.full_name, function () {
      loadDrivers();
    });
  });

  window.jQuery("#modalNewDriver").on("show.bs.modal", function () {
    hideMessage(element("new-driver-error"));
    fillUnassignedCarsSelect("new-driver-car", "-- Dejar sin asignar temporalmente --").catch(function (error) {
      showMessage(element("new-driver-error"), "No se pudieron cargar camiones disponibles: " + error.message);
    });
  });

  element("new-driver-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("new-driver-error");
    hideMessage(errorBox);
    try {
      await requestJson(urls.dataset.createUrl, {
        method: "POST",
        body: JSON.stringify({
          first_name: element("new-driver-first-name").value,
          last_name: element("new-driver-last-name").value,
          ci: element("new-driver-ci").value,
          license: element("new-driver-license").value,
          email: element("new-driver-email").value || null,
          primary_mobile: element("new-driver-mobile").value,
          address: element("new-driver-address").value,
          car_plate: element("new-driver-car").value || null,
        }),
      });
      hideModal("modalNewDriver");
      form.reset();
      loadKpis();
      await loadDrivers();
      setFeedback("Conductor registrado correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("edit-driver-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var errorBox = element("edit-driver-error");
    hideMessage(errorBox);
    var driverId = element("edit-driver-id").value;
    try {
      await requestJson(detailUrl(driverId), {
        method: "PUT",
        body: JSON.stringify({
          first_name: element("edit-driver-first-name").value,
          last_name: element("edit-driver-last-name").value,
          ci: element("edit-driver-ci").value,
          license: element("edit-driver-license").value,
          email: element("edit-driver-email").value || null,
        }),
      });
      hideModal("modalEditDriver");
      loadKpis();
      await loadDrivers();
      setFeedback("Conductor actualizado correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("assign-driver-car-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var plate = element("assign-car-plate-select").value;
    var driverId = element("assign-car-driver-id").value;
    var errorBox = element("assign-driver-car-error");
    hideMessage(errorBox);
    try {
      await requestJson(assignCarUrl(plate), {
        method: "POST",
        body: JSON.stringify({ driver_id: Number(driverId) }),
      });
      hideModal("modalAssignDriverCar");
      loadKpis();
      await loadDrivers();
      setFeedback("Camión asignado correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("delete-driver-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-driver-error");
    hideMessage(errorBox);
    var driverId = element("delete-driver-id").value;
    try {
      await requestJson(detailUrl(driverId), {
        method: "DELETE",
      });
      hideModal("modalDeleteDriver");
      loadKpis();
      await loadDrivers();
      setFeedback("Conductor dado de baja correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("print-drivers-list").addEventListener("click", function (event) {
    event.preventDefault();
    window.print();
  });

  loadKpis();
  loadDrivers();
})();

(function () {
  "use strict";

  var urls = document.getElementById("car-owner-api-urls");
  if (!urls) return;

  var allOwners = [];
  var detailOwner = null;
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
    var feedback = element("car-owner-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("car-owner-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function formatNumber(value) {
    if (value === null || value === undefined || value === "" || typeof value === "boolean") {
      throw new Error("La API devolvió un contador no válido.");
    }
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function detailUrl(ownerId) {
    return urls.dataset.detailUrlTemplate.replace(/0\/$/, String(ownerId) + "/");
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

  function ownerDisplayName(owner) {
    return owner.full_name ||
      [owner.first_name, owner.last_name].filter(Boolean).join(" ") ||
      ("#" + owner.car_owner_id);
  }

  function destroyOwnersTable() {
    var $ = window.jQuery;
    var table = element("dataTableOwners");
    if ($.fn.dataTable.isDataTable(table)) {
      $(table).DataTable().destroy();
    }
  }

  function initializeOwnersTable() {
    window.jQuery("#dataTableOwners").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ propietarios",
        sZeroRecords: "No se encontraron propietarios",
        sEmptyTable: "No hay propietarios registrados",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ propietarios",
        sInfoEmpty: "Mostrando 0 a 0 de 0 propietarios",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar propietario:",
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
    destroyOwnersTable();
    var body = element("car-owners-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("car-owners-count-info", message);
  }

  function addActionButton(cell, label, icon, action, ownerId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + ownerId);
    button.dataset.ownerAction = action;
    button.dataset.ownerId = String(ownerId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function appendBadgeList(cell, values, emptyMessage, badgeClass) {
    var items = String(values || "").split(",").map(function (value) {
      return value.trim();
    }).filter(Boolean);
    if (!items.length) {
      cell.textContent = emptyMessage;
      return;
    }
    items.forEach(function (value) {
      var badge = document.createElement("span");
      badge.className = badgeClass + " mr-1 mb-1 d-inline-block";
      badge.textContent = value;
      cell.appendChild(badge);
    });
  }

  function renderOwners(rows) {
    destroyOwnersTable();
    var body = element("car-owners-rows");
    body.textContent = "";

    if (!rows.length) {
      setText("car-owners-count-info", "0 propietarios");
      initializeOwnersTable();
      return;
    }

    rows.forEach(function (owner) {
      var row = document.createElement("tr");

      var idCell = document.createElement("td");
      idCell.className = "font-weight-bold";
      idCell.textContent = "#O-" + owner.car_owner_id;
      row.appendChild(idCell);

      var ciCell = document.createElement("td");
      ciCell.textContent = owner.ci || "No disponible";
      row.appendChild(ciCell);

      var nameCell = document.createElement("td");
      var name = document.createElement("div");
      name.className = "font-weight-bold text-gray-800";
      name.textContent = ownerDisplayName(owner);
      var email = document.createElement("small");
      email.className = "text-muted";
      email.textContent = owner.email || "Sin correo";
      nameCell.appendChild(name);
      nameCell.appendChild(email);
      row.appendChild(nameCell);

      var crpvaCell = document.createElement("td");
      var crpva = document.createElement("code");
      crpva.className = "font-weight-bold";
      crpva.textContent = owner.crpva || "No disponible";
      crpvaCell.appendChild(crpva);
      row.appendChild(crpvaCell);

      var phonesCell = document.createElement("td");
      appendBadgeList(
        phonesCell,
        owner.phone_list,
        "Sin teléfono",
        "badge badge-light border text-dark p-1"
      );
      row.appendChild(phonesCell);

      var platesCell = document.createElement("td");
      appendBadgeList(
        platesCell,
        owner.plate_list,
        "Sin camiones",
        "badge badge-dark p-1"
      );
      row.appendChild(platesCell);

      var countCell = document.createElement("td");
      countCell.className = "text-center font-weight-bold text-primary";
      countCell.textContent = formatNumber(owner.car_count);
      row.appendChild(countCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver flota", "fa-truck", "detail", owner.car_owner_id, "info");
      addActionButton(actions, "Contactos", "fa-address-book", "contacts", owner.car_owner_id, "secondary");
      addActionButton(actions, "Editar", "fa-pen", "edit", owner.car_owner_id, "warning");
      addActionButton(actions, "Dar de baja", "fa-trash", "delete", owner.car_owner_id, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText(
      "car-owners-count-info",
      "Mostrando " + numberFormatter.format(rows.length) + " propietarios"
    );
    initializeOwnersTable();
  }

  async function loadKpis() {
    try {
      var data = await requestJson(urls.dataset.kpisUrl);
      setText("car-owner-kpi-total", formatNumber(data.total_owners) + " Propietarios");
      setText("car-owner-kpi-cars", formatNumber(data.total_cars) + " Vehículos");
      setText("car-owner-kpi-with-driver", formatNumber(data.cars_with_active_driver) + " Operativos");
      setText("car-owner-kpi-multi", formatNumber(data.multi_vehicle_owners) + " Propietarios");
      return null;
    } catch (error) {
      [
        "car-owner-kpi-total",
        "car-owner-kpi-cars",
        "car-owner-kpi-with-driver",
        "car-owner-kpi-multi",
      ].forEach(function (id) { setText(id, "No disponible"); });
      return "No se pudieron cargar los indicadores: " + error.message;
    }
  }

  async function loadOwners() {
    renderEmptyRows("Cargando propietarios...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de propietarios no es válido.");
      allOwners = rows;
      renderOwners(rows);
      return null;
    } catch (error) {
      allOwners = [];
      renderEmptyRows(
        "No se pudieron cargar los propietarios: " + error.message,
        "text-center text-danger py-4"
      );
      return error.message;
    }
  }

  async function refreshAfterMutation(successMessage) {
    var errors = await Promise.all([loadOwners(), loadKpis()]);
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("La operación se completó, pero hubo un error al actualizar la pantalla: " +
        failures.join(" "), true);
      return;
    }
    setFeedback(successMessage, false);
  }

  function renderCars(cars) {
    var body = element("owner-detail-cars-rows");
    body.textContent = "";
    if (!cars.length) {
      var row = document.createElement("tr");
      var cell = document.createElement("td");
      cell.colSpan = 5;
      cell.className = "text-center text-muted";
      cell.textContent = "Este propietario no tiene camiones registrados.";
      row.appendChild(cell);
      body.appendChild(row);
      return;
    }

    cars.forEach(function (car) {
      var row = document.createElement("tr");
      [
        car.plate || "No disponible",
        [car.brand, car.model].filter(Boolean).join(" ") || "No disponible",
        car.color || "No disponible",
        car.capacity || "No disponible",
        car.driver_name || "Sin chofer asignado",
      ].forEach(function (value, index) {
        var cell = document.createElement("td");
        cell.textContent = value;
        if (index === 0) cell.className = "font-weight-bold";
        row.appendChild(cell);
      });
      body.appendChild(row);
    });
  }

  async function showOwnerDetail(ownerId) {
    var errorBox = element("owner-detail-error");
    var content = element("owner-detail-content");
    var contactsButton = element("owner-detail-contacts-btn");
    detailOwner = null;
    contactsButton.disabled = true;
    hideMessage(errorBox);
    content.classList.add("d-none");
    element("owner-detail-loading").classList.remove("d-none");
    showModal("modalOwnerFleet");

    try {
      var data = await requestJson(detailUrl(ownerId));
      if (!data || !data.car_owner || !Array.isArray(data.cars) ||
          !Array.isArray(data.mobiles) || !Array.isArray(data.addresses)) {
        throw new Error("El formato del detalle del propietario no es válido.");
      }

      var owner = data.car_owner;
      detailOwner = {
        car_owner_id: owner.car_owner_id || ownerId,
        full_name: ownerDisplayName(owner),
      };
      setText("owner-detail-name", detailOwner.full_name);
      setText("owner-detail-crpva", owner.crpva || "Sin CRPVA");
      setText("owner-detail-car-count", formatNumber(owner.car_count) + " camiones");
      renderCars(data.cars);
      contactsButton.disabled = false;

      element("owner-detail-loading").classList.add("d-none");
      content.classList.remove("d-none");
    } catch (error) {
      element("owner-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar la flota: " + error.message);
    }
  }

  function openEdit(owner) {
    hideMessage(element("edit-owner-error"));
    element("edit-owner-id").value = owner.car_owner_id;
    element("edit-owner-first-name").value = owner.first_name || "";
    element("edit-owner-last-name").value = owner.last_name || "";
    element("edit-owner-ci").value = owner.ci || "";
    element("edit-owner-crpva").value = owner.crpva || "";
    element("edit-owner-email").value = owner.email || "";
    showModal("modalEditOwner");
  }

  function openDelete(owner) {
    hideMessage(element("delete-owner-error"));
    element("delete-owner-id").value = owner.car_owner_id;
    setText("delete-owner-name", ownerDisplayName(owner));
    showModal("modalDeleteOwner");
  }

  function openContacts(owner) {
    if (!window.UserContactsModal) return;
    window.UserContactsModal.open(owner.car_owner_id, ownerDisplayName(owner), function () {
      loadOwners().then(function (error) {
        if (error) setFeedback("No se pudo actualizar la lista: " + error, true);
      });
    });
  }

  element("car-owners-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-owner-action]");
    if (!button) return;
    var owner = allOwners.find(function (item) {
      return String(item.car_owner_id) === button.dataset.ownerId;
    });
    if (!owner) return;

    var action = button.dataset.ownerAction;
    if (action === "detail") showOwnerDetail(owner.car_owner_id);
    if (action === "contacts") openContacts(owner);
    if (action === "edit") openEdit(owner);
    if (action === "delete") openDelete(owner);
  });

  element("owner-detail-contacts-btn").addEventListener("click", function () {
    if (!detailOwner || !window.UserContactsModal) return;
    hideModal("modalOwnerFleet");
    openContacts(detailOwner);
  });

  element("new-car-owner-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("new-car-owner-error");
    hideMessage(errorBox);
    clearFeedback();

    try {
      await requestJson(urls.dataset.createUrl, {
        method: "POST",
        body: JSON.stringify({
          first_name: element("new-owner-first-name").value,
          last_name: element("new-owner-last-name").value,
          ci: element("new-owner-ci").value,
          crpva: element("new-owner-crpva").value,
          email: element("new-owner-email").value || null,
          primary_mobile: element("new-owner-primary-mobile").value,
          secondary_mobile: element("new-owner-secondary-mobile").value || null,
          address: element("new-owner-address").value,
        }),
      });
      hideModal("modalNewOwner");
      form.reset();
      await refreshAfterMutation("Propietario registrado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("edit-owner-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var errorBox = element("edit-owner-error");
    hideMessage(errorBox);
    clearFeedback();
    var ownerId = element("edit-owner-id").value;

    try {
      await requestJson(detailUrl(ownerId), {
        method: "PUT",
        body: JSON.stringify({
          first_name: element("edit-owner-first-name").value,
          last_name: element("edit-owner-last-name").value,
          ci: element("edit-owner-ci").value,
          crpva: element("edit-owner-crpva").value,
          email: element("edit-owner-email").value || null,
        }),
      });
      hideModal("modalEditOwner");
      await refreshAfterMutation("Propietario actualizado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("delete-owner-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-owner-error");
    hideMessage(errorBox);
    clearFeedback();
    var ownerId = element("delete-owner-id").value;

    try {
      await requestJson(detailUrl(ownerId), { method: "DELETE" });
      hideModal("modalDeleteOwner");
      await refreshAfterMutation("Propietario dado de baja correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  Promise.all([loadKpis(), loadOwners()]).then(function (errors) {
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("No se pudo cargar toda la información: " + failures.join(" "), true);
    }
  });
})();

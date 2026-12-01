(function () {
  "use strict";

  var urls = document.getElementById("staff-api-urls");
  if (!urls) return;

  var allStaff = [];
  var detailStaff = null;
  var nodesLoaded = false;
  var nodeLoadError = null;
  var editHasRoleNodeMismatch = false;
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
    var feedback = element("staff-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("staff-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function isTrue(value) {
    return value === true || value === 1;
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

  function staffUrl(staffId) {
    return urls.dataset.detailUrlTemplate.replace(/0\/$/, String(staffId) + "/");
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

  function displayName(staff) {
    return staff.full_name ||
      [staff.first_name, staff.last_name].filter(Boolean).join(" ") ||
      ("#" + staff.staff_id);
  }

  function destroyStaffTable() {
    var $ = window.jQuery;
    var table = element("dataTableStaff");
    if ($.fn.dataTable.isDataTable(table)) {
      $(table).DataTable().destroy();
    }
  }

  function initializeStaffTable() {
    window.jQuery("#dataTableStaff").DataTable({
      language: {
        sProcessing: "Procesando...",
        sLengthMenu: "Mostrar _MENU_ miembros",
        sZeroRecords: "No se encontró personal",
        sEmptyTable: "No hay miembros de staff registrados",
        sInfo: "Mostrando _START_ a _END_ de _TOTAL_ miembros",
        sInfoEmpty: "Mostrando 0 a 0 de 0 miembros",
        sInfoFiltered: "(filtrado de _MAX_ registros totales)",
        sSearch: "Buscar personal:",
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
    destroyStaffTable();
    var body = element("staff-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 9;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
    setText("staff-count-info", message);
  }

  function addActionButton(cell, label, icon, action, staffId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + staffId);
    button.dataset.staffAction = action;
    button.dataset.staffId = String(staffId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function renderStaff(rows) {
    destroyStaffTable();
    var body = element("staff-rows");
    body.textContent = "";

    if (!rows.length) {
      setText("staff-count-info", "0 miembros");
      initializeStaffTable();
      return;
    }

    rows.forEach(function (staff) {
      var row = document.createElement("tr");

      var idCell = document.createElement("td");
      idCell.className = "font-weight-bold";
      idCell.textContent = "#S-" + staff.staff_id;
      row.appendChild(idCell);

      var ciCell = document.createElement("td");
      ciCell.textContent = staff.ci || "No disponible";
      row.appendChild(ciCell);

      var nameCell = document.createElement("td");
      var name = document.createElement("div");
      name.className = "font-weight-bold text-gray-800";
      name.textContent = displayName(staff);
      nameCell.appendChild(name);
      row.appendChild(nameCell);

      var emailCell = document.createElement("td");
      emailCell.textContent = staff.email || "Sin correo";
      row.appendChild(emailCell);

      var mobileCell = document.createElement("td");
      mobileCell.textContent = staff.primary_mobile || "Sin teléfono";
      row.appendChild(mobileCell);

      var roleCell = document.createElement("td");
      var roleBadge = document.createElement("span");
      roleBadge.className = "badge px-2 py-1 " +
        (isTrue(staff.is_admin) ? "badge-danger" : "badge-primary");
      roleBadge.textContent = isTrue(staff.is_admin)
        ? "Administrador General"
        : "Personal de Apoyo";
      roleCell.appendChild(roleBadge);
      row.appendChild(roleCell);

      var cityCell = document.createElement("td");
      if (staff.assigned_city) {
        var cityBadge = document.createElement("span");
        cityBadge.className = "badge " + (isTrue(staff.is_admin) ? "badge-dark" : "badge-info");
        cityBadge.textContent = staff.assigned_city;
        cityCell.appendChild(cityBadge);
      } else {
        cityCell.textContent = "Sin nodo asignado";
      }
      row.appendChild(cityCell);

      var statusCell = document.createElement("td");
      var active = isTrue(staff.is_active);
      var statusBadge = document.createElement("span");
      statusBadge.className = "badge " + (active ? "badge-success" : "badge-secondary");
      statusBadge.textContent = active ? "Activo" : "Inactivo";
      statusCell.appendChild(statusBadge);
      row.appendChild(statusCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver perfil", "fa-eye", "detail", staff.staff_id, "info");
      addActionButton(actions, "Contactos", "fa-address-book", "contacts", staff.staff_id, "secondary");
      if (active) {
        addActionButton(actions, "Editar", "fa-pen", "edit", staff.staff_id, "warning");
        addActionButton(actions, "Dar de baja", "fa-user-slash", "delete", staff.staff_id, "danger");
      }
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("staff-count-info", "Mostrando " + numberFormatter.format(rows.length) + " miembros");
    initializeStaffTable();
  }

  async function loadKpis() {
    try {
      var data = await requestJson(urls.dataset.kpisUrl);
      setText("staff-kpi-total", formatNumber(data.total_staff) + " Miembros");
      setText("staff-kpi-admins", formatNumber(data.general_admins) + " Admins");
      setText("staff-kpi-regional", formatNumber(data.regional_staff) + " Encargados");
      setText("staff-kpi-nodes", formatNumber(data.covered_nodes) + " Nodos");
      return null;
    } catch (error) {
      [
        "staff-kpi-total",
        "staff-kpi-admins",
        "staff-kpi-regional",
        "staff-kpi-nodes",
      ].forEach(function (id) { setText(id, "No disponible"); });
      return "No se pudieron cargar los indicadores: " + error.message;
    }
  }

  async function loadStaff() {
    renderEmptyRows("Cargando personal...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato del directorio de staff no es válido.");
      allStaff = rows;
      renderStaff(rows);
      return null;
    } catch (error) {
      allStaff = [];
      renderEmptyRows(
        "No se pudo cargar el directorio: " + error.message,
        "text-center text-danger py-4"
      );
      return error.message;
    }
  }

  function addNodeOption(select, node) {
    var option = document.createElement("option");
    option.value = String(node.id);
    option.textContent = [node.city_name, node.state].filter(Boolean).join(" - ") ||
      ("Nodo #" + node.id);
    select.appendChild(option);
  }

  async function loadNodes() {
    var selects = [element("new-staff-node"), element("edit-staff-node")];
    selects.forEach(function (select) {
      select.textContent = "";
      var placeholder = document.createElement("option");
      placeholder.value = "";
      placeholder.textContent = "Cargando nodos disponibles...";
      select.appendChild(placeholder);
    });

    try {
      var nodes = await requestJson(urls.dataset.nodesUrl);
      if (!Array.isArray(nodes)) throw new Error("El formato del catálogo de nodos no es válido.");
      if (!nodes.length) throw new Error("No hay nodos activos disponibles para asignar.");
      nodes.forEach(function (node) {
        if (node.id === null || node.id === undefined || !node.city_name) {
          throw new Error("El catálogo contiene un nodo sin identificador o ciudad.");
        }
      });

      selects.forEach(function (select) {
        select.textContent = "";
        var placeholder = document.createElement("option");
        placeholder.value = "";
        placeholder.textContent = "Seleccionar nodo";
        select.appendChild(placeholder);
        nodes.forEach(function (node) { addNodeOption(select, node); });
      });
      nodesLoaded = true;
      return null;
    } catch (error) {
      nodeLoadError = error.message;
      selects.forEach(function (select) {
        select.textContent = "";
        var option = document.createElement("option");
        option.value = "";
        option.textContent = "No se pudieron cargar los nodos";
        select.appendChild(option);
      });
      return "No se pudieron cargar los nodos disponibles: " + error.message;
    }
  }

  function updateRoleNodeControls(roleId, nodeId, hasMismatch) {
    var role = element(roleId);
    var isAdmin = role.value === "true";
    var prefix = roleId.indexOf("new-") === 0 ? "new" : "edit";
    var node = element(prefix + "-staff-node");
    var warning = prefix === "edit" ? element("edit-staff-role-warning") : null;

    node.disabled = isAdmin || !nodesLoaded;
    node.required = !isAdmin;
    element(prefix + "-staff-node-required").classList.toggle("d-none", isAdmin);
    if (isAdmin) {
      node.value = "";
    } else if (nodeId !== undefined && nodeId !== null) {
      node.value = String(nodeId);
    }

    if (warning) {
      warning.classList.toggle("d-none", !(isAdmin && hasMismatch));
    }
  }

  function renderStaffDetail(staff) {
    detailStaff = staff;
    setText("detail-staff-name", displayName(staff));
    setText("detail-staff-ci", staff.ci || "No disponible");
    setText("detail-staff-email", staff.email || "Sin correo");
    setText("detail-staff-mobile", staff.primary_mobile || "Sin teléfono");
    setText("detail-staff-city", staff.assigned_city || "Sin nodo asignado");

    var role = element("detail-staff-role");
    role.className = "badge " + (isTrue(staff.is_admin) ? "badge-danger" : "badge-primary");
    role.textContent = isTrue(staff.is_admin) ? "Administrador General" : "Personal de Apoyo";

    var status = element("detail-staff-status");
    status.textContent = isTrue(staff.is_active) ? "Activo" : "Inactivo";
    status.className = isTrue(staff.is_active) ? "text-success font-weight-bold" : "text-muted";

    hideMessage(element("staff-detail-error"));
    showModal("modalStaffDetail");
  }

  function openEdit(staff) {
    if (!nodesLoaded && !isTrue(staff.is_admin)) {
      showMessage(element("staff-feedback"), "No se puede editar un miembro regional sin cargar el catálogo de nodos.");
      element("staff-feedback").className = "alert alert-danger";
      return;
    }

    hideMessage(element("edit-staff-error"));
    element("edit-staff-id").value = staff.staff_id;
    element("edit-staff-first-name").value = staff.first_name || "";
    element("edit-staff-last-name").value = staff.last_name || "";
    element("edit-staff-ci").value = staff.ci || "";
    element("edit-staff-email").value = staff.email || "";
    element("edit-staff-role").value = isTrue(staff.is_admin) ? "true" : "false";
    editHasRoleNodeMismatch = isTrue(staff.is_admin) &&
      staff.node_id !== null && staff.node_id !== undefined;
    updateRoleNodeControls(
      "edit-staff-role",
      isTrue(staff.is_admin) ? null : staff.node_id,
      editHasRoleNodeMismatch
    );
    showModal("modalEditStaff");
  }

  function openDelete(staff) {
    hideMessage(element("delete-staff-error"));
    element("delete-staff-id").value = staff.staff_id;
    setText("delete-staff-name", displayName(staff));
    showModal("modalDeleteStaff");
  }

  function openContacts(staff) {
    if (!window.UserContactsModal) {
      setFeedback("El módulo de contactos no está disponible.", true);
      return;
    }
    window.UserContactsModal.open(staff.staff_id, displayName(staff), function () {
      loadStaff().then(function (error) {
        if (error) setFeedback("No se pudo actualizar el directorio: " + error, true);
      });
    });
  }

  element("staff-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-staff-action]");
    if (!button) return;
    var staff = allStaff.find(function (item) {
      return String(item.staff_id) === button.dataset.staffId;
    });
    if (!staff) return;

    var action = button.dataset.staffAction;
    if (action === "detail") renderStaffDetail(staff);
    if (action === "contacts") openContacts(staff);
    if (action === "edit") openEdit(staff);
    if (action === "delete") openDelete(staff);
  });

  element("staff-detail-contacts-btn").addEventListener("click", function () {
    if (!detailStaff) return;
    hideModal("modalStaffDetail");
    openContacts(detailStaff);
  });

  element("new-staff-role").addEventListener("change", function () {
    updateRoleNodeControls("new-staff-role");
  });

  element("edit-staff-role").addEventListener("change", function () {
    updateRoleNodeControls("edit-staff-role", undefined, editHasRoleNodeMismatch);
  });

  element("new-staff-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("new-staff-error");
    hideMessage(errorBox);
    clearFeedback();

    var isAdmin = element("new-staff-role").value === "true";
    var nodeValue = element("new-staff-node").value;
    if (!isAdmin && (!nodesLoaded || !nodeValue)) {
      showMessage(errorBox, nodeLoadError
        ? "No se pudo cargar el catálogo de nodos: " + nodeLoadError
        : "Selecciona un nodo para el personal regional.");
      return;
    }

    try {
      await requestJson(urls.dataset.createUrl, {
        method: "POST",
        body: JSON.stringify({
          first_name: element("new-staff-first-name").value,
          last_name: element("new-staff-last-name").value,
          ci: element("new-staff-ci").value,
          email: element("new-staff-email").value,
          password: element("new-staff-password").value,
          is_admin: isAdmin,
          node_id: isAdmin ? null : Number(nodeValue),
          primary_mobile: element("new-staff-mobile").value,
          address: element("new-staff-address").value || null,
        }),
      });
      hideModal("modalNewStaff");
      form.reset();
      element("new-staff-role").value = "false";
      updateRoleNodeControls("new-staff-role");
      await refreshAfterMutation("Miembro del staff registrado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  async function refreshAfterMutation(successMessage) {
    var errors = await Promise.all([loadStaff(), loadKpis()]);
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("La operación se completó, pero hubo un error al actualizar la pantalla: " +
        failures.join(" "), true);
      return;
    }
    setFeedback(successMessage, false);
  }

  element("edit-staff-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var errorBox = element("edit-staff-error");
    hideMessage(errorBox);
    clearFeedback();
    var staffId = element("edit-staff-id").value;
    var isAdmin = element("edit-staff-role").value === "true";
    var nodeValue = element("edit-staff-node").value;
    if (!isAdmin && (!nodesLoaded || !nodeValue)) {
      showMessage(errorBox, nodeLoadError
        ? "No se pudo cargar el catálogo de nodos: " + nodeLoadError
        : "Selecciona un nodo para el personal regional.");
      return;
    }

    try {
      await requestJson(staffUrl(staffId), {
        method: "PUT",
        body: JSON.stringify({
          first_name: element("edit-staff-first-name").value,
          last_name: element("edit-staff-last-name").value,
          ci: element("edit-staff-ci").value,
          email: element("edit-staff-email").value,
          is_admin: isAdmin,
          node_id: isAdmin ? null : Number(nodeValue),
        }),
      });
      hideModal("modalEditStaff");
      editHasRoleNodeMismatch = false;
      await refreshAfterMutation("Miembro del staff actualizado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("delete-staff-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-staff-error");
    hideMessage(errorBox);
    clearFeedback();
    var staffId = element("delete-staff-id").value;

    try {
      await requestJson(staffUrl(staffId), { method: "DELETE" });
      hideModal("modalDeleteStaff");
      await refreshAfterMutation("Acceso del miembro de staff retirado correctamente.");
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  Promise.all([loadKpis(), loadStaff(), loadNodes()]).then(function (errors) {
    var failures = errors.filter(Boolean);
    if (failures.length) {
      setFeedback("No se pudo cargar toda la información: " + failures.join(" "), true);
    }
    updateRoleNodeControls("new-staff-role");
  });
})();

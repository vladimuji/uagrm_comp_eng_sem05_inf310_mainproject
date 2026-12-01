(function () {
  "use strict";

  var urls = document.getElementById("payment-method-api-urls");
  if (!urls) return;

  var numberFormatter = new Intl.NumberFormat("es-BO", { maximumFractionDigits: 0 });
  var currencyFormatter = new Intl.NumberFormat("es-BO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  var dataTable = null;

  function element(id) {
    return document.getElementById(id);
  }

  function setText(id, value) {
    var target = element(id);
    if (target) target.textContent = value;
  }

  function setFeedback(message, isError) {
    var feedback = element("payment-method-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("payment-method-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function showMessage(target, message) {
    target.textContent = message;
    target.classList.remove("d-none");
  }

  function hideMessage(target) {
    target.textContent = "";
    target.classList.add("d-none");
  }

  function formatNumber(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function formatCurrency(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) return "No disponible";
    return "Bs. " + currencyFormatter.format(parsed);
  }

  function formatPercentage(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) return "0%";
    return parsed.toFixed(1).replace(/\.0$/, "") + "%";
  }

  function formatDateTime(value) {
    if (!value) return "No disponible";
    var parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return String(value);
    return new Intl.DateTimeFormat("es-BO", {
      dateStyle: "short",
      timeStyle: "short",
    }).format(parsed);
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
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
    return requestJson(urls.dataset.kpisUrl).then(function (kpis) {
      if (!kpis || typeof kpis !== "object") {
        throw new Error("El formato de los KPIs no es válido.");
      }
      setText("payment-method-kpi-active", formatNumber(kpis.active_methods || 0) + " activos");
      setText("payment-method-kpi-digital", formatNumber(kpis.active_digital_methods || 0) + " activos");
      setText("payment-method-kpi-top", kpis.most_used_method || "Sin recaudación");
      setText(
        "payment-method-kpi-top-detail",
        formatCurrency(kpis.most_used_method_amount || 0) +
        " · " + formatPercentage(kpis.most_used_method_percentage) + " del mes"
      );
      setText("payment-method-kpi-total", formatCurrency(kpis.total_collected_this_month || 0));
    }).catch(function (error) {
      setText("payment-method-kpi-active", "No disponible");
      setText("payment-method-kpi-digital", "No disponible");
      setText("payment-method-kpi-top", "No disponible");
      setText("payment-method-kpi-top-detail", error.message);
      setText("payment-method-kpi-total", "No disponible");
      setFeedback("No se pudieron cargar los indicadores: " + error.message, true);
    });
  }

  function activeBadge(isActive) {
    return isActive === true || isActive === 1
      ? '<span class="badge badge-success">Activo</span>'
      : '<span class="badge badge-secondary">Inactivo</span>';
  }

  function addActionButton(cell, label, icon, action, methodId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.dataset.methodAction = action;
    button.dataset.paymentMethodId = String(methodId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function destroyDataTable() {
    if (dataTable) {
      dataTable.destroy();
      dataTable = null;
    }
  }

  function initializeDataTable() {
    if (!window.jQuery || !window.jQuery.fn.DataTable) return;
    destroyDataTable();
    dataTable = window.jQuery("#dataTablePaymentMethods").DataTable({
      language: {
        search: "Buscar método:",
        lengthMenu: "Mostrar _MENU_ registros",
        zeroRecords: "No se encontraron métodos",
        info: "Mostrando _START_ a _END_ de _TOTAL_",
        infoEmpty: "No hay registros",
        paginate: { first: "Primero", last: "Último", next: "Siguiente", previous: "Anterior" },
      },
      order: [[0, "asc"]],
    });
  }

  function renderMethods(rows) {
    var body = element("payment-method-table-body");
    body.textContent = "";
    if (!rows.length) {
      body.innerHTML = '<tr><td colspan="6" class="text-center text-muted">No hay métodos registrados.</td></tr>';
      initializeDataTable();
      return;
    }

    rows.forEach(function (method) {
      var row = document.createElement("tr");
      var idCell = document.createElement("td");
      idCell.className = "text-center font-weight-bold";
      idCell.textContent = String(method.payment_method_id);
      row.appendChild(idCell);

      var nameCell = document.createElement("td");
      nameCell.className = "font-weight-bold text-gray-800";
      nameCell.textContent = method.method_name || "Sin nombre";
      row.appendChild(nameCell);

      var activeCell = document.createElement("td");
      activeCell.className = "text-center";
      activeCell.innerHTML = activeBadge(method.is_active);
      row.appendChild(activeCell);

      [method.created_at, method.updated_at].forEach(function (value) {
        var cell = document.createElement("td");
        cell.textContent = formatDateTime(value);
        row.appendChild(cell);
      });

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver detalle", "fa-eye", "detail", method.payment_method_id, "info");
      addActionButton(actions, "Editar nombre", "fa-pen", "edit", method.payment_method_id, "primary");
      row.appendChild(actions);
      body.appendChild(row);
    });
    initializeDataTable();
  }

  function loadMethods() {
    clearFeedback();
    return requestJson(urls.dataset.listUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de métodos no es válido.");
      renderMethods(rows);
    }).catch(function (error) {
      destroyDataTable();
      element("payment-method-table-body").innerHTML =
        '<tr><td colspan="6" class="text-center text-danger">' + error.message + "</td></tr>";
      setFeedback("No se pudieron cargar los métodos: " + error.message, true);
    });
  }

  function openCreateModal() {
    element("payment-method-id").value = "";
    element("payment-method-name").value = "";
    setText("payment-method-modal-title", "Nuevo Método de Pago");
    hideMessage(element("payment-method-modal-error"));
    showModal("modalPaymentMethod");
  }

  async function openEditModal(methodId) {
    hideMessage(element("payment-method-modal-error"));
    element("payment-method-id").value = String(methodId);
    element("payment-method-name").value = "";
    setText("payment-method-modal-title", "Editar Nombre");
    showModal("modalPaymentMethod");

    try {
      var detail = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, methodId));
      element("payment-method-name").value = detail.method_name || "";
    } catch (error) {
      showMessage(element("payment-method-modal-error"), "No se pudo cargar el método: " + error.message);
    }
  }

  async function openDetail(methodId) {
    hideMessage(element("payment-method-detail-error"));
    element("payment-method-detail-loading").classList.remove("d-none");
    element("payment-method-detail-content").classList.add("d-none");
    showModal("modalPaymentMethodDetail");

    try {
      var detail = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, methodId));
      setText("payment-method-detail-id", detail.payment_method_id);
      setText("payment-method-detail-name", detail.method_name || "Sin nombre");
      setText("payment-method-detail-active", (detail.is_active === true || detail.is_active === 1) ? "Activo" : "Inactivo");
      setText("payment-method-detail-created", formatDateTime(detail.created_at));
      setText("payment-method-detail-updated", formatDateTime(detail.updated_at));
      element("payment-method-detail-loading").classList.add("d-none");
      element("payment-method-detail-content").classList.remove("d-none");
    } catch (error) {
      element("payment-method-detail-loading").classList.add("d-none");
      showMessage(element("payment-method-detail-error"), "No se pudo cargar el detalle: " + error.message);
    }
  }

  element("payment-method-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var methodId = element("payment-method-id").value;
    var name = element("payment-method-name").value.trim();
    var submit = element("payment-method-submit");
    submit.disabled = true;
    hideMessage(element("payment-method-modal-error"));

    try {
      var result = methodId
        ? await requestJson(apiUrl(urls.dataset.detailUrlTemplate, methodId), {
            method: "PUT",
            body: JSON.stringify({ method_name: name }),
          })
        : await requestJson(urls.dataset.listUrl, {
            method: "POST",
            body: JSON.stringify({ method_name: name }),
          });
      hideModal("modalPaymentMethod");
      setFeedback(
        methodId
          ? "Método actualizado correctamente: " + result.method_name + "."
          : "Método creado correctamente: " + result.method_name + ".",
        false
      );
      await Promise.all([loadMethods(), loadKpis()]);
    } catch (error) {
      showMessage(element("payment-method-modal-error"), error.message);
    } finally {
      submit.disabled = false;
    }
  });

  element("payment-method-table-body").addEventListener("click", function (event) {
    var button = event.target.closest("[data-method-action]");
    if (!button) return;
    var methodId = Number(button.dataset.paymentMethodId);
    if (!Number.isInteger(methodId) || methodId <= 0) {
      setFeedback("El ID del método no es válido.", true);
      return;
    }
    if (button.dataset.methodAction === "detail") openDetail(methodId);
    if (button.dataset.methodAction === "edit") openEditModal(methodId);
  });

  var createButton = document.querySelector('[data-target="#modalPaymentMethod"]');
  if (createButton) createButton.addEventListener("click", openCreateModal);

  Promise.all([loadMethods(), loadKpis()]);
})();

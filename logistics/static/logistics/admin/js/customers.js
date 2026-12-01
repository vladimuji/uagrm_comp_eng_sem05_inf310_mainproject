(function () {
  "use strict";

  var urls = document.getElementById("customer-api-urls");
  if (!urls) return;

  var allCustomers = [];
  var detailCustomer = null;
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
    var feedback = element("customer-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("customer-feedback");
    feedback.textContent = "";
    feedback.className = "alert d-none";
  }

  function formatNumber(value) {
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un contador no válido.");
    return numberFormatter.format(parsed);
  }

  function formatCurrency(value) {
    if (value === null || value === undefined || value === "") return "No disponible";
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) return String(value);
    return "Bs. " + currencyFormatter.format(parsed);
  }

  function formatDateTime(value) {
    if (!value) return "No disponible";
    var parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return String(value);
    return new Intl.DateTimeFormat("es-BO", { dateStyle: "short" }).format(parsed);
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function apiUrl(template, id) {
    return template.replace(/0\/$/, String(id) + "/");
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

  function loadKpis() {
    requestJson(urls.dataset.kpisUrl).then(function (data) {
      setText("customer-kpi-total", formatNumber(data.total_customers));
      setText("customer-kpi-points", formatNumber(data.total_loyalty_points) + " pts");
      setText("customer-kpi-active", formatNumber(data.customers_with_active_services) + " Clientes");
      setText("customer-kpi-frequent", formatNumber(data.frequent_customers) + " VIP");
    }).catch(function (error) {
      [
        "customer-kpi-total",
        "customer-kpi-points",
        "customer-kpi-active",
        "customer-kpi-frequent",
      ].forEach(function (id) { setText(id, "No disponible"); });
      setFeedback("No se pudieron cargar los indicadores de clientes: " + error.message, true);
    });
  }

  function renderEmptyRows(message, className) {
    var body = element("customers-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
  }

  function addActionButton(cell, label, icon, action, customerId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + customerId);
    button.dataset.customerAction = action;
    button.dataset.customerId = String(customerId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function renderCustomers(rows) {
    var body = element("customers-rows");
    body.textContent = "";
    if (!rows.length) {
      renderEmptyRows("No se encontraron clientes.");
      setText("customers-count-info", "0 clientes");
      return;
    }

    rows.forEach(function (customer) {
      var row = document.createElement("tr");

      var idCell = document.createElement("td");
      idCell.className = "font-weight-bold";
      idCell.textContent = "#C-" + customer.customer_id;
      row.appendChild(idCell);

      var ciCell = document.createElement("td");
      ciCell.textContent = customer.ci || "No disponible";
      row.appendChild(ciCell);

      var nameCell = document.createElement("td");
      var nameDiv = document.createElement("div");
      nameDiv.className = "font-weight-bold text-gray-800";
      nameDiv.textContent = customer.full_name || "No disponible";
      var emailSmall = document.createElement("small");
      emailSmall.className = "text-muted";
      emailSmall.textContent = customer.email || "Sin correo";
      nameCell.appendChild(nameDiv);
      nameCell.appendChild(emailSmall);
      row.appendChild(nameCell);

      var phonesCell = document.createElement("td");
      if (customer.phone_list) {
        customer.phone_list.split(",").forEach(function (phone) {
          var badge = document.createElement("span");
          badge.className = "badge badge-light border text-dark p-1 mr-1 mb-1 d-inline-block";
          badge.textContent = phone.trim();
          phonesCell.appendChild(badge);
        });
      } else {
        phonesCell.textContent = "Sin teléfono";
      }
      row.appendChild(phonesCell);

      var addressCell = document.createElement("td");
      addressCell.textContent = customer.primary_address || "Sin dirección";
      row.appendChild(addressCell);

      var pointsCell = document.createElement("td");
      pointsCell.className = "text-center";
      var pointsBadge = document.createElement("span");
      pointsBadge.className = "badge badge-warning text-dark font-weight-bold px-2 py-1";
      pointsBadge.textContent = formatNumber(customer.loyalty_points || 0) + " pts";
      pointsCell.appendChild(pointsBadge);
      row.appendChild(pointsCell);

      var servicesCell = document.createElement("td");
      servicesCell.className = "text-center font-weight-bold";
      servicesCell.textContent = formatNumber(customer.service_count || 0);
      row.appendChild(servicesCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver detalle", "fa-eye", "detail", customer.customer_id, "info");
      addActionButton(actions, "Contactos", "fa-address-book", "contacts", customer.customer_id, "primary");
      addActionButton(actions, "Editar", "fa-pen", "edit", customer.customer_id, "warning");
      addActionButton(actions, "Eliminar", "fa-trash", "delete", customer.customer_id, "danger");
      row.appendChild(actions);

      body.appendChild(row);
    });

    setText("customers-count-info", "Mostrando " + numberFormatter.format(rows.length) + " clientes");
  }

  function applySearchFilter() {
    var term = element("customer-search").value.trim().toLocaleLowerCase();
    if (!term) {
      renderCustomers(allCustomers);
      return;
    }
    var filtered = allCustomers.filter(function (c) {
      return [c.full_name, c.ci, c.email, c.phone_list, c.primary_address]
        .some(function (val) {
          return String(val || "").toLocaleLowerCase().indexOf(term) !== -1;
        });
    });
    renderCustomers(filtered);
  }

  async function loadCustomers() {
    clearFeedback();
    renderEmptyRows("Cargando clientes...");
    try {
      var rows = await requestJson(urls.dataset.listUrl);
      if (!Array.isArray(rows)) throw new Error("El formato de clientes no es válido.");
      allCustomers = rows;
      applySearchFilter();
    } catch (error) {
      renderEmptyRows("No se pudieron cargar los clientes: " + error.message, "text-center text-danger py-4");
      setText("customers-count-info", "Error al cargar");
    }
  }

  async function showCustomerDetail(customerId) {
    var errorBox = element("customer-detail-error");
    var content = element("customer-detail-content");
    hideMessage(errorBox);
    content.classList.add("d-none");
    element("customer-detail-loading").classList.remove("d-none");
    showModal("modalViewCustomer");

    try {
      var data = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, customerId));
      var c = data.customer || {};
      detailCustomer = c;

      setText("detail-customer-name", c.full_name || "No disponible");
      var badge = element("detail-customer-badge");
      var isFrequent = c.is_frequent === true || c.is_frequent === 1;
      badge.className = "badge " + (isFrequent ? "badge-warning text-dark" : "badge-secondary");
      badge.textContent = (isFrequent ? "Cliente Frecuente (" : "Cliente Regular (") +
        formatNumber(c.loyalty_points || 0) + " pts)";

      setText("detail-customer-ci", c.ci || "No disponible");
      setText("detail-customer-email", c.email || "Sin correo");

      var mobilesText = (data.mobiles || []).map(function (m) {
        return m.mobile + (m.is_primary ? " (Principal)" : "");
      }).join(" / ");
      setText("detail-customer-mobiles", mobilesText || "Sin teléfonos");

      var addressesText = (data.addresses || []).map(function (a) {
        return a.address + (a.is_primary ? " (Principal)" : "");
      }).join(" | ");
      setText("detail-customer-addresses", addressesText || "Sin direcciones");

      setText("detail-customer-services-count", formatNumber(c.service_count || 0) + " viajes");

      var servicesBody = element("detail-customer-services-rows");
      servicesBody.textContent = "";
      var services = data.services || [];
      if (!services.length) {
        var emptyRow = document.createElement("tr");
        var emptyCell = document.createElement("td");
        emptyCell.colSpan = 6;
        emptyCell.className = "text-center text-muted";
        emptyCell.textContent = "Sin servicios contratados.";
        emptyRow.appendChild(emptyCell);
        servicesBody.appendChild(emptyRow);
      } else {
        services.forEach(function (srv) {
          var tr = document.createElement("tr");
          [
            "#" + srv.service_id,
            formatDateTime(srv.date_time_scheduled || srv.created_at),
            srv.cargo_detail || "",
            (srv.origin || "") + " \u2192 " + (srv.destination || ""),
            formatCurrency(srv.agreed_price),
            srv.status_description || "",
          ].forEach(function (val) {
            var td = document.createElement("td");
            td.textContent = val;
            tr.appendChild(td);
          });
          servicesBody.appendChild(tr);
        });
      }

      element("customer-detail-loading").classList.add("d-none");
      content.classList.remove("d-none");
    } catch (error) {
      element("customer-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar la ficha: " + error.message);
    }
  }

  function openEdit(customer) {
    hideMessage(element("edit-customer-error"));
    element("edit-customer-id").value = customer.customer_id;
    element("edit-customer-first-name").value = customer.first_name || "";
    element("edit-customer-last-name").value = customer.last_name || "";
    element("edit-customer-ci").value = customer.ci || "";
    element("edit-customer-email").value = customer.email || "";
    showModal("modalEditCustomer");
  }

  function openDelete(customer) {
    hideMessage(element("delete-customer-error"));
    element("delete-customer-id").value = customer.customer_id;
    setText("delete-customer-name", customer.full_name || ("#" + customer.customer_id));
    showModal("modalDeleteCustomer");
  }

  function openContacts(customer) {
    if (!window.UserContactsModal) return;
    window.UserContactsModal.open(customer.customer_id, customer.full_name, function () {
      loadCustomers();
    });
  }

  element("customer-search").addEventListener("input", applySearchFilter);

  element("customers-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-customer-action]");
    if (!button) return;
    var customer = allCustomers.find(function (c) {
      return String(c.customer_id) === button.dataset.customerId;
    });
    if (!customer) return;

    var action = button.dataset.customerAction;
    if (action === "detail") showCustomerDetail(customer.customer_id);
    if (action === "contacts") openContacts(customer);
    if (action === "edit") openEdit(customer);
    if (action === "delete") openDelete(customer);
  });

  element("detail-customer-contacts-btn").addEventListener("click", function () {
    if (!detailCustomer || !window.UserContactsModal) return;
    hideModal("modalViewCustomer");
    window.UserContactsModal.open(detailCustomer.customer_id, detailCustomer.full_name, function () {
      loadCustomers();
    });
  });

  element("new-customer-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var errorBox = element("new-customer-error");
    hideMessage(errorBox);
    try {
      await requestJson(urls.dataset.createUrl, {
        method: "POST",
        body: JSON.stringify({
          first_name: element("new-customer-first-name").value,
          last_name: element("new-customer-last-name").value,
          ci: element("new-customer-ci").value,
          email: element("new-customer-email").value || null,
          primary_mobile: element("new-customer-primary-mobile").value,
          secondary_mobile: element("new-customer-secondary-mobile").value || null,
          address: element("new-customer-address").value,
        }),
      });
      hideModal("modalNewCustomer");
      form.reset();
      loadKpis();
      await loadCustomers();
      setFeedback("Cliente registrado correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("edit-customer-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var errorBox = element("edit-customer-error");
    hideMessage(errorBox);
    var customerId = element("edit-customer-id").value;
    try {
      await requestJson(apiUrl(urls.dataset.detailUrlTemplate, customerId), {
        method: "PUT",
        body: JSON.stringify({
          first_name: element("edit-customer-first-name").value,
          last_name: element("edit-customer-last-name").value,
          ci: element("edit-customer-ci").value,
          email: element("edit-customer-email").value || null,
        }),
      });
      hideModal("modalEditCustomer");
      loadKpis();
      await loadCustomers();
      setFeedback("Cliente actualizado correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("delete-customer-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var errorBox = element("delete-customer-error");
    hideMessage(errorBox);
    var customerId = element("delete-customer-id").value;
    try {
      await requestJson(apiUrl(urls.dataset.detailUrlTemplate, customerId), {
        method: "DELETE",
      });
      hideModal("modalDeleteCustomer");
      loadKpis();
      await loadCustomers();
      setFeedback("Cliente dado de baja correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  loadKpis();
  loadCustomers();
})();

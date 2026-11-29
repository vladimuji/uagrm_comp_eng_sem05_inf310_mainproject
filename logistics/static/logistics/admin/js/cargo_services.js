(function () {
  "use strict";

  var urls = document.getElementById("cargo-service-api-urls");
  if (!urls) return;

  var pageNumber = 1;
  var pageSize = 20;
  var listRequestId = 0;
  var serviceStatuses = [];
  var suggestedPrice = null;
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

  function setValue(id, value) {
    element(id).value = value === null || value === undefined ? "" : String(value);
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
    var feedback = element("cargo-service-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("cargo-service-feedback");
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
    if (!Number.isFinite(parsed)) throw new Error("La API devolvió un monto no válido.");
    return "Bs. " + currencyFormatter.format(parsed);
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

  function toDateTimeInput(value) {
    if (!value) return "";
    var parsed = new Date(value);
    if (Number.isNaN(parsed.getTime())) return "";
    function twoDigits(number) {
      return String(number).padStart(2, "0");
    }
    return parsed.getFullYear() + "-" + twoDigits(parsed.getMonth() + 1) + "-" +
      twoDigits(parsed.getDate()) + "T" + twoDigits(parsed.getHours()) + ":" +
      twoDigits(parsed.getMinutes());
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

  function clearAndAddPlaceholder(select, label) {
    select.textContent = "";
    var placeholder = document.createElement("option");
    placeholder.value = "";
    placeholder.textContent = label;
    select.appendChild(placeholder);
  }

  function addOption(select, value, label) {
    var option = document.createElement("option");
    option.value = String(value);
    option.textContent = label;
    select.appendChild(option);
  }

  function fillSelect(selectId, rows, valueField, labelFactory, placeholder) {
    var select = element(selectId);
    clearAndAddPlaceholder(select, placeholder);
    rows.forEach(function (row) {
      addOption(select, row[valueField], labelFactory(row));
    });
  }

  function statusClass(status) {
    var normalized = String(status || "").toLocaleLowerCase();
    if (normalized.indexOf("entreg") !== -1 || normalized.indexOf("complet") !== -1) return "badge-success";
    if (normalized.indexOf("tránsito") !== -1 || normalized.indexOf("transito") !== -1) return "badge-primary";
    if (normalized.indexOf("asign") !== -1) return "badge-warning text-white";
    if (normalized.indexOf("cancel") !== -1) return "badge-danger";
    return "badge-secondary";
  }

  function activeStatuses(rows) {
    return rows.filter(function (row) {
      return row.is_active === true || row.is_active === 1;
    });
  }

  function loadReferenceData() {
    requestJson(urls.dataset.customersUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de clientes no es válido.");
      fillSelect("new-service-customer", rows, "customer_id", function (row) {
        return row.full_name + (row.ci ? " (CI: " + row.ci + ")" : "");
      }, "Seleccionar cliente");
      fillSelect("filter-customer", rows, "customer_id", function (row) {
        return row.full_name;
      }, "Todos los clientes");
    }).catch(function (error) {
      showMessage(element("new-service-error"), "No se pudieron cargar los clientes: " + error.message);
      setFeedback("No se pudieron cargar los clientes para los filtros y el formulario.", true);
    });

    requestJson(urls.dataset.zonesUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de zonas no es válido.");
      fillSelect("new-service-zone", rows, "zone_id", function (row) {
        return row.zone_name + " (" + row.coverage_type + ")";
      }, "Seleccionar zona");
    }).catch(function (error) {
      showMessage(element("new-service-error"), "No se pudieron cargar las zonas: " + error.message);
    });

    requestJson(urls.dataset.typesUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de tipos de carga no es válido.");
      fillSelect("new-service-type", rows, "cargo_type_id", function (row) {
        return row.cargo_type;
      }, "Seleccionar tipo de carga");
    }).catch(function (error) {
      showMessage(element("new-service-error"), "No se pudieron cargar los tipos de carga: " + error.message);
    });

    requestJson(urls.dataset.statusesUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de estados no es válido.");
      serviceStatuses = activeStatuses(rows);
      fillSelect("filter-status", serviceStatuses, "status_id", function (row) {
        return row.status_name;
      }, "Todos los estados");
      fillSelect("change-service-status-select", serviceStatuses, "status_id", function (row) {
        return row.status_name;
      }, "Seleccionar estado");
    }).catch(function (error) {
      setFeedback("No se pudieron cargar los estados: " + error.message, true);
    });

    requestJson(urls.dataset.nodesUrl).then(function (payload) {
      if (!payload || !Array.isArray(payload.nodes)) {
        throw new Error("El formato de nodos no es válido.");
      }
      var listedNodes = payload.nodes.filter(function (node) {
        return node.listed === true || node.listed === 1;
      });
      var label = function (node) {
        return node.city_name + (node.state ? " — " + node.state : "");
      };
      fillSelect("new-service-origin-node", listedNodes, "id", label, "Seleccionar ciudad");
      fillSelect("new-service-destination-node", listedNodes, "id", label, "Seleccionar ciudad");
    }).catch(function (error) {
      showMessage(element("new-service-error"), "No se pudieron cargar las ciudades de referencia: " + error.message);
    });
  }

  function loadKpis() {
    requestJson(urls.dataset.kpisUrl).then(function (data) {
      setText("cargo-kpi-total", formatNumber(data.total_services));
      setText("cargo-kpi-transit", formatNumber(data.in_transit));
      setText("cargo-kpi-pending", formatNumber(data.pending_unassigned));
      setText("cargo-kpi-delivered", formatNumber(data.delivered));
    }).catch(function (error) {
      ["cargo-kpi-total", "cargo-kpi-transit", "cargo-kpi-pending", "cargo-kpi-delivered"]
        .forEach(function (id) { setText(id, "No disponible"); });
      setFeedback("No se pudieron cargar los indicadores: " + error.message, true);
    });
  }

  function addButton(cell, label, icon, action, serviceId, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + serviceId);
    button.dataset.serviceAction = action;
    button.dataset.serviceId = String(serviceId);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function appendTextCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value === null || value === undefined || value === ""
      ? "No disponible"
      : String(value);
    row.appendChild(cell);
    return cell;
  }

  function appendStackedCell(row, main, secondary) {
    var cell = document.createElement("td");
    appendStackedContent(cell, main, secondary);
    row.appendChild(cell);
  }

  function appendStackedContent(cell, main, secondary) {
    var primary = document.createElement("div");
    primary.className = "font-weight-bold text-gray-800";
    primary.textContent = main || "No disponible";
    var sub = document.createElement("small");
    sub.className = "text-muted d-block";
    sub.textContent = secondary || "";
    cell.appendChild(primary);
    cell.appendChild(sub);
  }

  function renderServiceRows(rows) {
    var body = element("cargo-services-rows");
    body.textContent = "";
    rows.forEach(function (service) {
      var row = document.createElement("tr");
      appendTextCell(row, "#" + service.service_id, "font-weight-bold");
      appendTextCell(row, formatDateTime(service.date_time_scheduled));
      appendStackedCell(row, service.customer_name, service.customer_phone);
      appendTextCell(row, service.cargo_detail);

      var routeCell = document.createElement("td");
      appendStackedContent(routeCell, service.origin, "Origen");
      appendStackedContent(routeCell, service.destination, "Destino");
      row.appendChild(routeCell);

      var driverName = service.driver_name || "Sin asignar";
      var vehicle = service.vehicle_plate
        ? service.vehicle_plate + " (" + [service.vehicle_brand, service.vehicle_model].filter(Boolean).join(" ") + ")"
        : "Sin vehículo";
      appendStackedCell(row, driverName, vehicle);
      appendTextCell(row, formatCurrency(service.agreed_price), "font-weight-bold text-success");

      var statusCell = document.createElement("td");
      var badge = document.createElement("span");
      badge.className = "badge px-2 py-1 " + statusClass(service.status_description);
      badge.textContent = service.status_description || "No disponible";
      statusCell.appendChild(badge);
      row.appendChild(statusCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addButton(actions, "Ver detalle", "fa-eye", "detail", service.service_id, "info");
      addButton(actions, "Editar", "fa-pen", "edit", service.service_id, "warning");
      addButton(
        actions,
        service.driver_id ? "Cambiar conductor" : "Asignar conductor",
        "fa-user-check",
        "assign",
        service.service_id,
        service.driver_id ? "secondary" : "primary"
      );
      addButton(actions, "Cambiar estado", "fa-exchange-alt", "status", service.service_id, "danger");
      row.appendChild(actions);
      body.appendChild(row);
    });
  }

  function renderEmptyRows(message, className) {
    var body = element("cargo-services-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 9;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
  }

  function filterValues() {
    return {
      date_from: element("filter-date-from").value,
      date_to: element("filter-date-to").value,
      customer_id: element("filter-customer").value,
      status_id: element("filter-status").value,
      driver_id: element("filter-driver").value,
    };
  }

  async function loadServiceRows() {
    var requestId = ++listRequestId;
    clearFeedback();
    renderEmptyRows("Cargando servicios...");
    element("cargo-services-previous").disabled = true;
    element("cargo-services-next").disabled = true;
    var filters = filterValues();
    if (filters.date_from && filters.date_to && filters.date_from > filters.date_to) {
      renderEmptyRows("La fecha inicial no puede ser posterior a la fecha final.", "text-center text-danger py-4");
      setText("cargo-services-page-info", "Filtros inválidos");
      return;
    }
    if (
      filters.driver_id &&
      (!Number.isInteger(Number(filters.driver_id)) || Number(filters.driver_id) <= 0)
    ) {
      renderEmptyRows("El ID del conductor debe ser un entero positivo.", "text-center text-danger py-4");
      setText("cargo-services-page-info", "Filtros inválidos");
      return;
    }

    var query = new URLSearchParams();
    Object.keys(filters).forEach(function (key) {
      if (filters[key]) query.set(key, filters[key]);
    });
    query.set("page", String(pageNumber));
    query.set("page_size", String(pageSize));

    try {
      var data = await requestJson(urls.dataset.listUrl + "?" + query.toString());
      if (requestId !== listRequestId) return;
      if (!data || !Array.isArray(data.results)) {
        throw new Error("La API devolvió un listado con formato no válido.");
      }
      renderServiceRows(data.results);
      var total = data.total_rows === null || data.total_rows === undefined
        ? 0
        : Number(data.total_rows);
      if (!Number.isFinite(total) || total < 0) {
        throw new Error("La API devolvió un total de filas no válido.");
      }
      var firstRow = total === 0 ? 0 : (pageNumber - 1) * pageSize + 1;
      var lastRow = Math.min(pageNumber * pageSize, total);
      setText("cargo-services-page-info", "Mostrando " + numberFormatter.format(firstRow) +
        "–" + numberFormatter.format(lastRow) + " de " + numberFormatter.format(total) + " servicios");
      element("cargo-services-previous").disabled = pageNumber <= 1;
      element("cargo-services-next").disabled = pageNumber * pageSize >= total;
    } catch (error) {
      if (requestId !== listRequestId) return;
      renderEmptyRows("No se pudieron cargar los servicios: " + error.message, "text-center text-danger py-4");
      setText("cargo-services-page-info", "Error al cargar");
      element("cargo-services-previous").disabled = pageNumber <= 1;
      element("cargo-services-next").disabled = true;
    }
  }

  function selectedStatusId(name) {
    var normalized = name.toLocaleLowerCase();
    var match = serviceStatuses.find(function (status) {
      return status.status_name.toLocaleLowerCase() === normalized;
    });
    return match ? String(match.status_id) : "";
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  async function showServiceDetail(serviceId) {
    var errorBox = element("service-detail-error");
    var content = element("service-detail-content");
    hideMessage(errorBox);
    content.classList.add("d-none");
    element("service-detail-loading").classList.remove("d-none");
    showModal("modalServiceDetail");
    try {
      var detail = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, serviceId));
      setText("modalServiceDetailLabel", "Ficha del Servicio #" + detail.service_id);
      setText("detail-cargo-detail", detail.cargo_detail || "No disponible");
      setText("detail-customer", detail.customer_name || "No disponible");
      setText("detail-customer-ci", detail.customer_ci ? "(C.I. " + detail.customer_ci + ")" : "");
      setText("detail-customer-phone", detail.customer_phone || "No disponible");
      setText("detail-zone", detail.zone_name || "No disponible");
      setText("detail-status", "Estado: " + (detail.status_description || "No disponible"));
      element("detail-status").className = "badge px-3 py-2 font-weight-bold h6 " + statusClass(detail.status_description);
      setText("detail-price", "Precio: " + formatCurrency(detail.agreed_price));
      setText("detail-scheduled", "Programado: " + formatDateTime(detail.date_time_scheduled));
      setText("detail-origin", detail.origin || "No disponible");
      setText("detail-destination", detail.destination || "No disponible");
      setText("detail-driver", detail.driver_name || "Sin asignar");
      setText("detail-license", detail.driver_license ? "Licencia: " + detail.driver_license : "");
      var vehicle = detail.vehicle_plate
        ? detail.vehicle_plate + " (" + [detail.vehicle_brand, detail.vehicle_model].filter(Boolean).join(" ") +
          (detail.vehicle_capacity ? " - Capacidad: " + detail.vehicle_capacity : "") + ")"
        : "Sin vehículo asignado";
      setText("detail-vehicle", "Vehículo: " + vehicle);
      var fullyPaid = detail.is_fully_paid === true || detail.is_fully_paid === 1;
      setText("detail-paid-state", fullyPaid ? "Pagado completamente" : "Saldo pendiente");
      element("detail-paid-state").className = "h5 font-weight-bold mb-0 " + (fullyPaid ? "text-success" : "text-warning");
      setText("detail-paid", formatCurrency(detail.total_paid));
      setText("detail-balance", formatCurrency(detail.balance));
      element("service-detail-loading").classList.add("d-none");
      content.classList.remove("d-none");
    } catch (error) {
      element("service-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar el detalle: " + error.message);
    }
  }

  function openEdit(service) {
    hideMessage(element("edit-service-error"));
    setValue("edit-service-id", service.service_id);
    element("edit-service-detail").value = service.cargo_detail || "";
    element("edit-service-scheduled").value = toDateTimeInput(service.date_time_scheduled);
    element("edit-service-price").value = service.agreed_price === null ? "" : service.agreed_price;
    showModal("modalEditService");
  }

  function openStatusChange(service) {
    hideMessage(element("change-service-status-error"));
    setValue("change-status-service-id", service.service_id);
    var select = element("change-service-status-select");
    select.value = String(service.status_id);
    showModal("modalChangeServiceStatus");
  }

  function loadAvailableDrivers(selectId, dateTime, emptyLabel) {
    var select = element(selectId);
    select.disabled = true;
    clearAndAddPlaceholder(select, dateTime ? "Cargando conductores disponibles..." : emptyLabel);
    if (!dateTime) return Promise.resolve([]);

    var query = new URLSearchParams({ date_time: dateTime });
    return requestJson(urls.dataset.availableDriversUrl + "?" + query.toString()).then(function (drivers) {
      if (!Array.isArray(drivers)) throw new Error("El formato de conductores disponibles no es válido.");
      clearAndAddPlaceholder(select, emptyLabel);
      drivers.forEach(function (driver) {
        addOption(
          select,
          driver.driver_id,
          driver.driver_name + " — " + driver.plate + " (" + driver.brand + " " + driver.model + ")"
        );
      });
      select.disabled = drivers.length === 0;
      return drivers;
    }).catch(function (error) {
      clearAndAddPlaceholder(select, "No se pudieron cargar conductores");
      select.disabled = true;
      throw error;
    });
  }

  function openAssign(service) {
    hideMessage(element("assign-driver-error"));
    setValue("assign-service-id", service.service_id);
    setValue("assign-service-date", service.date_time_scheduled || "");
    showModal("modalAssignDriver");
    loadAvailableDrivers(
      "assign-driver-select",
      service.date_time_scheduled,
      "Seleccionar conductor"
    ).then(function (drivers) {
      if (drivers.length === 0) {
        showMessage(element("assign-driver-error"), "No hay conductores disponibles para la fecha programada.");
      }
    }).catch(function (error) {
      showMessage(element("assign-driver-error"), "No se pudieron cargar conductores: " + error.message);
    });
  }

  async function submitMutation(url, method, payload, errorBox, successMessage, modalId) {
    hideMessage(errorBox);
    try {
      await requestJson(url, {
        method: method,
        body: JSON.stringify(payload),
      });
      if (modalId) hideModal(modalId);
      setFeedback(successMessage, false);
      pageNumber = 1;
      loadKpis();
      await loadServiceRows();
      setFeedback(successMessage, false);
      return true;
    } catch (error) {
      showMessage(errorBox, error.message);
      return false;
    }
  }

  function suggestPrice() {
    var originNode = element("new-service-origin-node").value;
    var destinationNode = element("new-service-destination-node").value;
    var result = element("suggested-service-price");
    var applyButton = element("apply-suggested-service-price");
    applyButton.classList.add("d-none");
    suggestedPrice = null;
    if (!originNode || !destinationNode) {
      result.textContent = "Selecciona ambas ciudades para solicitar una sugerencia.";
      return;
    }
    if (originNode === destinationNode) {
      result.textContent = "Las ciudades de origen y destino deben ser distintas.";
      return;
    }
    result.textContent = "Calculando sugerencia...";
    var query = new URLSearchParams({
      origin_node: originNode,
      destination_node: destinationNode,
    });
    requestJson(urls.dataset.suggestPriceUrl + "?" + query.toString()).then(function (payload) {
      if (payload.suggested_price === null || payload.suggested_price === undefined) {
        result.textContent = "No hay un precio sugerido disponible para estas ciudades.";
        return;
      }
      var parsed = Number(payload.suggested_price);
      if (!Number.isFinite(parsed)) throw new Error("El precio sugerido no es válido.");
      suggestedPrice = parsed;
      result.textContent = "Precio sugerido por la base de datos: " + formatCurrency(parsed);
      applyButton.classList.remove("d-none");
    }).catch(function (error) {
      result.textContent = "No se pudo calcular la sugerencia: " + error.message;
    });
  }

  element("cargo-service-filters").addEventListener("submit", function (event) {
    event.preventDefault();
    pageNumber = 1;
    loadServiceRows();
  });

  element("clear-cargo-filters").addEventListener("click", function () {
    element("cargo-service-filters").reset();
    pageNumber = 1;
    loadServiceRows();
  });

  element("cargo-services-page-size").addEventListener("change", function (event) {
    pageSize = Number(event.target.value);
    pageNumber = 1;
    loadServiceRows();
  });

  element("cargo-services-previous").addEventListener("click", function () {
    if (pageNumber > 1) {
      pageNumber -= 1;
      loadServiceRows();
    }
  });

  element("cargo-services-next").addEventListener("click", function () {
    pageNumber += 1;
    loadServiceRows();
  });

  element("cargo-services-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-service-action]");
    if (!button) return;
    var service = currentRows.find(function (row) {
      return String(row.service_id) === button.dataset.serviceId;
    });
    if (!service) return;
    if (button.dataset.serviceAction === "detail") showServiceDetail(service.service_id);
    if (button.dataset.serviceAction === "edit") openEdit(service);
    if (button.dataset.serviceAction === "assign") openAssign(service);
    if (button.dataset.serviceAction === "status") openStatusChange(service);
  });

  var currentRows = [];
  var renderRows = renderServiceRows;
  renderServiceRows = function (rows) {
    currentRows = rows;
    renderRows(rows);
  };

  document.querySelectorAll("[data-quick-status]").forEach(function (link) {
    link.addEventListener("click", function (event) {
      event.preventDefault();
      element("filter-status").value = link.dataset.quickStatus
        ? selectedStatusId(link.dataset.quickStatus)
        : "";
      pageNumber = 1;
      loadServiceRows();
    });
  });

  element("new-service-scheduled").addEventListener("change", function (event) {
    loadAvailableDrivers(
      "new-service-driver",
      event.target.value,
      "Dejar pendiente de asignación"
    ).catch(function (error) {
      showMessage(element("new-service-error"), "No se pudieron cargar conductores: " + error.message);
    });
  });

  element("new-service-form").addEventListener("submit", function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    var driverId = element("new-service-driver").value;
    submitMutation(
      urls.dataset.createUrl,
      "POST",
      {
        customer_id: element("new-service-customer").value,
        zone_id: element("new-service-zone").value,
        cargo_type_id: element("new-service-type").value,
        cargo_detail: element("new-service-detail").value,
        origin: element("new-service-origin").value,
        destination: element("new-service-destination").value,
        date_time_scheduled: element("new-service-scheduled").value,
        agreed_price: element("new-service-price").value,
        driver_id: driverId || null,
      },
      element("new-service-error"),
      "Servicio registrado correctamente.",
      "modalNewService"
    ).then(function (succeeded) {
      if (!succeeded) return;
      form.reset();
      suggestedPrice = null;
      element("suggested-service-price").textContent = "";
      element("apply-suggested-service-price").classList.add("d-none");
      clearAndAddPlaceholder(element("new-service-driver"), "Selecciona fecha y hora primero");
      element("new-service-driver").disabled = true;
    });
  });

  element("apply-suggested-service-price").addEventListener("click", function () {
    if (suggestedPrice !== null) element("new-service-price").value = suggestedPrice.toFixed(2);
  });

  element("suggest-service-price").addEventListener("click", suggestPrice);

  element("edit-service-form").addEventListener("submit", function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var serviceId = element("edit-service-id").value;
    submitMutation(
      apiUrl(urls.dataset.detailUrlTemplate, serviceId),
      "PUT",
      {
        cargo_detail: element("edit-service-detail").value,
        date_time_scheduled: element("edit-service-scheduled").value,
        agreed_price: element("edit-service-price").value,
      },
      element("edit-service-error"),
      "Servicio actualizado correctamente.",
      "modalEditService"
    );
  });

  element("assign-driver-form").addEventListener("submit", function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    if (!element("assign-driver-select").value) {
      showMessage(element("assign-driver-error"), "Selecciona un conductor disponible.");
      return;
    }
    var serviceId = element("assign-service-id").value;
    submitMutation(
      apiUrl(urls.dataset.assignUrlTemplate, serviceId),
      "POST",
      { driver_id: element("assign-driver-select").value },
      element("assign-driver-error"),
      "Conductor asignado correctamente.",
      "modalAssignDriver"
    );
  });

  element("change-service-status-form").addEventListener("submit", function (event) {
    event.preventDefault();
    if (!event.currentTarget.reportValidity()) return;
    var serviceId = element("change-status-service-id").value;
    submitMutation(
      apiUrl(urls.dataset.statusUrlTemplate, serviceId),
      "POST",
      { new_status: element("change-service-status-select").value },
      element("change-service-status-error"),
      "Estado del servicio actualizado correctamente.",
      "modalChangeServiceStatus"
    );
  });

  loadReferenceData();
  loadKpis();
  loadServiceRows();
})();

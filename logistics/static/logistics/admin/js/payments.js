(function () {
  "use strict";

  var urls = document.getElementById("payment-api-urls");
  if (!urls) return;

  var listRequestId = 0;
  var servicesWithBalance = [];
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
    var feedback = element("payment-feedback");
    feedback.className = "alert " + (isError ? "alert-danger" : "alert-success");
    feedback.textContent = message;
  }

  function clearFeedback() {
    var feedback = element("payment-feedback");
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

  function currentLocalDateTimeInput() {
    var now = new Date();
    function twoDigits(number) {
      return String(number).padStart(2, "0");
    }
    return now.getFullYear() + "-" + twoDigits(now.getMonth() + 1) + "-" +
      twoDigits(now.getDate()) + "T" + twoDigits(now.getHours()) + ":" +
      twoDigits(now.getMinutes());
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

  function activeMethods(rows) {
    return rows.filter(function (row) {
      return row.is_active === true || row.is_active === 1 || row.is_active === undefined;
    });
  }

  function methodBadgeClass(methodName) {
    var normalized = String(methodName || "").toLocaleLowerCase();
    if (normalized.indexOf("efectivo") !== -1) return "badge-success";
    if (normalized.indexOf("qr") !== -1) return "badge-primary";
    if (normalized.indexOf("transfer") !== -1) return "badge-info";
    return "badge-secondary";
  }

  function loadKpis() {
    requestJson(urls.dataset.revenueVariationUrl).then(function (data) {
      setText("payment-kpi-revenue", formatCurrency(data.current_revenue));
      var variationEl = element("payment-kpi-revenue-variation");
      var pct = formatPercentage(data.variation_percentage);
      if (data.direction === "sube") {
        variationEl.className = "text-xs text-success font-weight-bold";
        variationEl.textContent = "+" + pct + " vs mes previo";
      } else if (data.direction === "baja") {
        variationEl.className = "text-xs text-danger font-weight-bold";
        variationEl.textContent = pct + " vs mes previo";
      } else {
        variationEl.className = "text-xs text-muted font-weight-bold";
        variationEl.textContent = "Sin variación vs mes previo";
      }
    }).catch(function (error) {
      setText("payment-kpi-revenue", "No disponible");
      setText("payment-kpi-revenue-variation", "No disponible");
      setFeedback("No se pudo cargar la recaudación mensual: " + error.message, true);
    });

    requestJson(urls.dataset.kpisByMethodUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de KPIs por método no es válido.");
      var qrRow = rows.find(function (row) { return row.payment_group === "QR/Banco"; });
      var cashRow = rows.find(function (row) { return row.payment_group === "Efectivo"; });
      setText("payment-kpi-qr", qrRow ? formatCurrency(qrRow.total_amount) : formatCurrency(0));
      setText("payment-kpi-qr-pct", (qrRow ? formatPercentage(qrRow.percentage) : "0%") + " del total recaudado");
      setText("payment-kpi-cash", cashRow ? formatCurrency(cashRow.total_amount) : formatCurrency(0));
      setText("payment-kpi-cash-pct", (cashRow ? formatPercentage(cashRow.percentage) : "0%") + " del total recaudado");
    }).catch(function () {
      setText("payment-kpi-qr", "No disponible");
      setText("payment-kpi-qr-pct", "No disponible");
      setText("payment-kpi-cash", "No disponible");
      setText("payment-kpi-cash-pct", "No disponible");
    });

    requestJson(urls.dataset.pendingBalancesUrl).then(function (data) {
      setText("payment-kpi-pending", formatCurrency(data.total_pending));
      var count = formatNumber(data.services_with_balance);
      setText("payment-kpi-pending-count", count + " fletes por liquidar");
    }).catch(function () {
      setText("payment-kpi-pending", "No disponible");
      setText("payment-kpi-pending-count", "No disponible");
    });
  }

  function loadServicesWithBalance() {
    return requestJson(urls.dataset.servicesWithBalanceUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de servicios con saldo no es válido.");
      servicesWithBalance = rows;
      fillSelect(
        "new-payment-service",
        rows,
        "service_id",
        function (row) {
          var customer = row.customer_name || "Cliente";
          return "#" + row.service_id + " - " + customer +
            " (Precio: " + formatCurrency(row.agreed_price) +
            " | Resta: " + formatCurrency(row.balance) + ")";
        },
        rows.length ? "-- Seleccionar Servicio con Saldo Pendiente --" : "No hay servicios con saldo pendiente"
      );
      element("new-payment-balance-hint").textContent = "No puede superar el saldo pendiente del flete.";
    }).catch(function (error) {
      clearAndAddPlaceholder(element("new-payment-service"), "No se pudieron cargar los servicios");
      showMessage(element("new-payment-error"), "No se pudieron cargar servicios con saldo: " + error.message);
    });
  }

  function loadReferenceData() {
    requestJson(urls.dataset.customersUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de clientes no es válido.");
      fillSelect("filter-payment-customer", rows, "customer_id", function (row) {
        return row.full_name;
      }, "Todos los clientes");
    }).catch(function (error) {
      setFeedback("No se pudieron cargar los clientes para filtrar: " + error.message, true);
    });

    requestJson(urls.dataset.methodsUrl).then(function (rows) {
      if (!Array.isArray(rows)) throw new Error("El formato de métodos de pago no es válido.");
      var methods = activeMethods(rows);
      fillSelect("filter-payment-method", methods, "payment_method_id", function (row) {
        return row.method_name;
      }, "Todos los métodos");
      fillSelect("new-payment-method", methods, "payment_method_id", function (row) {
        return row.method_name;
      }, "Seleccionar método");
    }).catch(function (error) {
      showMessage(element("new-payment-error"), "No se pudieron cargar los métodos de pago: " + error.message);
    });

    loadServicesWithBalance();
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

  function renderEmptyRows(message, className) {
    var body = element("payments-rows");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = document.createElement("td");
    cell.colSpan = 8;
    cell.className = className || "text-center text-muted py-4";
    cell.textContent = message;
    row.appendChild(cell);
    body.appendChild(row);
  }

  function addActionButton(cell, label, icon, action, receiptNumber, color) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "btn btn-" + color + " btn-circle btn-sm mr-1";
    button.title = label;
    button.setAttribute("aria-label", label + " #" + receiptNumber);
    button.dataset.paymentAction = action;
    button.dataset.receiptNumber = String(receiptNumber);
    var glyph = document.createElement("i");
    glyph.className = "fas " + icon;
    button.appendChild(glyph);
    cell.appendChild(button);
  }

  function renderReceipts(rows) {
    var body = element("payments-rows");
    body.textContent = "";
    if (rows.length === 0) {
      renderEmptyRows("No se encontraron recibos de pago.");
      return;
    }

    rows.forEach(function (receipt) {
      var row = document.createElement("tr");
      appendTextCell(row, "#" + receipt.receipt_number, "font-weight-bold text-primary");
      appendTextCell(row, formatDateTime(receipt.date_time));

      var serviceCell = document.createElement("td");
      var serviceStrong = document.createElement("strong");
      serviceStrong.className = "text-gray-800";
      serviceStrong.textContent = "#" + receipt.cargo_service_id;
      var serviceDetail = document.createElement("small");
      serviceDetail.className = "text-muted d-block";
      serviceDetail.textContent = receipt.cargo_detail || "";
      serviceCell.appendChild(serviceStrong);
      serviceCell.appendChild(serviceDetail);
      row.appendChild(serviceCell);

      appendTextCell(row, receipt.customer_name || "No disponible");

      var methodCell = document.createElement("td");
      var methodBadge = document.createElement("span");
      methodBadge.className = "badge px-2 py-1 " + methodBadgeClass(receipt.method_name);
      methodBadge.textContent = receipt.method_name || "No disponible";
      methodCell.appendChild(methodBadge);
      row.appendChild(methodCell);

      appendTextCell(row, formatCurrency(receipt.amount), "font-weight-bold text-success");

      var settlementCell = document.createElement("td");
      var fullyPaid = receipt.service_fully_paid === true || receipt.service_fully_paid === 1;
      var settlementBadge = document.createElement("span");
      settlementBadge.className = "badge px-2 py-1 " + (fullyPaid ? "badge-success" : "badge-warning text-white");
      settlementBadge.textContent = fullyPaid ? "Cancelado 100%" : "Saldo pendiente";
      settlementCell.appendChild(settlementBadge);
      if (!fullyPaid && receipt.service_balance !== null && receipt.service_balance !== undefined) {
        var balanceNote = document.createElement("small");
        balanceNote.className = "text-danger d-block font-weight-bold";
        balanceNote.textContent = "Resta " + formatCurrency(receipt.service_balance);
        settlementCell.appendChild(balanceNote);
      }
      row.appendChild(settlementCell);

      var actions = document.createElement("td");
      actions.className = "text-center text-nowrap";
      addActionButton(actions, "Ver Recibo Digital", "fa-receipt", "detail", receipt.receipt_number, "info");
      addActionButton(actions, "Imprimir Comprobante", "fa-print", "print", receipt.receipt_number, "secondary");
      row.appendChild(actions);

      body.appendChild(row);
    });
  }

  function filterValues() {
    return {
      date_from: element("filter-payment-date-from").value,
      date_to: element("filter-payment-date-to").value,
      customer_id: element("filter-payment-customer").value,
      payment_method: element("filter-payment-method").value,
      cargo_service_id: element("filter-payment-service").value,
    };
  }

  async function loadReceipts() {
    var requestId = ++listRequestId;
    clearFeedback();
    renderEmptyRows("Cargando recibos de pago...");
    var filters = filterValues();

    if (filters.date_from && filters.date_to && filters.date_from > filters.date_to) {
      renderEmptyRows("La fecha inicial no puede ser posterior a la fecha final.", "text-center text-danger py-4");
      setText("payments-count-info", "Filtros inválidos");
      return;
    }
    if (
      filters.cargo_service_id &&
      (!Number.isInteger(Number(filters.cargo_service_id)) || Number(filters.cargo_service_id) <= 0)
    ) {
      renderEmptyRows("El ID de servicio debe ser un entero positivo.", "text-center text-danger py-4");
      setText("payments-count-info", "Filtros inválidos");
      return;
    }

    var query = new URLSearchParams();
    Object.keys(filters).forEach(function (key) {
      if (filters[key]) query.set(key, filters[key]);
    });
    var queryString = query.toString();
    var targetUrl = urls.dataset.listUrl + (queryString ? "?" + queryString : "");

    try {
      var rows = await requestJson(targetUrl);
      if (requestId !== listRequestId) return;
      if (!Array.isArray(rows)) {
        throw new Error("La API devolvió un listado de recibos con formato no válido.");
      }
      renderReceipts(rows);
      setText("payments-count-info", "Mostrando " + numberFormatter.format(rows.length) + " recibos");
    } catch (error) {
      if (requestId !== listRequestId) return;
      renderEmptyRows("No se pudieron cargar los recibos: " + error.message, "text-center text-danger py-4");
      setText("payments-count-info", "Error al cargar");
    }
  }

  function showModal(id) {
    window.jQuery("#" + id).modal("show");
  }

  function hideModal(id) {
    window.jQuery("#" + id).modal("hide");
  }

  async function showReceiptDetail(receiptNumber, autoPrint) {
    var errorBox = element("receipt-detail-error");
    var content = element("receipt-detail-content");
    hideMessage(errorBox);
    content.classList.add("d-none");
    element("receipt-detail-loading").classList.remove("d-none");
    showModal("modalReceiptDetail");

    try {
      var detail = await requestJson(apiUrl(urls.dataset.detailUrlTemplate, receiptNumber));
      setText("receipt-detail-number", "RECIBO N° " + detail.receipt_number);
      setText("receipt-detail-datetime", formatDateTime(detail.date_time));
      setText("receipt-detail-customer", detail.customer_name || "No disponible");
      setText("receipt-detail-ci", detail.customer_ci || "No registrado");
      setText(
        "receipt-detail-service",
        "Flete #" + detail.cargo_service_id + (detail.cargo_detail ? " (" + detail.cargo_detail + ")" : "")
      );
      var methodBadge = element("receipt-detail-method");
      methodBadge.className = "badge " + methodBadgeClass(detail.method_name);
      methodBadge.textContent = detail.method_name || "No disponible";
      setText("receipt-detail-voucher", detail.voucher_details || "Sin observación");
      setText("receipt-detail-amount", formatCurrency(detail.amount));
      setText(
        "receipt-detail-totals",
        "Acordado: " + formatCurrency(detail.agreed_price) +
          " | Pagado: " + formatCurrency(detail.service_total_paid) +
          " | Saldo: " + formatCurrency(detail.service_balance)
      );
      var fullyPaid = detail.service_fully_paid === true || detail.service_fully_paid === 1;
      setText(
        "receipt-detail-status",
        fullyPaid
          ? "Estado del servicio: Cancelado en su totalidad"
          : "Estado del servicio: Saldo pendiente (" + formatCurrency(detail.service_balance) + ")"
      );

      element("receipt-detail-loading").classList.add("d-none");
      content.classList.remove("d-none");
      if (autoPrint) window.print();
    } catch (error) {
      element("receipt-detail-loading").classList.add("d-none");
      showMessage(errorBox, "No se pudo cargar el recibo: " + error.message);
    }
  }

  element("payment-filters").addEventListener("submit", function (event) {
    event.preventDefault();
    loadReceipts();
  });

  element("clear-payment-filters").addEventListener("click", function () {
    element("payment-filters").reset();
    loadReceipts();
  });

  element("payments-rows").addEventListener("click", function (event) {
    var button = event.target.closest("[data-payment-action]");
    if (!button) return;
    var receiptNumber = button.dataset.receiptNumber;
    if (!receiptNumber) return;
    showReceiptDetail(receiptNumber, button.dataset.paymentAction === "print");
  });

  element("new-payment-service").addEventListener("change", function (event) {
    var selected = servicesWithBalance.find(function (row) {
      return String(row.service_id) === event.target.value;
    });
    if (!selected) {
      element("new-payment-balance-hint").textContent = "No puede superar el saldo pendiente del flete.";
      return;
    }
    element("new-payment-balance-hint").textContent =
      "Saldo pendiente actual: " + formatCurrency(selected.balance);
  });

  window.jQuery("#modalNewPayment").on("show.bs.modal", function () {
    hideMessage(element("new-payment-error"));
    if (!element("new-payment-datetime").value) {
      element("new-payment-datetime").value = currentLocalDateTimeInput();
    }
  });

  element("new-payment-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;

    var errorBox = element("new-payment-error");
    hideMessage(errorBox);
    try {
      await requestJson(urls.dataset.createUrl, {
        method: "POST",
        body: JSON.stringify({
          cargo_service_id: element("new-payment-service").value,
          payment_method: element("new-payment-method").value,
          amount: element("new-payment-amount").value,
          date_time: element("new-payment-datetime").value,
          voucher_details: element("new-payment-voucher").value,
        }),
      });
      hideModal("modalNewPayment");
      form.reset();
      setFeedback("Pago registrado y recibo emitido correctamente.", false);
      loadKpis();
      loadServicesWithBalance();
      await loadReceipts();
      setFeedback("Pago registrado y recibo emitido correctamente.", false);
    } catch (error) {
      showMessage(errorBox, error.message);
    }
  });

  element("print-payments-summary").addEventListener("click", function (event) {
    event.preventDefault();
    window.print();
  });

  element("print-receipt-detail").addEventListener("click", function () {
    window.print();
  });

  loadReferenceData();
  loadKpis();
  loadReceipts();
})();

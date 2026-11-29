(function () {
  "use strict";

  var urlsElement = document.getElementById("dashboard-api-urls");
  if (!urlsElement) return;

  var currencyFormatter = new Intl.NumberFormat("es-BO", {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  });
  var numberFormatter = new Intl.NumberFormat("es-BO", {
    maximumFractionDigits: 1,
  });
  var chartColors = ["#4e73df", "#1cc88a", "#36b9cc", "#f6c23e", "#e74a3b", "#858796"];
  var chartHoverColors = ["#2e59d9", "#17a673", "#2c9faf", "#dda20a", "#be2617", "#6c757d"];

  if (typeof Chart !== "undefined") {
    Chart.defaults.global.defaultFontFamily =
      'Nunito, -apple-system, system-ui, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif';
    Chart.defaults.global.defaultFontColor = "#858796";
  }

  function getElement(id) {
    return document.getElementById(id);
  }

  function setText(id, value) {
    getElement(id).textContent = value;
  }

  function numericValue(value, fieldName) {
    if (value === null || value === undefined || value === "") {
      throw new Error("La respuesta no incluye el dato " + fieldName + ".");
    }
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) {
      throw new Error("El dato " + fieldName + " no es numérico.");
    }
    return parsed;
  }

  function formatCurrency(value) {
    return "Bs. " + currencyFormatter.format(value);
  }

  function formatPercent(value) {
    if (value === null || value === undefined || value === "") {
      return "No disponible";
    }
    return numberFormatter.format(numericValue(value, "porcentaje")) + "%";
  }

  function displayError(element, message) {
    element.textContent = "No se pudieron cargar los datos: " + message;
    element.classList.remove("d-none", "text-muted", "text-success");
    element.classList.add("text-danger");
  }

  async function getJson(url) {
    var response = await fetch(url, {
      credentials: "same-origin",
      headers: { Accept: "application/json" },
    });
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

  function loadDataset(url, onSuccess, onError) {
    getJson(url)
      .then(onSuccess)
      .catch(function (error) {
        console.error("Dashboard dataset request failed:", error);
        onError(error.message || "Error de conexión.");
      });
  }

  loadDataset(urlsElement.dataset.kpisUrl, function (payload) {
    var kpis = payload && payload.kpis;
    if (!kpis) throw new Error("La respuesta de indicadores está incompleta.");

    var services = numericValue(kpis.services_this_month, "servicios del mes");
    var revenue = numericValue(kpis.revenue_collected_this_month, "recaudación mensual");
    var variation = payload.service_count_variation;
    setText("services-this-month", numberFormatter.format(services));
    setText("revenue-collected-this-month", formatCurrency(revenue));

    var variationElement = getElement("service-count-variation");
    if (variation === null || variation === undefined) {
      variationElement.textContent = "Variación mensual no disponible";
      variationElement.className = "text-xs text-muted mt-1";
    } else {
      var variationNumber = numericValue(variation, "variación mensual");
      var variationLabel = variationNumber > 0
        ? "más que el mes anterior"
        : variationNumber < 0
          ? "menos que el mes anterior"
          : "sin variación respecto al mes anterior";
      variationElement.textContent = numberFormatter.format(Math.abs(variationNumber)) + "% " + variationLabel;
      variationElement.className = "text-xs mt-1 " + (variationNumber < 0 ? "text-danger" : "text-success");
    }

    var collectionRate = payload.monthly_collection_rate;
    var rateElement = getElement("monthly-collection-rate");
    rateElement.textContent = collectionRate === null || collectionRate === undefined
      ? "Porcentaje cobrado no disponible"
      : formatPercent(collectionRate) + " cobrado";
    rateElement.className = "text-xs mt-1 " + (collectionRate === null || collectionRate === undefined
      ? "text-muted"
      : "text-success");
  }, function (message) {
    displayError(getElement("service-count-variation"), message);
    displayError(getElement("monthly-collection-rate"), message);
    setText("services-this-month", "No disponible");
    setText("revenue-collected-this-month", "No disponible");
  });

  loadDataset(urlsElement.dataset.fleetUrl, function (payload) {
    var enRuta = numericValue(payload.en_ruta, "camiones en ruta");
    var total = numericValue(payload.total, "total de camiones");
    var percentage = numericValue(payload.porcentaje, "disponibilidad de flota");
    var progressValue = Math.max(0, Math.min(100, percentage));
    setText("fleet-percentage", formatPercent(percentage));
    setText("fleet-count", numberFormatter.format(enRuta) + " de " + numberFormatter.format(total) + " camiones en ruta");
    var progress = getElement("fleet-progress");
    progress.style.width = progressValue + "%";
    progress.setAttribute("aria-valuenow", String(progressValue));
  }, function (message) {
    setText("fleet-percentage", "No disponible");
    displayError(getElement("fleet-count"), message);
  });

  loadDataset(urlsElement.dataset.balancesUrl, function (payload) {
    var totalPending = numericValue(payload.total_pending, "saldo pendiente");
    var servicesWithBalance = numericValue(payload.services_with_balance, "servicios con saldo");
    setText("total-pending", formatCurrency(totalPending));
    setText("services-with-balance", numberFormatter.format(servicesWithBalance) + " servicios con saldo");
    getElement("services-with-balance").className = "text-xs text-danger mt-1";
  }, function (message) {
    setText("total-pending", "No disponible");
    displayError(getElement("services-with-balance"), message);
  });

  function renderRevenueChart(rows) {
    if (!Array.isArray(rows)) throw new Error("El formato de ingresos mensuales no es válido.");
    var empty = getElement("revenue-chart-empty");
    if (rows.length === 0) {
      empty.classList.remove("d-none");
      return;
    }
    if (typeof Chart === "undefined") throw new Error("No se pudo inicializar el gráfico.");

    var monthNames = ["Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"];
    var points = rows.map(function (row) {
      var month = numericValue(row.mes, "mes");
      var year = numericValue(row.anio, "año");
      if (month < 1 || month > 12) throw new Error("El servidor devolvió un mes fuera de rango.");
      return {
        month: month,
        year: year,
        amount: numericValue(row.total_ingresos, "ingresos mensuales"),
      };
    }).sort(function (left, right) {
      return left.year - right.year || left.month - right.month;
    });

    new Chart(getElement("myAreaChart"), {
      type: "line",
      data: {
        labels: points.map(function (point) {
          return monthNames[point.month - 1] + " " + point.year;
        }),
        datasets: [{
          label: "Ingresos (Bs.)",
          lineTension: 0.3,
          backgroundColor: "rgba(78, 115, 223, 0.05)",
          borderColor: "rgba(78, 115, 223, 1)",
          pointRadius: 3,
          pointBackgroundColor: "rgba(78, 115, 223, 1)",
          pointBorderColor: "rgba(78, 115, 223, 1)",
          pointHoverRadius: 4,
          pointHoverBackgroundColor: "rgba(78, 115, 223, 1)",
          pointHoverBorderColor: "rgba(78, 115, 223, 1)",
          pointHitRadius: 10,
          pointBorderWidth: 2,
          data: points.map(function (point) { return point.amount; }),
        }],
      },
      options: {
        maintainAspectRatio: false,
        layout: { padding: { left: 10, right: 25, top: 25, bottom: 0 } },
        scales: {
          xAxes: [{ gridLines: { display: false, drawBorder: false } }],
          yAxes: [{
            ticks: {
              maxTicksLimit: 5,
              padding: 10,
              callback: function (value) { return formatCurrency(value); },
            },
            gridLines: {
              color: "rgb(234, 236, 244)",
              zeroLineColor: "rgb(234, 236, 244)",
              drawBorder: false,
              borderDash: [2],
              zeroLineBorderDash: [2],
            },
          }],
        },
        legend: { display: false },
        tooltips: {
          backgroundColor: "rgb(255,255,255)",
          bodyFontColor: "#858796",
          titleMarginBottom: 10,
          titleFontColor: "#6e707e",
          titleFontSize: 14,
          borderColor: "#dddfeb",
          borderWidth: 1,
          xPadding: 15,
          yPadding: 15,
          displayColors: false,
          intersect: false,
          mode: "index",
          caretPadding: 10,
          callbacks: {
            label: function (tooltipItem) {
              return formatCurrency(tooltipItem.yLabel);
            },
          },
        },
      },
    });
  }

  loadDataset(urlsElement.dataset.revenueUrl, renderRevenueChart, function (message) {
    displayError(getElement("revenue-chart-error"), message);
  });

  function renderServicesByType(rows) {
    if (!Array.isArray(rows)) throw new Error("El formato de servicios por tipo no es válido.");
    if (rows.length === 0) {
      getElement("services-type-empty").classList.remove("d-none");
      return;
    }
    if (typeof Chart === "undefined") throw new Error("No se pudo inicializar el gráfico.");

    var labels = rows.map(function (row) {
      if (typeof row.cargo_type !== "string" || !row.cargo_type) {
        throw new Error("Hay un tipo de servicio sin nombre.");
      }
      return row.cargo_type;
    });
    var counts = rows.map(function (row) { return numericValue(row.service_count, "conteo por tipo"); });
    var percentages = rows.map(function (row) { return numericValue(row.percentage, "porcentaje por tipo"); });
    var colors = rows.map(function (_, index) { return chartColors[index % chartColors.length]; });
    var hoverColors = rows.map(function (_, index) { return chartHoverColors[index % chartHoverColors.length]; });

    new Chart(getElement("myPieChart"), {
      type: "doughnut",
      data: {
        labels: labels,
        datasets: [{
          data: counts,
          percentage: percentages,
          backgroundColor: colors,
          hoverBackgroundColor: hoverColors,
          hoverBorderColor: "rgba(234, 236, 244, 1)",
        }],
      },
      options: {
        maintainAspectRatio: false,
        tooltips: {
          backgroundColor: "rgb(255,255,255)",
          bodyFontColor: "#858796",
          borderColor: "#dddfeb",
          borderWidth: 1,
          xPadding: 15,
          yPadding: 15,
          displayColors: false,
          caretPadding: 10,
          callbacks: {
            label: function (tooltipItem, chartData) {
              var index = tooltipItem.index;
              var label = chartData.labels[index] || "";
              var count = chartData.datasets[0].data[index];
              var percentage = chartData.datasets[0].percentage[index];
              return label + ": " + formatPercent(percentage) + " (" + numberFormatter.format(count) + ")";
            },
          },
        },
        legend: { display: false },
        cutoutPercentage: 75,
      },
    });

    var legend = getElement("services-type-legend");
    legend.textContent = "";
    rows.forEach(function (row, index) {
      var item = document.createElement("span");
      item.className = "mr-2";
      var icon = document.createElement("i");
      icon.className = "fas fa-circle";
      icon.style.color = colors[index];
      item.appendChild(icon);
      item.appendChild(document.createTextNode(
        " " + labels[index] + " (" + formatPercent(percentages[index]) + ")"
      ));
      legend.appendChild(item);
    });
  }

  loadDataset(urlsElement.dataset.servicesByTypeUrl, renderServicesByType, function (message) {
    displayError(getElement("services-type-error"), message);
  });

  function statusBadgeClass(status) {
    var normalized = status.toLocaleLowerCase();
    if (normalized.indexOf("entreg") !== -1 || normalized.indexOf("complet") !== -1) return "badge-success";
    if (normalized.indexOf("tránsito") !== -1 || normalized.indexOf("transito") !== -1) return "badge-primary";
    if (normalized.indexOf("asign") !== -1) return "badge-warning text-white";
    return "badge-secondary";
  }

  function appendCell(row, content, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = content;
    row.appendChild(cell);
    return cell;
  }

  function renderRecentServices(rows) {
    if (!Array.isArray(rows)) throw new Error("El formato de servicios recientes no es válido.");
    var body = getElement("recent-services-body");
    body.textContent = "";
    if (rows.length === 0) {
      var emptyRow = document.createElement("tr");
      appendCell(emptyRow, "No hay servicios recientes.", "text-center text-muted py-3");
      emptyRow.firstChild.colSpan = 6;
      body.appendChild(emptyRow);
      return;
    }

    rows.forEach(function (service) {
      var row = document.createElement("tr");
      appendCell(row, "#" + service.service_id, "font-weight-bold");
      appendCell(row, service.customer_name || "No disponible");
      appendCell(row, (service.origin || "No disponible") + " → " + (service.destination || "No disponible"));

      var driverCell = document.createElement("td");
      driverCell.appendChild(document.createTextNode(service.driver_name || "Sin asignar"));
      var plate = document.createElement("small");
      plate.className = "text-muted d-block";
      plate.textContent = service.vehicle_plate || "Sin vehículo";
      driverCell.appendChild(plate);
      row.appendChild(driverCell);

      var price = service.agreed_price === null || service.agreed_price === undefined
        ? "No disponible"
        : formatCurrency(numericValue(service.agreed_price, "precio acordado"));
      appendCell(row, price, "font-weight-bold text-success");

      var statusCell = document.createElement("td");
      var badge = document.createElement("span");
      var status = String(service.status_description || "No disponible");
      badge.className = "badge px-2 py-1 " + statusBadgeClass(status);
      badge.textContent = status;
      statusCell.appendChild(badge);
      row.appendChild(statusCell);
      body.appendChild(row);
    });
  }

  loadDataset(urlsElement.dataset.recentServicesUrl, renderRecentServices, function (message) {
    var body = getElement("recent-services-body");
    body.textContent = "";
    var row = document.createElement("tr");
    var cell = appendCell(row, "No se pudieron cargar los servicios recientes: " + message, "text-center text-danger py-3");
    cell.colSpan = 6;
    body.appendChild(row);
  });

  function routeNodeName(nodesById, id) {
    var node = nodesById[String(id)];
    return node && node.city_name ? node.city_name : "Nodo " + id;
  }

  function lockValue(edge) {
    if (edge.locked === true || edge.locked === 1 || edge.locked === "1") return true;
    if (edge.locked === false || edge.locked === 0 || edge.locked === "0") return false;
    return null;
  }

  function renderRouteStatus(payload) {
    if (!payload || !Array.isArray(payload.nodes) || !Array.isArray(payload.edges)) {
      throw new Error("El formato de rutas no es válido.");
    }
    var container = getElement("route-status-items");
    container.textContent = "";
    getElement("route-status-empty").classList.add("d-none");
    var nodesById = {};
    payload.nodes.forEach(function (node) {
      nodesById[String(node.id)] = node;
    });

    var enabled = payload.edges.filter(function (edge) { return lockValue(edge) === false; }).slice(0, 2);
    var locked = payload.edges.filter(function (edge) { return lockValue(edge) === true; }).slice(0, 2);
    var routes = enabled.map(function (edge) { return { edge: edge, locked: false }; })
      .concat(locked.map(function (edge) { return { edge: edge, locked: true }; }));
    if (routes.length === 0) {
      getElement("route-status-empty").classList.remove("d-none");
      return;
    }

    routes.forEach(function (route, index) {
      if (index > 0) {
        var divider = document.createElement("hr");
        divider.className = "my-2";
        container.appendChild(divider);
      }
      var row = document.createElement("div");
      row.className = "d-flex justify-content-between align-items-center";
      var label = document.createElement("span");
      label.className = "font-weight-bold text-gray-800 small";
      label.textContent = routeNodeName(nodesById, route.edge.origin) + " → " +
        routeNodeName(nodesById, route.edge.destination);
      var badge = document.createElement("span");
      badge.className = "badge " + (route.locked ? "badge-danger" : "badge-success");
      badge.textContent = route.locked ? "Bloqueada" : "Habilitada";
      row.appendChild(label);
      row.appendChild(badge);
      container.appendChild(row);
    });
  }

  loadDataset(urlsElement.dataset.routeGraphUrl, renderRouteStatus, function (message) {
    displayError(getElement("route-status-error"), message);
    getElement("route-status-items").textContent = "";
  });
})();

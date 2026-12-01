(function () {
  "use strict";

  var urls = document.getElementById("route-map-api-urls");
  if (!urls) return;

  var graph = null;
  var nodeById = new Map();
  var selectedSegments = [];
  var selectedRouteEdges = new Set();
  var selectedOrigin = null;
  var selectedDestination = null;
  var lastSummary = null;
  var canvas = document.getElementById("routeCanvas");
  var context = canvas.getContext("2d");
  var moneyFormatter = new Intl.NumberFormat("es-BO", {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  var numberFormatter = new Intl.NumberFormat("es-BO", {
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

  function numericValue(value, label) {
    if (
      value === null ||
      value === undefined ||
      value === "" ||
      typeof value === "boolean"
    ) {
      throw new Error("La API devolvió un valor no válido para " + label + ".");
    }
    var parsed = Number(value);
    if (!Number.isFinite(parsed)) {
      throw new Error("La API devolvió un valor no válido para " + label + ".");
    }
    return parsed;
  }

  function positiveId(value, label) {
    var parsed = numericValue(value, label);
    if (!Number.isInteger(parsed) || parsed <= 0) {
      throw new Error("La API devolvió un identificador no válido para " + label + ".");
    }
    return parsed;
  }

  function isTrue(value) {
    return value === true || value === 1 || value === "1";
  }

  function booleanValue(value, label) {
    if (value === true || value === 1 || value === "1") return true;
    if (value === false || value === 0 || value === "0") return false;
    throw new Error("La API devolvió un estado no válido para " + label + ".");
  }

  function formatMoney(value) {
    return "Bs. " + moneyFormatter.format(numericValue(value, "el monto"));
  }

  function formatDistance(value) {
    return numberFormatter.format(numericValue(value, "la distancia")) + " km";
  }

  function formatDuration(secondsValue) {
    var seconds = numericValue(secondsValue, "la duración");
    if (!Number.isInteger(seconds) || seconds < 0) {
      throw new Error("La API devolvió una duración no válida.");
    }
    var hours = Math.floor(seconds / 3600);
    var minutes = Math.floor((seconds % 3600) / 60);
    var remainingSeconds = seconds % 60;
    return hours + " h " + String(minutes).padStart(2, "0") + " min " +
      String(remainingSeconds).padStart(2, "0") + " s";
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  async function requestJson(url, options) {
    var requestOptions = Object.assign({}, options || {});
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
      throw new Error(
        payload && payload.error
          ? payload.error
          : "Error HTTP " + response.status + "."
      );
    }
    return payload;
  }

  function decodePolyline(encoded) {
    if (typeof encoded !== "string" || !encoded.length) return null;
    var points = [];
    var index = 0;
    var latitude = 0;
    var longitude = 0;

    function readDelta() {
      var result = 0;
      var shift = 0;
      var byte;
      do {
        if (index >= encoded.length || shift > 30) {
          throw new Error("Polilínea inválida.");
        }
        byte = encoded.charCodeAt(index++) - 63;
        if (byte < 0 || byte > 63) throw new Error("Polilínea inválida.");
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      return result & 1 ? ~(result >> 1) : result >> 1;
    }

    try {
      while (index < encoded.length) {
        latitude += readDelta();
        longitude += readDelta();
        points.push({
          latitude: latitude / 100000,
          longitude: longitude / 100000,
        });
        if (points.length > 10000) throw new Error("Polilínea demasiado larga.");
      }
    } catch (error) {
      return null;
    }
    return points.length > 1 ? points : null;
  }

  function normalizeGraph(payload) {
    if (
      !payload ||
      !Array.isArray(payload.nodes) ||
      !Array.isArray(payload.edges) ||
      !Array.isArray(payload.alerts)
    ) {
      throw new Error("La API devolvió una estructura de grafo no válida.");
    }

    var nodes = payload.nodes.map(function (row) {
      if (
        !row ||
        typeof row.city_name !== "string" ||
        !row.city_name.trim() ||
        typeof row.state !== "string"
      ) {
        throw new Error("La API devolvió un nodo sin nombre de ciudad.");
      }
      var latitude = numericValue(row.latitude, "la latitud");
      var longitude = numericValue(row.longitude, "la longitud");
      if (latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
        throw new Error("La API devolvió coordenadas fuera de rango.");
      }
      return {
        id: positiveId(row.id, "nodo"),
        city_name: row.city_name,
        state: row.state,
        latitude: latitude,
        longitude: longitude,
        listed: booleanValue(row.listed, "habilitación del nodo"),
      };
    });
    var nodeIds = new Set();
    nodes.forEach(function (node) {
      if (nodeIds.has(node.id)) throw new Error("La API devolvió nodos duplicados.");
      nodeIds.add(node.id);
    });

    var edges = payload.edges.map(function (row) {
      if (!row) throw new Error("La API devolvió un tramo no válido.");
      var origin = positiveId(row.origin, "origen del tramo");
      var destination = positiveId(row.destination, "destino del tramo");
      if (origin === destination) {
        throw new Error("La API devolvió un tramo con origen y destino iguales.");
      }
      if (!nodeIds.has(origin) || !nodeIds.has(destination)) {
        throw new Error("Un tramo referencia un nodo que no está en el grafo.");
      }
      if (typeof row.time !== "string" || !row.time) {
        throw new Error("La API devolvió un tramo sin duración.");
      }
      var range = numericValue(row.range_km, "la distancia del tramo");
      var gasCost = numericValue(row.gas_cost, "el combustible del tramo");
      var cashCost = numericValue(row.cash_cost, "los otros costos del tramo");
      if (range < 0 || gasCost < 0 || cashCost < 0) {
        throw new Error("La API devolvió costos o distancia negativos.");
      }
      if (
        row.polyline !== null &&
        row.polyline !== undefined &&
        typeof row.polyline !== "string"
      ) {
        throw new Error("La API devolvió una polilínea con formato no válido.");
      }
      return {
        origin: origin,
        destination: destination,
        range_km: range,
        locked: booleanValue(row.locked, "estado del tramo"),
        gas_cost: gasCost,
        cash_cost: cashCost,
        time: row.time,
        polyline: typeof row.polyline === "string" ? row.polyline : null,
        polylinePoints: decodePolyline(row.polyline),
        two_way: booleanValue(row.two_way, "sentido inverso del tramo"),
      };
    });

    var alerts = payload.alerts.map(function (row) {
      if (
        !row ||
        typeof row.origin_city !== "string" ||
        typeof row.destination_city !== "string" ||
        typeof row.alert_type !== "string"
      ) {
        throw new Error("La API devolvió una alerta no válida.");
      }
      if (!booleanValue(row.locked_road, "estado de alerta")) {
        throw new Error("La API devolvió una alerta para un tramo no bloqueado.");
      }
      var origin = positiveId(row.origin_node, "origen de alerta");
      var destination = positiveId(row.destination_node, "destino de alerta");
      if (!nodeIds.has(origin) || !nodeIds.has(destination)) {
        throw new Error("Una alerta referencia un nodo que no está en el grafo.");
      }
      return {
        origin_node: origin,
        origin_city: row.origin_city,
        destination_node: destination,
        destination_city: row.destination_city,
        alert_type: row.alert_type,
        description: row.description ? String(row.description) : "",
        last_updated_at: row.last_updated_at
          ? String(row.last_updated_at)
          : "",
      };
    });
    return { nodes: nodes, edges: edges, alerts: alerts };
  }

  function makeNodeLabel(node) {
    return node.city_name + " (#" + node.id + ")" +
      (node.state ? " — " + node.state : "");
  }

  function populateSelectors(nodes) {
    var listedNodes = nodes.filter(function (node) { return node.listed; });
    listedNodes.sort(function (left, right) {
      return left.city_name.localeCompare(right.city_name, "es");
    });

    ["selectOrigen", "selectDestino"].forEach(function (id) {
      var select = element(id);
      select.textContent = "";
      var placeholder = document.createElement("option");
      placeholder.value = "";
      placeholder.textContent = listedNodes.length
        ? "— Seleccionar ciudad —"
        : "No hay ciudades habilitadas";
      select.appendChild(placeholder);
      listedNodes.forEach(function (node) {
        var option = document.createElement("option");
        option.value = String(node.id);
        option.textContent = makeNodeLabel(node);
        select.appendChild(option);
      });
      select.disabled = listedNodes.length < 2;
    });
    element("btnSwap").disabled = listedNodes.length < 2;
    element("btnCalcular").disabled = listedNodes.length < 2;
    if (listedNodes.length < 2) {
      showMessage(
        element("route-map-feedback"),
        "Se necesitan al menos dos ciudades habilitadas para calcular una ruta."
      );
    }
  }

  function renderAlerts(alerts) {
    var list = element("alertsList");
    list.textContent = "";
    setText(
      "alertsCount",
      alerts.length === 1 ? "1 bloqueo" : alerts.length + " bloqueos"
    );
    if (!alerts.length) {
      setText("alertsMessage", "No hay tramos bloqueados reportados.");
      return;
    }

    setText("alertsMessage", "Alertas derivadas de tramos marcados como bloqueados.");
    alerts.forEach(function (alert) {
      var item = document.createElement("div");
      item.className = "list-group-item border-left-danger border-left-4 py-2";
      var row = document.createElement("div");
      row.className = "d-flex justify-content-between align-items-start";
      var details = document.createElement("div");
      var title = document.createElement("p");
      title.className = "font-weight-bold text-gray-800 mb-0 small";
      title.textContent =
        alert.origin_city + " → " + alert.destination_city +
        " (#" + alert.origin_node + " → #" + alert.destination_node + ")";
      details.appendChild(title);
      var metadata = document.createElement("p");
      metadata.className = "text-muted mb-0";
      metadata.style.fontSize = "0.75rem";
      metadata.textContent = alert.alert_type +
        (alert.description ? " · " + alert.description : "") +
        (alert.last_updated_at ? " · Actualizado: " + alert.last_updated_at : "");
      details.appendChild(metadata);
      var badge = document.createElement("span");
      badge.className = "badge badge-danger ml-2";
      badge.textContent = "BLOQUEADO";
      row.appendChild(details);
      row.appendChild(badge);
      item.appendChild(row);
      list.appendChild(item);
    });
  }

  function setMapError(message) {
    showMessage(element("route-map-feedback"), message);
    setText("graph-counts", "Grafo no disponible");
    setText("alertsCount", "No disponible");
    setText("alertsMessage", "No se pudieron cargar las alertas.");
  }

  function createProjector(nodes, width, height) {
    var averageLatitude = nodes.reduce(function (sum, node) {
      return sum + node.latitude;
    }, 0) / nodes.length;
    var longitudeScale = Math.cos(averageLatitude * Math.PI / 180);
    var points = nodes.map(function (node) {
      return {
        id: node.id,
        x: node.longitude * longitudeScale,
        y: node.latitude,
      };
    });
    var minX = Math.min.apply(null, points.map(function (point) { return point.x; }));
    var maxX = Math.max.apply(null, points.map(function (point) { return point.x; }));
    var minY = Math.min.apply(null, points.map(function (point) { return point.y; }));
    var maxY = Math.max.apply(null, points.map(function (point) { return point.y; }));
    var spanX = Math.max(maxX - minX, 0.01);
    var spanY = Math.max(maxY - minY, 0.01);
    var padding = 32;
    var scale = Math.min(
      (width - padding * 2) / spanX,
      (height - padding * 2) / spanY
    );
    var centerX = (minX + maxX) / 2;
    var centerY = (minY + maxY) / 2;
    return function (coordinate) {
      var x = coordinate.longitude * longitudeScale;
      var y = coordinate.latitude;
      return {
        x: width / 2 + (x - centerX) * scale,
        y: height / 2 - (y - centerY) * scale,
      };
    };
  }

  function offsetPoints(points, offset) {
    if (points.length < 2 || !offset) return points;
    return points.map(function (point, index) {
      var before = points[Math.max(0, index - 1)];
      var after = points[Math.min(points.length - 1, index + 1)];
      var dx = after.x - before.x;
      var dy = after.y - before.y;
      var length = Math.sqrt(dx * dx + dy * dy) || 1;
      return {
        x: point.x - dy / length * offset,
        y: point.y + dx / length * offset,
      };
    });
  }

  function drawArrow(ctx, points, color) {
    if (points.length < 2) return;
    var targetIndex = Math.max(1, Math.floor((points.length - 1) * 0.65));
    var target = points[targetIndex];
    var previous = points[targetIndex - 1];
    var angle = Math.atan2(target.y - previous.y, target.x - previous.x);
    var size = 6;
    ctx.beginPath();
    ctx.moveTo(target.x, target.y);
    ctx.lineTo(
      target.x - size * Math.cos(angle - Math.PI / 6),
      target.y - size * Math.sin(angle - Math.PI / 6)
    );
    ctx.lineTo(
      target.x - size * Math.cos(angle + Math.PI / 6),
      target.y - size * Math.sin(angle + Math.PI / 6)
    );
    ctx.closePath();
    ctx.fillStyle = color;
    ctx.fill();
  }

  function edgePath(edge, projected, project) {
    var points;
    if (edge.polylinePoints) {
      points = edge.polylinePoints.map(function (point) {
        return project(point);
      });
    } else {
      points = [
        projected.get(edge.origin),
        projected.get(edge.destination),
      ];
    }
    return edge.two_way ? offsetPoints(points, 3) : points;
  }

  function drawEdge(ctx, edge, projected, project, selected) {
    var points = edgePath(edge, projected, project);
    if (points.some(function (point) { return !point; })) return;
    var color = selected
      ? (edge.locked ? "#c0392b" : "#f6c23e")
      : (edge.locked ? "#d39e00" : "#b3c7d6");
    ctx.beginPath();
    ctx.moveTo(points[0].x, points[0].y);
    points.slice(1).forEach(function (point) { ctx.lineTo(point.x, point.y); });
    ctx.strokeStyle = color;
    ctx.lineWidth = selected ? 4 : 1.5;
    ctx.setLineDash(edge.locked ? [6, 4] : []);
    ctx.stroke();
    ctx.setLineDash([]);
    drawArrow(ctx, points, color);
  }

  function drawMap() {
    if (!context || !graph || !graph.nodes.length) return;
    var width = Math.max(1, canvas.clientWidth);
    var height = Math.max(1, canvas.clientHeight);
    canvas.width = width;
    canvas.height = height;
    context.fillStyle = "#f0f4f8";
    context.fillRect(0, 0, width, height);

    var project = createProjector(graph.nodes, width, height);
    var projected = new Map(graph.nodes.map(function (node) {
      return [
        node.id,
        project({ latitude: node.latitude, longitude: node.longitude }),
      ];
    }));
    graph.edges.forEach(function (edge) {
      drawEdge(
        context,
        edge,
        projected,
        project,
        selectedRouteEdges.has(edge.origin + "->" + edge.destination)
      );
    });

    var routeNodeIds = new Set();
    selectedSegments.forEach(function (segment) {
      routeNodeIds.add(segment.origin_node);
      routeNodeIds.add(segment.destination_node);
    });
    graph.nodes.forEach(function (node) {
      var point = projected.get(node.id);
      var isOrigin = node.id === selectedOrigin;
      var isDestination = node.id === selectedDestination;
      var onRoute = routeNodeIds.has(node.id);
      var radius = isOrigin || isDestination ? 7 : (onRoute ? 6 : 3.5);
      var color = isOrigin
        ? "#1cc88a"
        : (isDestination
          ? "#e74a3b"
          : (onRoute ? "#f6c23e" : (node.listed ? "#4e73df" : "#858796")));
      context.beginPath();
      context.arc(point.x, point.y, radius, 0, Math.PI * 2);
      context.fillStyle = color;
      context.fill();
      context.strokeStyle = "#fff";
      context.lineWidth = 1.5;
      context.stroke();

      if (isOrigin || isDestination || onRoute) {
        context.fillStyle = "#2d3748";
        context.font = "bold 10px Nunito, Arial";
        context.textAlign = "center";
        context.textBaseline = "top";
        context.fillText(
          node.city_name.length > 18
            ? node.city_name.substring(0, 16) + "…"
            : node.city_name,
          point.x,
          point.y + radius + 2
        );
      }
    });
  }

  function renderCostChart(summary) {
    var chart = element("costBreakdownChart");
    var ctx = chart.getContext("2d");
    var width = Math.max(1, chart.clientWidth);
    var height = Math.max(1, chart.clientHeight);
    chart.width = width;
    chart.height = height;
    ctx.clearRect(0, 0, width, height);

    var values = [
      {
        label: "Combustible",
        amount: numericValue(summary.adjusted_gas_cost, "combustible ajustado"),
        color: "#f6c23e",
      },
      {
        label: "Otros costos",
        amount: numericValue(summary.adjusted_other_costs, "otros costos ajustados"),
        color: "#4e73df",
      },
    ];
    var maxAmount = Math.max.apply(null, values.map(function (item) { return item.amount; }));
    maxAmount = Math.max(maxAmount, 1);
    var labelWidth = Math.min(105, Math.max(75, width * 0.3));
    var amountWidth = 78;
    var barLeft = labelWidth;
    var barRight = width - amountWidth - 8;
    var barWidth = Math.max(20, barRight - barLeft);
    var rowHeight = 54;

    values.forEach(function (item, index) {
      var y = 28 + index * rowHeight;
      ctx.fillStyle = "#5a5c69";
      ctx.font = "12px Nunito, Arial";
      ctx.textAlign = "left";
      ctx.textBaseline = "middle";
      ctx.fillText(item.label, 4, y + 10);
      ctx.fillStyle = "#e9ecef";
      ctx.fillRect(barLeft, y, barWidth, 20);
      ctx.fillStyle = item.color;
      ctx.fillRect(
        barLeft,
        y,
        barWidth * (item.amount / maxAmount),
        20
      );
      ctx.fillStyle = "#2d3748";
      ctx.textAlign = "right";
      ctx.fillText(moneyFormatter.format(item.amount), width - 4, y + 10);
    });
    element("chartHint").textContent =
      "Montos ajustados por el factor de peso; otros costos no separan peajes y viáticos.";
  }

  function appendCell(row, value, className) {
    var cell = document.createElement("td");
    if (className) cell.className = className;
    cell.textContent = value;
    row.appendChild(cell);
    return cell;
  }

  function renderSegments(summary, segments) {
    var body = element("waypointsTbody");
    body.textContent = "";
    selectedSegments = segments;
    selectedRouteEdges = new Set();

    segments.forEach(function (segment) {
      selectedRouteEdges.add(
        segment.origin_node + "->" + segment.destination_node
      );

      var row = document.createElement("tr");
      row.className = "route-step-row" +
        (segment.locked_road ? " table-warning" : "");
      appendCell(row, String(segment.step), "text-center font-weight-bold");
      appendCell(
        row,
        segment.origin_city + " → " + segment.destination_city,
        "font-weight-bold"
      );
      appendCell(row, formatDistance(segment.range_km), "text-center");
      appendCell(row, segment.time_lapse, "text-center text-nowrap");
      appendCell(row, formatMoney(segment.adjusted_gas_cost), "text-center");
      appendCell(row, formatMoney(segment.adjusted_other_costs), "text-center");
      var status = document.createElement("td");
      status.className = "text-center";
      var badge = document.createElement("span");
      badge.className = "badge " +
        (segment.locked_road ? "badge-danger" : "badge-success");
      badge.textContent = segment.road_status ||
        (segment.locked_road ? "Bloqueada/Restringida" : "Transitable");
      status.appendChild(badge);
      row.appendChild(status);
      body.appendChild(row);
    });

    setText("wpTotalDist", formatDistance(summary.total_distance_km));
    setText("wpTotalTime", formatDuration(summary.total_travel_seconds));
    setText("wpTotalGas", formatMoney(summary.adjusted_gas_cost));
    setText("wpTotalOther", formatMoney(summary.adjusted_other_costs));
    element("waypointsCard").classList.remove("d-none");
    var origin = nodeById.get(positiveId(summary.origin_node, "origen de ruta"));
    var destination = nodeById.get(positiveId(summary.destination_node, "destino de ruta"));
    setText(
      "wpRouteSummary",
      origin.city_name + " → " + destination.city_name +
        " · " + segments.length + (segments.length === 1 ? " tramo" : " tramos")
    );
  }

  function normalizeSegments(segments) {
    if (!Array.isArray(segments) || !segments.length) {
      throw new Error("El cálculo no devolvió segmentos para la ruta.");
    }
    return segments.map(function (segment) {
      if (!segment) throw new Error("El cálculo devolvió un segmento no válido.");
      if (
        typeof segment.origin_city !== "string" ||
        typeof segment.destination_city !== "string" ||
        typeof segment.road_status !== "string"
      ) {
        throw new Error("El cálculo devolvió un segmento incompleto.");
      }
      var step = positiveId(segment.step, "paso");
      var origin = positiveId(segment.origin_node, "origen de segmento");
      var destination = positiveId(segment.destination_node, "destino de segmento");
      if (!nodeById.has(origin) || !nodeById.has(destination)) {
        throw new Error("Un segmento calculado referencia una ciudad que no está en el mapa.");
      }
      if (typeof segment.time_lapse !== "string" || !segment.time_lapse) {
        throw new Error("El cálculo devolvió un tiempo de tramo no válido.");
      }
      return {
        step: step,
        origin_node: origin,
        origin_city: segment.origin_city,
        destination_node: destination,
        destination_city: segment.destination_city,
        range_km: numericValue(segment.range_km, "la distancia del segmento"),
        time_lapse: segment.time_lapse,
        adjusted_gas_cost: numericValue(segment.adjusted_gas_cost, "el combustible ajustado"),
        adjusted_other_costs: numericValue(segment.adjusted_other_costs, "los otros costos ajustados"),
        locked_road: booleanValue(segment.locked_road, "estado del segmento"),
        road_status: segment.road_status,
      };
    });
  }

  function renderSummary(summary, segments) {
    if (!summary || typeof summary !== "object") {
      throw new Error("El cálculo no devolvió un resumen válido.");
    }
    var normalizedSegments = normalizeSegments(segments);
    var originId = positiveId(summary.origin_node, "origen de ruta");
    var destinationId = positiveId(summary.destination_node, "destino de ruta");
    if (!nodeById.has(originId) || !nodeById.has(destinationId)) {
      throw new Error("El cálculo devolvió ciudades que no están en el grafo.");
    }
    var weightGrams = positiveId(summary.weight_grams, "peso de carga");
    var weightFactor = numericValue(summary.weight_factor, "factor de peso");
    var distance = numericValue(summary.total_distance_km, "distancia total");
    var gasCost = numericValue(summary.adjusted_gas_cost, "combustible ajustado");
    var otherCosts = numericValue(summary.adjusted_other_costs, "otros costos ajustados");
    var totalCost = numericValue(summary.adjusted_total_cost, "costo total ajustado");
    var liters = numericValue(summary.estimated_liters, "litros estimados");
    var duration = formatDuration(summary.total_travel_seconds);
    var hasLockedRoad = booleanValue(summary.has_locked_road, "alerta de tramo bloqueado");
    var segmentHasLockedRoad = normalizedSegments.some(function (segment) {
      return segment.locked_road;
    });
    if (hasLockedRoad !== segmentHasLockedRoad) {
      throw new Error("El resumen y los segmentos no coinciden en el estado de bloqueo.");
    }

    selectedOrigin = originId;
    selectedDestination = destinationId;
    lastSummary = summary;
    setText("kpiDistancia", formatDistance(distance));
    setText(
      "kpiTramos",
      normalizedSegments.length +
        (normalizedSegments.length === 1 ? " tramo" : " tramos")
    );
    setText("kpiGasCost", formatMoney(gasCost));
    setText("kpiLitros", numberFormatter.format(liters) + " litros estimados");
    setText("kpiTotalCost", formatMoney(totalCost));
    setText("kpiOtherCosts", "Otros costos ajustados: " + formatMoney(otherCosts));
    setText("kpiTiempo", duration);
    setText("kpiFactor", "Factor por peso: " + numberFormatter.format(weightFactor) +
      " · " + numberFormatter.format(weightGrams / 1000) + " kg");
    setText(
      "wpRouteSummary",
      nodeById.get(originId).city_name + " → " +
        nodeById.get(destinationId).city_name
    );
    element("resultSection").classList.remove("d-none");

    if (hasLockedRoad) {
      setText(
        "alertLockedText",
        "La ruta de menor costo incluye tramos bloqueados. El cálculo los considera y no los excluye automáticamente; verifica el estado antes de operar."
      );
      element("alertLockedRoad").classList.remove("d-none");
    } else {
      element("alertLockedRoad").classList.add("d-none");
      setText("alertLockedText", "");
    }
    renderSegments(summary, normalizedSegments);
    renderCostChart(summary);
    drawMap();
  }

  function clearRouteResult() {
    selectedSegments = [];
    selectedRouteEdges = new Set();
    selectedOrigin = null;
    selectedDestination = null;
    lastSummary = null;
    element("resultSection").classList.add("d-none");
    element("waypointsCard").classList.add("d-none");
    element("alertLockedRoad").classList.add("d-none");
    element("waypointsTbody").textContent = "";
    element("chartHint").textContent =
      "Calcula una ruta para ver el costo de combustible y otros costos agrupados.";
    drawMap();
  }

  async function loadGraph() {
    try {
      graph = normalizeGraph(await requestJson(urls.dataset.graphUrl));
      nodeById = new Map(graph.nodes.map(function (node) { return [node.id, node]; }));
      setText(
        "graph-counts",
        graph.nodes.length + " nodos · " + graph.edges.length + " tramos dirigidos"
      );
      renderAlerts(graph.alerts);
      populateSelectors(graph.nodes);
      var missingGeometry = graph.edges.filter(function (edge) {
        return !edge.polylinePoints;
      }).length;
      setText(
        "mapGeometryNote",
        missingGeometry
          ? missingGeometry + " de " + graph.edges.length +
            " tramos no tienen polilínea válida; se dibujan como conexiones directas entre nodos."
          : "Todos los tramos tienen polilínea almacenada; la visualización usa coordenadas geográficas."
      );
      drawMap();
      return null;
    } catch (error) {
      setMapError("No se pudo cargar el grafo: " + error.message);
      return error.message;
    }
  }

  function clearCalculationError() {
    hideMessage(element("route-calculation-error"));
  }

  element("route-calculator-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    var form = event.currentTarget;
    if (!form.reportValidity()) return;
    clearCalculationError();
    hideMessage(element("route-map-feedback"));

    var origin = Number(element("selectOrigen").value);
    var destination = Number(element("selectDestino").value);
    var weightKg = Number(element("inputPeso").value);
    var weightGrams = Math.round(weightKg * 1000);
    if (
      !Number.isInteger(origin) ||
      !Number.isInteger(destination) ||
      origin <= 0 ||
      destination <= 0 ||
      origin === destination
    ) {
      showMessage(
        element("route-calculation-error"),
        "Selecciona dos ciudades distintas y habilitadas para envíos."
      );
      return;
    }
    if (
      !Number.isFinite(weightKg) ||
      weightKg <= 0 ||
      weightKg > 30 ||
      weightGrams < 1 ||
      weightGrams > 30000
    ) {
      showMessage(
        element("route-calculation-error"),
        "El peso debe estar entre 0.001 y 30 kg."
      );
      return;
    }

    clearRouteResult();
    var button = element("btnCalcular");
    button.disabled = true;
    setText("btnCalcularText", "Calculando...");
    try {
      var result = await requestJson(urls.dataset.calculateUrl, {
        method: "POST",
        body: JSON.stringify({
          origin_node: origin,
          destination_node: destination,
          weight_grams: weightGrams,
        }),
      });
      renderSummary(result.summary, result.segments);
    } catch (error) {
      showMessage(
        element("route-calculation-error"),
        "No se pudo calcular la ruta: " + error.message
      );
    } finally {
      button.disabled = false;
      setText("btnCalcularText", "Calcular ruta");
    }
  });

  ["selectOrigen", "selectDestino"].forEach(function (id) {
    element(id).addEventListener("change", function () {
      clearCalculationError();
      clearRouteResult();
    });
  });

  element("btnSwap").addEventListener("click", function () {
    var origin = element("selectOrigen");
    var destination = element("selectDestino");
    var previousOrigin = origin.value;
    origin.value = destination.value;
    destination.value = previousOrigin;
    clearCalculationError();
    clearRouteResult();
  });

  window.addEventListener("resize", function () {
    drawMap();
    if (lastSummary) renderCostChart(lastSummary);
  });

  loadGraph();
})();

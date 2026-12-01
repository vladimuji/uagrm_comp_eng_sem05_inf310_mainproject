(function () {
  "use strict";

  var urls = document.getElementById("user-contacts-api-urls");
  if (!urls) return;

  var currentUserId = null;
  var onChangeCallback = null;

  function element(id) {
    return document.getElementById(id);
  }

  function showAlert(id, message) {
    var box = element(id);
    box.textContent = message;
    box.classList.remove("d-none");
  }

  function hideAlert(id) {
    var box = element(id);
    box.textContent = "";
    box.classList.add("d-none");
  }

  function csrfToken() {
    var input = document.querySelector('input[name="csrfmiddlewaretoken"]');
    return input ? input.value : "";
  }

  function apiUrl(template, userId) {
    return template.replace(/\/0\//, "/" + String(userId) + "/");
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

  function renderContactList(listId, rows, valueKey, emptyMessage, kind) {
    var list = element(listId);
    list.textContent = "";
    if (!rows.length) {
      var emptyItem = document.createElement("li");
      emptyItem.className = "list-group-item text-muted";
      emptyItem.textContent = emptyMessage;
      list.appendChild(emptyItem);
      return;
    }

    rows.forEach(function (row) {
      var item = document.createElement("li");
      item.className = "list-group-item d-flex justify-content-between align-items-center py-2";

      var labelWrap = document.createElement("div");
      labelWrap.className = "mr-2";

      var valueSpan = document.createElement("span");
      valueSpan.className = "font-weight-bold text-gray-800";
      valueSpan.textContent = row[valueKey] || "";
      labelWrap.appendChild(valueSpan);

      if (row.is_primary === true || row.is_primary === 1) {
        var badge = document.createElement("span");
        badge.className = "badge badge-success ml-2";
        badge.textContent = "Principal";
        labelWrap.appendChild(badge);
      }

      var deleteBtn = document.createElement("button");
      deleteBtn.type = "button";
      deleteBtn.className = "btn btn-outline-danger btn-sm";
      deleteBtn.title = "Eliminar";
      deleteBtn.setAttribute("aria-label", "Eliminar " + (row[valueKey] || ""));
      deleteBtn.dataset.contactKind = kind;
      deleteBtn.dataset.contactValue = row[valueKey] || "";

      var icon = document.createElement("i");
      icon.className = "fas fa-trash-alt";
      deleteBtn.appendChild(icon);

      item.appendChild(labelWrap);
      item.appendChild(deleteBtn);
      list.appendChild(item);
    });
  }

  async function loadMobiles() {
    if (!currentUserId) return;
    var rows = await requestJson(apiUrl(urls.dataset.mobilesUrlTemplate, currentUserId));
    if (!Array.isArray(rows)) throw new Error("Formato de teléfonos no válido.");
    renderContactList("user-mobiles-list", rows, "mobile", "Sin teléfonos registrados.", "mobile");
  }

  async function loadAddresses() {
    if (!currentUserId) return;
    var rows = await requestJson(apiUrl(urls.dataset.addressesUrlTemplate, currentUserId));
    if (!Array.isArray(rows)) throw new Error("Formato de direcciones no válido.");
    renderContactList("user-addresses-list", rows, "address", "Sin direcciones registradas.", "address");
  }

  async function reloadAll() {
    hideAlert("user-contacts-error");
    try {
      await Promise.all([loadMobiles(), loadAddresses()]);
    } catch (error) {
      showAlert("user-contacts-error", error.message);
    }
  }

  function notifyChanged() {
    if (typeof onChangeCallback === "function") {
      onChangeCallback(currentUserId);
    }
  }

  element("user-mobile-add-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!currentUserId || !event.currentTarget.reportValidity()) return;
    hideAlert("user-contacts-error");
    hideAlert("user-contacts-feedback");
    try {
      await requestJson(apiUrl(urls.dataset.mobilesUrlTemplate, currentUserId), {
        method: "POST",
        body: JSON.stringify({
          mobile: element("user-mobile-input").value,
          is_primary: element("user-mobile-primary").checked,
        }),
      });
      event.currentTarget.reset();
      await loadMobiles();
      showAlert("user-contacts-feedback", "Teléfono agregado correctamente.");
      notifyChanged();
    } catch (error) {
      showAlert("user-contacts-error", error.message);
    }
  });

  element("user-address-add-form").addEventListener("submit", async function (event) {
    event.preventDefault();
    if (!currentUserId || !event.currentTarget.reportValidity()) return;
    hideAlert("user-contacts-error");
    hideAlert("user-contacts-feedback");
    try {
      await requestJson(apiUrl(urls.dataset.addressesUrlTemplate, currentUserId), {
        method: "POST",
        body: JSON.stringify({
          address: element("user-address-input").value,
          is_primary: element("user-address-primary").checked,
        }),
      });
      event.currentTarget.reset();
      await loadAddresses();
      showAlert("user-contacts-feedback", "Dirección agregada correctamente.");
      notifyChanged();
    } catch (error) {
      showAlert("user-contacts-error", error.message);
    }
  });

  async function handleDeleteClick(event) {
    var button = event.target.closest("[data-contact-kind]");
    if (!button || !currentUserId) return;
    hideAlert("user-contacts-error");
    hideAlert("user-contacts-feedback");

    var kind = button.dataset.contactKind;
    var value = button.dataset.contactValue;
    var template = kind === "mobile"
      ? urls.dataset.mobilesUrlTemplate
      : urls.dataset.addressesUrlTemplate;
    var body = kind === "mobile" ? { mobile: value } : { address: value };

    try {
      await requestJson(apiUrl(template, currentUserId), {
        method: "DELETE",
        body: JSON.stringify(body),
      });
      if (kind === "mobile") {
        await loadMobiles();
        showAlert("user-contacts-feedback", "Teléfono eliminado correctamente.");
      } else {
        await loadAddresses();
        showAlert("user-contacts-feedback", "Dirección eliminada correctamente.");
      }
      notifyChanged();
    } catch (error) {
      showAlert("user-contacts-error", error.message);
    }
  }

  element("user-mobiles-list").addEventListener("click", handleDeleteClick);
  element("user-addresses-list").addEventListener("click", handleDeleteClick);

  window.UserContactsModal = {
    open: function (userId, displayName, onChange) {
      currentUserId = userId;
      onChangeCallback = onChange || null;
      hideAlert("user-contacts-error");
      hideAlert("user-contacts-feedback");
      element("user-mobile-add-form").reset();
      element("user-address-add-form").reset();
      element("user-contacts-title").textContent = displayName
        ? "Contactos de " + displayName
        : "Contactos del Usuario #" + String(userId);
      window.jQuery("#modalUserContacts").modal("show");
      reloadAll();
    },
  };
})();

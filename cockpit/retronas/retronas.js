/* RetroNAS Cockpit plugin. Uses cockpit.spawn/file with superuser try. */
(function () {
  "use strict";

  var HELPER = "/opt/retronas/scripts/cockpit/retronas_cockpit.py";
  var state = {
    page: "dashboard",
    catalog: null,
    category: "All",
    query: "",
    menu: "main",
    config: null
  };

  function $(id) { return document.getElementById(id); }

  function hasCockpit() {
    return typeof cockpit !== "undefined" && cockpit.spawn;
  }

  function helperArgv(args) {
    return ["python3", HELPER].concat(args);
  }

  function spawn(args, onStream) {
    if (!hasCockpit()) {
      return Promise.reject(new Error("Cockpit APIs are not available in this preview."));
    }
    return new Promise(function (resolve, reject) {
      var output = "";
      var proc = cockpit.spawn(helperArgv(args), {
        superuser: "try",
        err: "out",
        environ: ["RETRONAS_NONINTERACTIVE=1"]
      });
      proc.stream(function (data) {
        output += data;
        if (onStream) onStream(data, output);
      });
      proc.done(function () { resolve(output); });
      proc.fail(function (err) {
        reject(new Error((err && err.message) || output || "command failed"));
      });
    });
  }

  function spawnJson(args) {
    return spawn(args).then(function (text) {
      var start = text.indexOf("{");
      var startArr = text.indexOf("[");
      if (start === -1 || (startArr !== -1 && startArr < start)) start = startArr;
      if (start === -1) throw new Error(text || "empty helper response");
      return JSON.parse(text.slice(start));
    });
  }

  function setPrivilege() {
    var el = $("rn-privilege");
    if (!hasCockpit() || !cockpit.permission) {
      el.textContent = "Preview mode";
      return;
    }
    var perm = cockpit.permission({ admin: true });
    function update() {
      el.textContent = perm.allowed ? "Administrative access" : "Limited access — unlock admin in Cockpit";
    }
    perm.addEventListener("changed", update);
    update();
  }

  function showPage(name) {
    state.page = name;
    document.querySelectorAll(".rn-nav button").forEach(function (btn) {
      btn.classList.toggle("is-active", btn.getAttribute("data-page") === name);
    });
    document.querySelectorAll(".rn-page").forEach(function (page) {
      var active = page.id === "page-" + name;
      page.classList.toggle("is-active", active);
      page.hidden = !active;
    });
    refreshPage();
  }

  function openDrawer(title) {
    $("rn-drawer-title").textContent = title;
    $("rn-drawer-log").textContent = "";
    $("rn-drawer").hidden = false;
  }

  function appendLog(chunk) {
    var log = $("rn-drawer-log");
    log.textContent += chunk;
    log.scrollTop = log.scrollHeight;
  }

  function runStream(title, args) {
    openDrawer(title);
    return spawn(args, function (chunk) { appendLog(chunk); }).catch(function (err) {
      appendLog("\n" + err.message + "\n");
    });
  }

  function bytes(n) {
    if (!n && n !== 0) return "—";
    var units = ["B", "KiB", "MiB", "GiB", "TiB"];
    var i = 0;
    var v = n;
    while (v >= 1024 && i < units.length - 1) { v /= 1024; i += 1; }
    return v.toFixed(1) + " " + units[i];
  }

  function escapeHtml(value) {
    return String(value == null ? "" : value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function renderDashboard(data) {
    var disk = data.disk || {};
    var git = data.git || {};
    var update = data.update || {};
    var rows = (data.services || []).map(function (svc) {
      var cls = svc.active === "active" ? "rn-ok" : "rn-muted";
      return "<tr><td>" + escapeHtml(svc.unit) + "</td><td class=\"" + cls + "\">" +
        escapeHtml(svc.active) + "</td><td>" + escapeHtml(svc.enabled) + "</td></tr>";
    }).join("");
    $("page-dashboard").innerHTML =
      "<div class=\"rn-grid\">" +
        "<article class=\"rn-card\"><h2>RetroNAS</h2><p>Branch <strong>" + escapeHtml(git.branch) +
          "</strong><br>Commit <code>" + escapeHtml(git.commit) + "</code></p>" +
          "<p>" + (update.available ? "<span class=\"rn-warn\">Update available (" + update.behind + " commits)</span>" :
            "<span class=\"rn-ok\">Up to date with the last fetched branch</span>") + "</p>" +
          "<button type=\"button\" class=\"rn-btn\" id=\"rn-check-updates\">Check for updates</button></article>" +
        "<article class=\"rn-card\"><h2>Data path</h2><p><code>" + escapeHtml(disk.path) + "</code></p>" +
          "<p>" + bytes(disk.used) + " used of " + bytes(disk.total) + " (" + escapeHtml(disk.percent) + "%)</p></article>" +
        "<article class=\"rn-card\"><h2>Modules</h2><p>" + escapeHtml(data.installed_count) +
          " marked installed · " + escapeHtml(data.module_count) + " in the catalog</p></article>" +
        "<article class=\"rn-card\"><h2>Cockpit</h2><p class=\"" +
          ((data.cockpit && data.cockpit.active === "active") ? "rn-ok" : "rn-warn") + "\">" +
          escapeHtml((data.cockpit && data.cockpit.active) || "unknown") + "</p>" +
          "<p class=\"rn-muted\">Reach this UI on port 9090. The retronas-mgmt zone can keep ssh and Cockpit on management NICs only.</p></article>" +
      "</div>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>Service status</h2>" +
      "<table class=\"rn-table\"><thead><tr><th>Unit</th><th>Active</th><th>Enabled</th></tr></thead><tbody>" +
      rows + "</tbody></table></article>";
    var check = $("rn-check-updates");
    if (check) {
      check.addEventListener("click", function () {
        spawnJson(["update-check", "--fetch"]).then(function (payload) {
          data.update = { available: payload.available, behind: payload.behind };
          renderDashboard(data);
        }).catch(function (err) { window.alert(err.message); });
      });
    }
  }

  function moduleCard(mod) {
    var installed = mod.installed ? "<span class=\"rn-ok\">Installed</span>" : "<span class=\"rn-muted\">Not installed</span>";
    var playbook = mod.playbook || "";
    var installButtons = playbook
      ? "<button type=\"button\" class=\"rn-btn primary\" data-install=\"" + escapeHtml(playbook) + "\">Install</button>" +
        "<button type=\"button\" class=\"rn-btn\" data-reinstall=\"" + escapeHtml(playbook) + "\">Reinstall</button>"
      : "";
    return "<article class=\"rn-card rn-module\">" +
      "<h3>" + escapeHtml(mod.title) + "</h3>" +
      "<p class=\"rn-muted\">" + escapeHtml(mod.category) + " · " + escapeHtml(mod.id) + "</p>" +
      "<p>" + escapeHtml(mod.description) + "</p>" +
      "<p>" + installed + "</p>" +
      "<div class=\"rn-actions\">" +
        installButtons +
        "<button type=\"button\" class=\"rn-btn danger\" data-remove=\"" + escapeHtml(mod.id) + "\">Remove</button>" +
        "<button type=\"button\" class=\"rn-btn\" data-open-module=\"" + escapeHtml(mod.menu || mod.command) + "\">Actions</button>" +
      "</div></article>";
  }

  function renderModules(payload) {
    var cats = ["All"].concat(payload.categories || []);
    var filters = cats.map(function (cat) {
      return "<button type=\"button\" data-cat=\"" + escapeHtml(cat) + "\"" +
        (cat === state.category ? " class=\"is-active\"" : "") + ">" + escapeHtml(cat) + "</button>";
    }).join("");
    var cards = (payload.modules || []).map(moduleCard).join("") || "<p class=\"rn-empty\">No modules match.</p>";
    $("page-modules").innerHTML =
      "<div class=\"rn-toolbar\">" +
        "<input id=\"rn-mod-search\" type=\"search\" placeholder=\"Search modules\" value=\"" + escapeHtml(state.query) + "\">" +
        "<div class=\"rn-filters\">" + filters + "</div>" +
      "</div>" +
      "<div class=\"rn-grid\">" + cards + "</div>";
    $("rn-mod-search").addEventListener("input", function (ev) {
      state.query = ev.target.value;
      loadModules();
    });
    $("page-modules").querySelectorAll("[data-cat]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        state.category = btn.getAttribute("data-cat");
        loadModules();
      });
    });
    bindModuleButtons($("page-modules"));
  }

  function bindModuleButtons(root) {
    root.querySelectorAll("[data-install]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        runStream("Install " + btn.getAttribute("data-install"), ["install", btn.getAttribute("data-install")]);
      });
    });
    root.querySelectorAll("[data-reinstall]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        runStream("Reinstall " + btn.getAttribute("data-reinstall"), ["reinstall", btn.getAttribute("data-reinstall")]);
      });
    });
    root.querySelectorAll("[data-remove]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        if (!window.confirm("Stop services for this module? Packages stay installed because RetroNAS has no uninstall playbooks.")) return;
        runStream("Remove " + btn.getAttribute("data-remove"), ["remove", btn.getAttribute("data-remove")]);
      });
    });
    root.querySelectorAll("[data-open-module]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        state.menu = btn.getAttribute("data-open-module");
        showPage("menus");
      });
    });
  }

  function fieldHtml(field) {
    var name = escapeHtml(field.name);
    var label = escapeHtml(field.label || field.name);
    var value = escapeHtml(field.default || "");
    if (field.type === "checkbox") {
      return "<label><input type=\"checkbox\" name=\"" + name + "\"> " + label + "</label>";
    }
    if (field.type === "select") {
      var opts = String(field.options || "").split(",").map(function (opt) {
        return "<option value=\"" + escapeHtml(opt) + "\"" + (opt === (field.default || "") ? " selected" : "") + ">" +
          escapeHtml(opt || "(keep)") + "</option>";
      }).join("");
      return "<label>" + label + "<select name=\"" + name + "\">" + opts + "</select></label>";
    }
    var type = field.type === "password" ? "password" : "text";
    return "<label>" + label + "<input type=\"" + type + "\" name=\"" + name + "\" value=\"" + value + "\"></label>";
  }

  function collectFields(form) {
    var fields = [];
    Array.prototype.forEach.call(form.elements, function (el) {
      if (!el.name) return;
      if (el.type === "checkbox") fields.push(el.name + "=" + (el.checked ? "1" : "0"));
      else fields.push(el.name + "=" + el.value);
    });
    return fields;
  }

  function actionRow(menuId, item) {
    if (item.back) return "";
    var fields = (item.fields || []).map(fieldHtml).join("");
    var form = fields ? "<form class=\"rn-form rn-inline-form\" data-menu=\"" + escapeHtml(menuId) +
      "\" data-index=\"" + escapeHtml(item.index) + "\">" + fields +
      "<button type=\"submit\" class=\"rn-btn primary\">Run</button></form>" : "";
    var runBtn = fields ? "" : "<button type=\"button\" class=\"rn-btn\" data-run-menu=\"" + escapeHtml(menuId) +
      "\" data-run-index=\"" + escapeHtml(item.index) + "\">Run</button>";
    if (item.type === "dialog") {
      runBtn = "<button type=\"button\" class=\"rn-btn\" data-open-menu=\"" + escapeHtml(item.command) + "\">Open</button>";
    }
    return "<tr><td>" + escapeHtml(item.title) + "<div class=\"rn-muted\">" + escapeHtml(item.description) +
      "</div>" + form + "</td><td>" + escapeHtml(item.type) + "</td><td>" + runBtn + "</td></tr>";
  }

  function bindActionTable(root) {
    root.querySelectorAll("[data-run-menu]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        var menu = btn.getAttribute("data-run-menu");
        var index = btn.getAttribute("data-run-index");
        runStream(menu + " " + index, ["run", "--menu", menu, "--index", index, "--confirm", "yes"]);
      });
    });
    root.querySelectorAll("[data-open-menu]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        state.menu = btn.getAttribute("data-open-menu");
        loadMenu();
      });
    });
    root.querySelectorAll("form.rn-inline-form").forEach(function (form) {
      form.addEventListener("submit", function (ev) {
        ev.preventDefault();
        var args = ["run", "--menu", form.getAttribute("data-menu"), "--index", form.getAttribute("data-index"), "--confirm", "yes"];
        collectFields(form).forEach(function (pair) { args.push("--field", pair); });
        if (collectFields(form).some(function (pair) { return pair === "confirm=DELETE"; })) {
          args[args.indexOf("yes")] = "DELETE";
        }
        runStream("Run action", args);
      });
    });
  }

  function renderServices(payload) {
    var rows = (payload.services || []).map(function (svc) {
      var unit = escapeHtml(svc.unit);
      return "<tr><td>" + unit + "<div class=\"rn-muted\">" + escapeHtml((svc.menus || []).join(", ")) + "</div></td>" +
        "<td>" + escapeHtml(svc.active) + "</td><td>" + escapeHtml(svc.enabled) + "</td><td>" +
        ["start", "stop", "restart", "enable", "disable"].map(function (act) {
          return "<button type=\"button\" class=\"rn-btn\" data-svc=\"" + unit + "\" data-act=\"" + act + "\">" + act + "</button> ";
        }).join("") +
        "<button type=\"button\" class=\"rn-btn\" data-journal=\"" + unit + "\">Journal</button></td></tr>";
    }).join("");
    $("page-services").innerHTML =
      "<p class=\"rn-muted\">Every systemd unit named in a RetroNAS menu, plus retronas* units found on the host.</p>" +
      "<table class=\"rn-table\"><thead><tr><th>Unit</th><th>Active</th><th>Enabled</th><th>Actions</th></tr></thead><tbody>" +
      rows + "</tbody></table>";
    $("page-services").querySelectorAll("[data-svc]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        runStream(btn.getAttribute("data-act") + " " + btn.getAttribute("data-svc"),
          ["service", btn.getAttribute("data-svc"), btn.getAttribute("data-act")]).then(loadServices);
      });
    });
    $("page-services").querySelectorAll("[data-journal]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        runStream("Journal " + btn.getAttribute("data-journal"), ["journal", btn.getAttribute("data-journal")]);
      });
    });
  }

  function configShown(value) {
    if (value == null) return "";
    if (typeof value === "object") return JSON.stringify(value);
    return String(value);
  }

  function renderConfig(cfg, ai) {
    var values = cfg.values || {};
    var keys = Object.keys(values).sort();
    var fields = keys.map(function (key) {
      var shown = configShown(values[key]);
      var secret = shown === "********";
      return "<label>" + escapeHtml(key) +
        "<input name=\"" + escapeHtml(key) + "\" type=\"" + (secret ? "password" : "text") +
        "\" value=\"" + escapeHtml(shown) + "\"></label>";
    }).join("");
    var aiValues = (ai && ai.values) || {};
    var aiFields = Object.keys(aiValues).sort().map(function (key) {
      var secret = /KEY|TOKEN|SECRET|PASS/i.test(key) || aiValues[key] === "********";
      return "<label>" + escapeHtml(key) +
        "<input name=\"ai:" + escapeHtml(key) + "\" type=\"" + (secret ? "password" : "text") +
        "\" value=\"" + escapeHtml(aiValues[key]) + "\"></label>";
    }).join("") || "<p class=\"rn-muted\">AI lookup env is not present yet. Install the ai_lookup module first.</p>";
    $("page-configuration").innerHTML =
      "<article class=\"rn-card\"><h2>retronas_vars.yml</h2>" +
      "<p class=\"rn-muted\">Secrets are masked. Leave a masked value unchanged to keep the stored secret.</p>" +
      "<form id=\"rn-config-form\" class=\"rn-form\">" + fields +
      "<button type=\"submit\" class=\"rn-btn primary\">Save settings</button></form></article>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>AI lookup</h2>" +
      "<p class=\"rn-muted\">/etc/retronas/ai-lookup.env — API keys stay masked.</p>" +
      "<form id=\"rn-ai-form\" class=\"rn-form\">" + aiFields +
      "<button type=\"submit\" class=\"rn-btn primary\">Save AI lookup</button></form></article>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>Configuration menu actions</h2>" +
      "<div id=\"rn-config-actions\"></div></article>";
    $("rn-config-form").addEventListener("submit", function (ev) {
      ev.preventDefault();
      var chain = Promise.resolve();
      Array.prototype.forEach.call(ev.target.elements, function (el) {
        if (!el.name || el.value === configShown(values[el.name])) return;
        chain = chain.then(function () { return spawn(["config-set", el.name, el.value]); });
      });
      chain.then(loadConfig).catch(function (err) { window.alert(err.message); });
    });
    $("rn-ai-form").addEventListener("submit", function (ev) {
      ev.preventDefault();
      var pairs = [];
      Array.prototype.forEach.call(ev.target.elements, function (el) {
        if (!el.name || el.name.indexOf("ai:") !== 0) return;
        pairs.push(el.name.slice(3) + "=" + el.value);
      });
      spawn(["ai-set"].concat(pairs)).then(loadConfig).catch(function (err) { window.alert(err.message); });
    });
    if (state.catalog) {
      var actions = (state.catalog.config_actions || []).map(function (item) {
        return actionRow(item.menu, item);
      }).join("");
      $("rn-config-actions").innerHTML = "<table class=\"rn-table\"><tbody>" + actions + "</tbody></table>";
      bindActionTable($("rn-config-actions"));
    }
  }

  function renderTools(payload) {
    var rows = (payload.tools || []).map(function (item) {
      return actionRow(item.menu, item);
    }).join("");
    $("page-tools").innerHTML =
      "<p>Helper scripts and module actions from the RetroNAS menus, with form fields instead of dialog prompts.</p>" +
      "<table class=\"rn-table\"><thead><tr><th>Action</th><th>Type</th><th></th></tr></thead><tbody>" +
      rows + "</tbody></table>";
    bindActionTable($("page-tools"));
  }

  function renderUpdates(data) {
    var branches = (data.branches || []).map(function (b) {
      return "<option value=\"" + escapeHtml(b) + "\">" + escapeHtml(b) + "</option>";
    }).join("");
    $("page-updates").innerHTML =
      "<article class=\"rn-card\"><h2>RetroNAS update</h2>" +
      "<p>Current branch <strong>" + escapeHtml((data.git || {}).branch) + "</strong> at <code>" +
      escapeHtml((data.git || {}).commit) + "</code></p>" +
      "<p>" + (data.available ? "<span class=\"rn-warn\">" + data.behind + " commit(s) behind origin</span>" :
        "<span class=\"rn-ok\">No pending commits on the current branch</span>") + "</p>" +
      "<button type=\"button\" class=\"rn-btn primary\" id=\"rn-do-update\">Update RetroNAS</button></article>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>Changelog</h2><pre class=\"rn-log\">" +
      escapeHtml(data.changelog || "No changelog available") + "</pre></article>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>Switch branch</h2>" +
      "<form id=\"rn-branch-form\" class=\"rn-form\"><label>Branch<select name=\"branch\">" + branches +
      "</select></label><button type=\"submit\" class=\"rn-btn\">Switch branch</button></form></article>";
    $("rn-do-update").addEventListener("click", function () {
      runStream("Update RetroNAS", ["update"]);
    });
    $("rn-branch-form").addEventListener("submit", function (ev) {
      ev.preventDefault();
      var branch = ev.target.elements.branch.value;
      runStream("Switch branch", ["run", "--menu", "update", "--index", "07", "--confirm", "yes",
        "--field", "branch=" + branch, "--field", "yes=1"]);
    });
  }

  function renderLogs(text) {
    $("page-logs").innerHTML =
      "<div class=\"rn-toolbar\">" +
        "<button type=\"button\" class=\"rn-btn\" data-log=\"ansible\">Ansible</button>" +
        "<button type=\"button\" class=\"rn-btn\" data-log=\"journal\">Cockpit journal</button>" +
      "</div><pre class=\"rn-log\" id=\"rn-log-view\">" + escapeHtml(text) + "</pre>";
    $("page-logs").querySelectorAll("[data-log]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        spawn(["logs", "--name", btn.getAttribute("data-log")]).then(function (out) {
          $("rn-log-view").textContent = out;
        });
      });
    });
  }

  function renderMenu(menu) {
    var items = (menu.items || []).map(function (item) { return actionRow(state.menu, item); }).join("");
    var options = Object.keys((state.catalog && state.catalog.menus) || {}).sort().map(function (id) {
      return "<option value=\"" + escapeHtml(id) + "\"" + (id === state.menu ? " selected" : "") + ">" +
        escapeHtml(id) + "</option>";
    }).join("");
    $("page-menus").innerHTML =
      "<div class=\"rn-toolbar\"><label>Menu <select id=\"rn-menu-pick\">" + options + "</select></label></div>" +
      "<article class=\"rn-card\"><h2>" + escapeHtml(menu.title || state.menu) + "</h2>" +
      "<p class=\"rn-muted\">" + escapeHtml(menu.description || "") + "</p>" +
      "<table class=\"rn-table\"><thead><tr><th>Item</th><th>Type</th><th></th></tr></thead><tbody>" +
      items + "</tbody></table></article>";
    $("rn-menu-pick").addEventListener("change", function (ev) {
      state.menu = ev.target.value;
      loadMenu();
    });
    bindActionTable($("page-menus"));
  }

  function loadCatalog() {
    return spawnJson(["catalog"]).then(function (catalog) {
      state.catalog = catalog;
      $("rn-subtitle").textContent = catalog.module_count + " modules from config/menu";
      return catalog;
    });
  }

  function loadModules() {
    var args = ["modules"];
    if (state.query) args.push("--query", state.query);
    if (state.category) args.push("--category", state.category);
    return spawnJson(args).then(renderModules);
  }

  function loadServices() { return spawnJson(["services"]).then(renderServices); }
  function loadConfig() {
    return Promise.all([spawnJson(["config-get"]), spawnJson(["ai-get"])]).then(function (pair) {
      renderConfig(pair[0], pair[1]);
    });
  }
  function loadMenu() {
    return spawnJson(["menu", state.menu]).then(renderMenu);
  }

  function renderMobile(status, tokens, pairing) {
    var tokenRows = ((tokens && tokens.tokens) || []).map(function (row) {
      return "<tr><td>" + escapeHtml(row.name) + "</td><td><code>" + escapeHtml(row.id) +
        "</code></td><td>" + escapeHtml(row.prefix || "") + "</td><td>" +
        "<button type=\"button\" class=\"rn-btn danger\" data-revoke=\"" + escapeHtml(row.id) +
        "\">Revoke</button></td></tr>";
    }).join("") || "<tr><td colspan=\"4\" class=\"rn-muted\">No device tokens yet.</td></tr>";
    var qr = pairing && pairing.svg
      ? "<div class=\"rn-qr\">" + pairing.svg + "</div>"
      : "<p class=\"rn-muted\">Create a pairing code to show a QR for the phone app.</p>";
    var uri = pairing && pairing.uri ? "<p><code>" + escapeHtml(pairing.uri) + "</code></p>" : "";
    $("page-mobile").innerHTML =
      "<div class=\"rn-grid\">" +
        "<article class=\"rn-card\"><h2>RetroNAS API</h2>" +
          "<p>Service <strong>" + escapeHtml((status && status.service) || "unknown") + "</strong></p>" +
          "<p>HTTPS port <code>" + escapeHtml((status && status.port) || 8743) + "</code></p>" +
          "<p class=\"rn-muted\">Firewalld opens this port in retronas-modern and retronas-mgmt only.</p>" +
          "<p>Fingerprint<br><code>" + escapeHtml((status && status.fingerprint) || "not installed") + "</code></p>" +
          "<p>Install the <code>retronas-api</code> module if the service is missing.</p>" +
        "</article>" +
        "<article class=\"rn-card\"><h2>Pair a phone</h2>" +
          "<p>The QR encodes host, port, certificate fingerprint, and a one-time pairing token.</p>" +
          qr + uri +
          "<button type=\"button\" class=\"rn-btn primary\" id=\"rn-pair\">New pairing code</button>" +
        "</article>" +
      "</div>" +
      "<article class=\"rn-card\" style=\"margin-top:1rem\"><h2>Device tokens</h2>" +
        "<form id=\"rn-token-form\" class=\"rn-form\"><label>Device name" +
        "<input name=\"name\" type=\"text\" value=\"phone\"></label>" +
        "<button type=\"submit\" class=\"rn-btn primary\">Create token</button></form>" +
        "<p class=\"rn-muted\">The plaintext token is shown once. Stored tokens are hashed.</p>" +
        "<pre class=\"rn-log\" id=\"rn-token-once\" hidden></pre>" +
        "<table class=\"rn-table\"><thead><tr><th>Name</th><th>Id</th><th>Prefix</th><th></th></tr></thead><tbody>" +
        tokenRows + "</tbody></table></article>";
    $("rn-pair").addEventListener("click", function () {
      spawnJson(["api-pairing"]).then(function (payload) {
        renderMobile(status, tokens, payload);
      }).catch(function (err) { window.alert(err.message); });
    });
    $("rn-token-form").addEventListener("submit", function (ev) {
      ev.preventDefault();
      var name = ev.target.elements.name.value || "phone";
      spawnJson(["api-token-create", "--name", name]).then(function (created) {
        loadMobile().then(function () {
          var once = $("rn-token-once");
          if (once) {
            once.hidden = false;
            once.textContent = "Copy this token now:\n" + (created.token || "");
          }
        });
      }).catch(function (err) { window.alert(err.message); });
    });
    $("page-mobile").querySelectorAll("[data-revoke]").forEach(function (btn) {
      btn.addEventListener("click", function () {
        if (!window.confirm("Revoke this device token?")) return;
        spawnJson(["api-token-revoke", btn.getAttribute("data-revoke")]).then(loadMobile)
          .catch(function (err) { window.alert(err.message); });
      });
    });
  }

  function loadMobile() {
    return Promise.all([
      spawnJson(["api-status"]),
      spawnJson(["api-tokens"])
    ]).then(function (pair) {
      renderMobile(pair[0], pair[1], null);
    });
  }

  function refreshPage() {
    var page = state.page;
    var task;
    if (page === "dashboard") task = spawnJson(["dashboard"]).then(renderDashboard);
    else if (page === "modules") task = loadModules();
    else if (page === "services") task = loadServices();
    else if (page === "configuration") task = loadCatalog().then(loadConfig);
    else if (page === "tools") task = spawnJson(["tools"]).then(renderTools);
    else if (page === "updates") task = spawnJson(["update-check", "--fetch"]).then(renderUpdates);
    else if (page === "logs") task = spawn(["logs", "--name", "ansible"]).then(renderLogs);
    else if (page === "menus") task = loadCatalog().then(loadMenu);
    else if (page === "mobile") task = loadMobile();
    if (task) {
      task.catch(function (err) {
        var el = $("page-" + page);
        el.innerHTML = "<article class=\"rn-card\"><h2>Unable to load</h2><p>" + escapeHtml(err.message) +
          "</p><p class=\"rn-muted\">Install the RetroNAS Cockpit plugin and unlock administrative access.</p></article>";
      });
    }
  }

  document.querySelectorAll(".rn-nav button").forEach(function (btn) {
    btn.addEventListener("click", function () { showPage(btn.getAttribute("data-page")); });
  });
  $("rn-refresh").addEventListener("click", refreshPage);
  $("rn-drawer-close").addEventListener("click", function () { $("rn-drawer").hidden = true; });

  setPrivilege();
  loadCatalog().then(refreshPage).catch(refreshPage);
})();

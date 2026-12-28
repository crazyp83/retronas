(function () {
  const searchInput = document.getElementById("module-search");
  const grid = document.getElementById("module-grid");
  const empty = document.getElementById("catalog-empty");
  const status = document.getElementById("catalog-status");
  const filters = document.getElementById("category-filters");
  const heroCount = document.getElementById("hero-count");
  const statCount = document.getElementById("stat-count");

  let modules = [];
  let activeCategory = "All";

  function setCounts(count) {
    const label = count + "+";
    const exact = String(count);
    if (heroCount) heroCount.textContent = exact;
    if (statCount) statCount.textContent = exact;
    document.title = "RetroNAS fork — " + exact + " retro NAS modules";
    return label;
  }

  function renderFilters(categories) {
    const all = ["All"].concat(categories);
    filters.innerHTML = "";
    all.forEach(function (category) {
      const button = document.createElement("button");
      button.type = "button";
      button.className = "filter" + (category === activeCategory ? " is-active" : "");
      button.textContent = category;
      button.setAttribute("aria-pressed", category === activeCategory ? "true" : "false");
      button.addEventListener("click", function () {
        activeCategory = category;
        renderFilters(categories);
        renderModules();
      });
      filters.appendChild(button);
    });
  }

  function matches(module, query) {
    if (activeCategory !== "All" && module.category !== activeCategory) {
      return false;
    }
    if (!query) return true;
    return (module.keywords || "").indexOf(query) !== -1;
  }

  function renderModules() {
    const query = (searchInput.value || "").trim().toLowerCase();
    const visible = modules.filter(function (module) {
      return matches(module, query);
    });
    grid.innerHTML = "";
    visible.forEach(function (module) {
      const card = document.createElement("article");
      card.className = "module-card";
      card.innerHTML =
        "<header><h3></h3><span class=\"idx\"></span></header>" +
        "<p></p><span class=\"cat\"></span>";
      card.querySelector("h3").textContent = module.title;
      card.querySelector(".idx").textContent = module.index;
      card.querySelector("p").textContent = module.description;
      card.querySelector(".cat").textContent = module.category + " · " + module.id;
      grid.appendChild(card);
    });
    empty.hidden = visible.length !== 0;
    status.textContent = visible.length + " of " + modules.length + " modules";
  }

  function bindTabs() {
    const tabs = document.querySelectorAll(".tab");
    const panels = document.querySelectorAll(".tab-panel");
    tabs.forEach(function (tab) {
      tab.addEventListener("click", function () {
        const target = tab.getAttribute("data-tab");
        tabs.forEach(function (other) {
          const on = other === tab;
          other.classList.toggle("is-active", on);
          other.setAttribute("aria-selected", on ? "true" : "false");
        });
        panels.forEach(function (panel) {
          const on = panel.getAttribute("data-panel") === target;
          panel.classList.toggle("is-active", on);
          panel.hidden = !on;
        });
      });
    });
  }

  bindTabs();
  searchInput.addEventListener("input", renderModules);

  fetch("modules.json")
    .then(function (response) {
      if (!response.ok) throw new Error("modules.json HTTP " + response.status);
      return response.json();
    })
    .then(function (catalog) {
      modules = catalog.modules || [];
      setCounts(catalog.count || modules.length);
      renderFilters(catalog.categories || []);
      renderModules();
    })
    .catch(function (error) {
      status.textContent = "Could not load the module catalog.";
      empty.hidden = false;
      empty.textContent = error.message;
    });
})();

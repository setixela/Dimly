// Optional light/dark override. Without it the page follows the system setting.
(function () {
  var root = document.documentElement;
  var saved = null;
  try { saved = localStorage.getItem("dimly-theme"); } catch (e) {}
  if (saved === "light" || saved === "dark") root.setAttribute("data-theme", saved);
  function current() {
    var set = root.getAttribute("data-theme");
    if (set) return set;
    return window.matchMedia && matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  }
  function label(button) {
    var dark = current() === "dark";
    button.setAttribute("aria-pressed", String(dark));
    button.setAttribute("aria-label", dark ? "Switch to light theme" : "Switch to dark theme");
    button.title = dark ? "Light theme" : "Dark theme";
  }
  document.addEventListener("DOMContentLoaded", function () {
    var button = document.getElementById("theme");
    if (!button) return;
    button.hidden = false;
    label(button);
    button.addEventListener("click", function () {
      var next = current() === "dark" ? "light" : "dark";
      root.setAttribute("data-theme", next);
      try { localStorage.setItem("dimly-theme", next); } catch (e) {}
      label(button);
    });
    if (window.matchMedia) {
      var query = matchMedia("(prefers-color-scheme: dark)");
      var update = function () { label(button); };
      if (query.addEventListener) query.addEventListener("change", update);
    }
  });
})();

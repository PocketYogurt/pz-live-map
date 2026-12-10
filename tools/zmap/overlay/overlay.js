/*
 * Live player overlay for zmap.
 *
 * zmap draws the isometric map into a WebGL canvas and positions its own POI
 * labels with:
 *
 *   x = (px - camera[0]) * zoom + width  / 2
 *   y = (py - camera[1]) * zoom + height / 2
 *
 * where px = (sx - sy) * gridWidth and py = (sx + sy) * gridHeight.
 *
 * TWO THINGS HAVE TO MATCH OR THE MARKERS DRIFT:
 *
 * 1. The projection above, taken from geometry.ts and main.ts rather than
 *    re-derived.
 * 2. The coordinate space. zmap's #labels is `position: absolute; inset: 0`
 *    inside #stage, and #stage sits below the toolbar. An overlay mounted on
 *    document.body instead starts at the top of the page, so every marker is
 *    displaced upward by the toolbar height. That offset is a fixed number of
 *    pixels, which makes it look like a scaling bug: at low zoom it is a large
 *    fraction of the visible town, at high zoom it is a few pixels inside a
 *    building. This overlay therefore mounts into #stage, the canvas's own
 *    parent, so inset:0 gives exactly the space #labels uses.
 *
 * Do NOT append markers into #labels itself: zmap manages its children by index
 * and prunes `lastElementChild` down to the visible POI count, which would
 * delete our markers.
 */
(function () {
  "use strict";

  var POLL_MS = 2000;
  var players = [];
  var layer = null;
  var layerHost = null;
  var nodes = {};

  function stage() {
    var zm = window.__zmap;
    var canvas = zm && zm.canvas;
    return canvas ? canvas.parentElement : null;
  }

  function container() {
    var host = stage();
    if (!host) return null;
    if (layer && layer.isConnected && layerHost === host) return layer;
    if (layer && layer.isConnected) layer.remove();
    layer = document.createElement("div");
    layer.id = "pzlm-overlay";
    // Same geometry as #labels, which lives in the same parent.
    layer.style.cssText = [
      "position:absolute", "inset:0", "pointer-events:none",
      "overflow:hidden", "z-index:5",
    ].join(";");
    host.appendChild(layer);
    layerHost = host;
    return layer;
  }

  function makeNode(name) {
    var wrap = document.createElement("div");
    wrap.style.cssText =
      "position:absolute;left:0;top:0;will-change:transform;" +
      "transform:translate(-9999px,-9999px);";

    var dot = document.createElement("div");
    dot.className = "pzlm-dot";
    dot.style.cssText = [
      "width:12px", "height:12px", "border-radius:50%",
      "background:#3aa3ff", "border:2px solid #fff",
      "box-shadow:0 0 8px rgba(58,163,255,.95)",
      "transform:translate(-50%,-50%)", "position:absolute",
    ].join(";");

    var label = document.createElement("div");
    label.className = "pzlm-name";
    label.textContent = name;
    label.style.cssText = [
      "position:absolute", "transform:translate(-50%,-190%)",
      "white-space:nowrap", "font:12px/1.4 system-ui,sans-serif",
      "background:rgba(12,14,18,.88)", "color:#e9eef5",
      "border:1px solid #39414d", "border-radius:4px",
      "padding:1px 6px",
    ].join(";");

    wrap.appendChild(dot);
    wrap.appendChild(label);
    return wrap;
  }

  // A snapshot older than this is treated as "nobody online". See the note at
  // the top of the file for why that is the correct rule rather than a guess.
  var STALE_SECONDS = 20;

  function refresh() {
    fetch("/api/players", { cache: "no-store" })
      .then(function (r) { return r.json(); })
      .then(function (d) {
        var updated = (d && d.updated) || 0;
        var age = Math.floor(Date.now() / 1000) - updated;
        // No timestamp, or one in the future beyond a little clock skew, means
        // we cannot judge freshness - draw nothing rather than something wrong.
        if (!updated || age > STALE_SECONDS || age < -60) {
          players = [];
          return;
        }
        players = d.players || [];
      })
      .catch(function () { players = []; });
  }

  function frame() {
    var zm = window.__zmap;
    var host = zm && zm.view && zm.meta && zm.canvas ? container() : null;

    if (host) {
      var meta = zm.meta;
      var view = zm.view;
      var width = zm.canvas.clientWidth;
      var height = zm.canvas.clientHeight;
      var gw = meta.gridWidth;
      var gh = meta.gridHeight;
      var seen = {};

      for (var i = 0; i < players.length; i++) {
        var p = players[i];
        var name = String(p.username);
        seen[name] = true;

        // Same arithmetic zmap uses for its own labels.
        var wx = (p.x - p.y) * gw;
        var wy = (p.x + p.y) * gh;
        var x = Math.round((wx - view.camera[0]) * view.zoom + width / 2);
        var y = Math.round((wy - view.camera[1]) * view.zoom + height / 2);

        var node = nodes[name];
        if (!node) {
          node = makeNode(name);
          host.appendChild(node);
          nodes[name] = node;
        }
        node.style.transform = "translate(" + x + "px," + y + "px)";

        // Dim a player who is not on the layer being viewed rather than hiding
        // them: knowing someone is two floors up is still useful.
        var onLayer = (typeof p.z === "number") && (p.z === view.topLayer);
        node.style.opacity = onLayer ? "1" : "0.45";
      }

      for (var k in nodes) {
        if (!seen[k]) {
          nodes[k].remove();
          delete nodes[k];
        }
      }
    }
    requestAnimationFrame(frame);
  }

  refresh();
  setInterval(refresh, POLL_MS);
  requestAnimationFrame(frame);
})();

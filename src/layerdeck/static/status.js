/* The Printer status panel: the printer drawn with its sensor values. Everything here is read-only drawing of what the
   live data says: temperatures glow, fans spin, the filament path lights up, the bed mesh is coloured by height. */
(() => {
  const { esc, meshColor, icon, h2 } = U;
  const clamp = (x, a = 0, b = 1) => Math.max(a, Math.min(b, x));
  const lerp = (a, b, t) => a + (b - a) * t;
  let uid = 0;

  function blades(cx, cy, r, on, col = "var(--cyan)") {
    const bl = [0, 120, 240].map((a) => `<ellipse cx="${cx}" cy="${(cy - r * 0.55).toFixed(1)}" rx="${(r * 0.24).toFixed(1)}" ry="${(r * 0.42).toFixed(1)}" transform="rotate(${a} ${cx} ${cy})"/>`).join("");
    return `<g class="${on ? "sv-spin" : ""}" style="transform-origin:${cx}px ${cy}px" fill="${on ? col : "var(--mut)"}" opacity="${on ? 1 : 0.6}">${bl}<circle cx="${cx}" cy="${cy}" r="${(r * 0.17).toFixed(1)}" fill="var(--card2)"/></g>`;
  }

  // which fans spin in the drawing: the one in the top corner is the chamber's, the two on the toolhead cool the hotend and the part
  const isCirc = (n) => /circ/i.test(n);
  const isTool = (n) => /hotend|cooling|part/i.test(n);
  const prettyFan = (n) => { const t = String(n || "").replace(/\bfan\b/i, "").replace(/\s+/g, " ").trim(); return (t ? t[0].toUpperCase() + t.slice(1) : "Fan"); };

  function state(lv) {
    const st = lv.status || {}, lev = st.leveling || {}, fans = st.fans || [];
    const on = (f) => (f.speed || 0) > 0;
    const sensor = (st.filament || [])[0];
    const spool = lv.spool || null;
    const detected = sensor ? sensor.detected === true && sensor.enabled !== false : !!spool;
    const ai = st.ai ? !!((st.ai.foreign_object && st.ai.foreign_object.enabled) || (st.ai.spaghetti && st.ai.spaghetti.enabled)) : false;
    return {
      st, lev, fans, sensor, spool, detected, ai,
      nozzle: (lv.nozzle || {}).temp || 0, bed: (lv.bed || {}).temp || 0, chamber: (lv.chamber || {}).temp || 0,
      nt: (lv.nozzle || {}).target || 0, bt: (lv.bed || {}).target || 0, ct: (lv.chamber || {}).target || 0,
      light: (st.lights || []).some((l) => l.on),
      circOn: fans.some((f) => isCirc(f.name) && on(f)),
      toolOn: fans.some((f) => !isCirc(f.name) && isTool(f.name) && on(f)) || (!fans.some((f) => isCirc(f.name) || isTool(f.name)) && fans.some(on)),
      tiltOk: lev.z_tilt_applied !== false,
      colour: (spool && spool.color_hex) || "#E9B829",
    };
  }

  // the bed mesh heights as colours: the printer's own mesh when it has one, a neutral grid when it doesn't
  function meshRange(mesh) {
    const all = mesh.flat(); let lo = Math.min(...all), hi = Math.max(...all);
    if (hi - lo < 0.02) { const m = (hi + lo) / 2; lo = m - 0.01; hi = m + 0.01; }
    return [lo, hi];
  }

  function drawing(s) {
    const id = `sv${++uid}`;
    const ng = clamp((s.nozzle - 60) / 200), bg = clamp((s.bed - 35) / 70), cg = clamp((s.chamber - 24) / 30);
    const TL = [185, 300], TR = [415, 300], BR = [452, 340], BL = [148, 340];
    const P = (u, v) => { const t = [lerp(TL[0], TR[0], u), lerp(TL[1], TR[1], u)], b = [lerp(BL[0], BR[0], u), lerp(BL[1], BR[1], u)]; return [lerp(t[0], b[0], v), lerp(t[1], b[1], v)]; };
    const mesh = s.lev.mesh, rows = mesh ? mesh.length : 5, cols = mesh ? mesh[0].length : 5;
    const [lo, hi] = mesh ? meshRange(mesh) : [0, 1];
    let cells = "";
    for (let i = 0; i < rows; i++) for (let j = 0; j < cols; j++) {
      const g = 0.04, pts = [P(j / cols + g / cols, i / rows + g / rows), P((j + 1) / cols - g / cols, i / rows + g / rows), P((j + 1) / cols - g / cols, (i + 1) / rows - g / rows), P(j / cols + g / cols, (i + 1) / rows - g / rows)];
      const fill = mesh ? meshColor((mesh[i][j] - lo) / (hi - lo)) : "var(--line)";
      cells += `<polygon points="${pts.map((p) => `${p[0].toFixed(1)},${p[1].toFixed(1)}`).join(" ")}" fill="${fill}"/>`;
    }
    const tilt = s.tiltOk ? "" : `transform="rotate(-4.6 300 322)"`;
    const refLine = s.tiltOk ? "" : `<line x1="126" y1="322" x2="474" y2="322" stroke="var(--mut)" stroke-width="1.6" stroke-dasharray="5 6" opacity=".55"/>`;
    const rays = s.light ? `<ellipse cx="300" cy="200" rx="180" ry="120" fill="url(#${id}lg)" opacity=".9"/>` : "";
    const air = s.circOn ? [0, 1, 2].map((k) => `<path class="sv-flow" d="M${436 - k * 4} ${126 + k * 14} C380 ${150 + k * 10}, 360 ${230 + k * 14}, 270 ${260 + k * 10}" fill="none" stroke="var(--cyan)" stroke-width="2.2" stroke-linecap="round" stroke-dasharray="2 12" opacity=".75" style="animation-delay:${k * 0.4}s"/>`).join("") : "";
    const filCol = s.detected ? "var(--acc)" : "var(--line)", dash = s.detected ? "" : `stroke-dasharray="3 9"`;
    let fil = `<path d="M92 52 H300 V134" fill="none" stroke="${filCol}" stroke-width="4" stroke-linecap="round" ${dash}/>`;
    if (s.detected) fil += `<path class="sv-flow" d="M92 52 H300 V134" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-dasharray="1 22" opacity=".8"/>`;
    const node = !s.sensor ? "" : (s.detected
      ? `<circle cx="190" cy="52" r="12" fill="var(--goodbg)" stroke="var(--good)" stroke-width="3"/><path d="M184 52l4 4 8-9" fill="none" stroke="var(--good)" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>`
      : `<circle cx="190" cy="52" r="12" fill="var(--card2)" stroke="var(--mut)" stroke-width="3" stroke-dasharray="4 3"/>`);
    const spool = `<circle cx="58" cy="52" r="34" fill="var(--card)" stroke="var(--line)" stroke-width="3"/><circle cx="58" cy="52" r="25" fill="${s.detected ? esc(s.colour) : "var(--line)"}"/><circle cx="58" cy="52" r="25" fill="none" stroke="rgba(0,0,0,.14)" stroke-width="1" stroke-dasharray="2 5"/><circle cx="58" cy="52" r="9" fill="var(--card2)" stroke="var(--line)" stroke-width="2"/>`;
    const eye = `<circle cx="300" cy="100" r="15" fill="var(--card)" stroke="${s.ai ? "var(--cyan)" : "var(--line)"}" stroke-width="3"/>${s.ai ? `<circle class="sv-pulse" cx="300" cy="100" r="22" fill="none" stroke="var(--cyan)" stroke-width="1.5" opacity=".45"/>` : ""}<g transform="translate(290 90)" fill="none" stroke="${s.ai ? "var(--cyant)" : "var(--mut)"}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M0 10s4-7 10-7 10 7 10 7-4 7-10 7S0 10 0 10z"/><circle cx="10" cy="10" r="3"/></g>`;
    // a temperature tag: a small dial (arc, tick marks lit up to the value, a mark at the target), the name and a status line
    const polar = (cx, cy, r, a) => [cx + r * Math.cos((a * Math.PI) / 180), cy + r * Math.sin((a * Math.PI) / 180)];
    const arc = (cx, cy, r, a0, a1) => { const [x0, y0] = polar(cx, cy, r, a0), [x1, y1] = polar(cx, cy, r, a1); return `M${x0.toFixed(1)} ${y0.toFixed(1)} A${r} ${r} 0 ${a1 - a0 > 180 ? 1 : 0} 1 ${x1.toFixed(1)} ${y1.toFixed(1)}`; };
    const TAG_W = 142, TAG_H = 56;
    const tag = (x, y, label, val, max, target, col, note, noteCol) => {
      const gid = `${id}t${label}`, cx = x + 31, cy = y + TAG_H / 2, r = 14, a0 = 135, sw = 270;
      const frac = clamp((val || 0) / max);
      let ticks = "";
      for (let i = 0; i <= 27; i++) {
        const ang = a0 + (sw * i) / 27, major = i % 3 === 0, [x1, y1] = polar(cx, cy, r + 4.5, ang), [x2, y2] = polar(cx, cy, r + (major ? 6.9 : 6.1), ang);
        ticks += `<line x1="${x1.toFixed(1)}" y1="${y1.toFixed(1)}" x2="${x2.toFixed(1)}" y2="${y2.toFixed(1)}" stroke="${i / 27 <= frac + 1e-6 ? col : "var(--line)"}" stroke-width="${major ? 1.2 : 0.85}" stroke-linecap="round"/>`;
      }
      let mark = "";
      if (target > 0) { const ta = a0 + sw * clamp(target / max), [x1, y1] = polar(cx, cy, r - 3.6, ta), [x2, y2] = polar(cx, cy, r + 3.6, ta); mark = `<line x1="${x1.toFixed(1)}" y1="${y1.toFixed(1)}" x2="${x2.toFixed(1)}" y2="${y2.toFixed(1)}" stroke="var(--text)" stroke-width="2.2" stroke-linecap="round"/>`; }
      const tx = x + 62;
      return `<g role="img" aria-label="${label} ${Math.round(val)} degrees, ${note}"><rect x="${x}" y="${y}" width="${TAG_W}" height="${TAG_H}" rx="14" fill="var(--card)" stroke="var(--line)" stroke-width="2"/>
<defs><linearGradient id="${gid}" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="${col}" stop-opacity=".55"/><stop offset="1" stop-color="${col}"/></linearGradient></defs>
${ticks}<circle cx="${cx}" cy="${cy}" r="${r - 2.5}" fill="var(--card2)"/><path d="${arc(cx, cy, r, a0, a0 + sw)}" fill="none" stroke="var(--line)" stroke-width="4.5" stroke-linecap="round"/>${frac > 0.01 ? `<path d="${arc(cx, cy, r, a0, a0 + sw * frac)}" fill="none" stroke="url(#${gid})" stroke-width="4.5" stroke-linecap="round"/>` : ""}${mark}
<text x="${cx}" y="${cy + 3.2}" text-anchor="middle" style="font:600 9px 'JetBrains Mono',ui-monospace,monospace;fill:var(--text)">${Math.round(val)}°</text>
<text x="${tx}" y="${y + 19}" style="font:700 12px 'Hanken Grotesk',system-ui,sans-serif;fill:var(--text)">${label}</text>
<text x="${tx}" y="${y + 33}" style="font:500 10px 'JetBrains Mono',ui-monospace,monospace;fill:var(--mut)">${target > 0 ? `target ${Math.round(target)}°` : "no target"}</text>
<text x="${tx}" y="${y + 46}" style="font:700 9.5px 'Hanken Grotesk',system-ui,sans-serif;fill:${noteCol}">${note}</text></g>`;
    };
    const heat = (temp, target, passive) => target > 0 ? (temp < target - 3 ? ["Heating up", "var(--acct)"] : ["At target", "var(--good)"])
      : passive ? (temp >= 30 ? ["Passive heat", "var(--cyant)"] : ["Passive", "var(--mut)"]) : temp >= 50 ? ["Cooling down", "var(--mut)"] : ["Off", "var(--mut)"];
    const nozzleGlow = `<polygon points="288,176 312,176 300,196" fill="var(--mut)"/><ellipse cx="300" cy="196" rx="22" ry="16" fill="#FF6A1A" opacity="${(ng * 0.9).toFixed(2)}" filter="url(#${id}bl)"/><circle cx="300" cy="195" r="4" fill="${ng > 0.2 ? "#FFB070" : "var(--line)"}"/>`;
    const bedGlow = `<ellipse cx="300" cy="350" rx="165" ry="14" fill="#EF4444" opacity="${(bg * 0.7).toFixed(2)}" filter="url(#${id}bl)"/>`;
    const label = s.tiltOk ? "Bed level" : "Bed drawn tilted: tilt not adjusted yet";
    return `<svg viewBox="14 6 496 446" width="100%" role="img" aria-label="Printer drawing: nozzle ${Math.round(s.nozzle)} degrees, bed ${Math.round(s.bed)} degrees, chamber ${Math.round(s.chamber)} degrees, case light ${s.light ? "on" : "off"}, ${s.tiltOk ? "bed level" : "bed tilt not adjusted yet"}">
<defs><radialGradient id="${id}lg"><stop offset="0" stop-color="#F5C451" stop-opacity=".55"/><stop offset="1" stop-color="#F5C451" stop-opacity="0"/></radialGradient>
<linearGradient id="${id}gl" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".55"/><stop offset=".5" stop-color="#fff" stop-opacity="0"/></linearGradient>
<filter id="${id}bl" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="9"/></filter></defs>
${fil}${spool}${node}
<rect x="110" y="104" width="380" height="300" rx="30" fill="var(--card)" stroke="var(--line)" stroke-width="3"/>
<rect x="118" y="112" width="364" height="284" rx="24" fill="var(--cyan)" opacity="${(0.05 + cg * 0.2).toFixed(2)}"/>
${rays}
<rect x="150" y="118" width="300" height="8" rx="4" fill="${s.light ? "var(--amb)" : "var(--line)"}"/>
${air}
<rect x="136" y="142" width="328" height="10" rx="5" fill="var(--line)"/>
<rect x="268" y="132" width="64" height="46" rx="12" fill="var(--card2)" stroke="var(--line)" stroke-width="3"/>
${blades(286, 152, 11, s.toolOn)}${blades(314, 152, 11, s.toolOn)}
${nozzleGlow}${eye}
<g transform="translate(0 -26)">${refLine}<g ${tilt}>${bedGlow}<polygon points="${TL.join(",")} ${TR.join(",")} ${BR.join(",")} ${BL.join(",")}" fill="var(--card2)" stroke="var(--line)" stroke-width="3"/>${cells}<polygon points="${BL.join(",")} ${BR.join(",")} ${BR[0]},${BR[1] + 12} ${BL[0]},${BL[1] + 12}" fill="var(--line)"/></g></g>
<circle cx="452" cy="144" r="26" fill="var(--card2)" stroke="var(--line)" stroke-width="3"/>${blades(452, 144, 19, s.circOn)}
<path d="M118 112 L250 112 L150 396 L118 396 Z" fill="url(#${id}gl)" opacity=".10"/>
${tag(130, 160, "Nozzle", s.nozzle, 300, s.nt, "#FF6A1A", ...heat(s.nozzle, s.nt, false))}${tag(130, 332, "Chamber", s.chamber, 65, s.ct, "#12B5A2", ...heat(s.chamber, s.ct, true))}${tag(328, 332, "Bed", s.bed, 120, s.bt, "#EF4444", ...heat(s.bed, s.bt, false))}
<text x="300" y="432" text-anchor="middle" style="font:500 12px 'Hanken Grotesk',system-ui,sans-serif;fill:var(--mut)">${label}</text>
</svg>`;
  }


  function fanRing(name, p) {
    const on = p > 0, circ = 2 * Math.PI * 29, g = `svg${++uid}`;
    const arc = on ? `<circle cx="38" cy="38" r="29" fill="none" stroke="url(#${g})" stroke-width="7" stroke-linecap="round" stroke-dasharray="${(circ * Math.min(p, 1)).toFixed(1)} ${circ.toFixed(1)}" transform="rotate(-90 38 38)" style="filter:drop-shadow(0 0 5px var(--cyan))"/>` : "";
    const label = `${prettyFan(name)}`;
    return `<div class="sv-fan"><svg width="76" height="76" viewBox="0 0 76 76" role="img" aria-label="${esc(label)} fan, ${on ? Math.round(p * 100) + " percent" : "off"}"><defs><linearGradient id="${g}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#12B5A2"/><stop offset="1" stop-color="#43D9C5"/></linearGradient></defs><circle cx="38" cy="38" r="29" fill="none" stroke="var(--line)" stroke-width="7"/>${arc}${blades(38, 38, 17, on)}</svg><b>${esc(label)}</b><span class="mono" style="color:${on ? "var(--cyant)" : "var(--mut)"}">${on ? Math.round(p * 100) + "%" : "Off"}</span></div>`;
  }

  function filamentTile(s) {
    const on = s.detected, col = esc(s.colour);
    const cap = !s.sensor ? ["No filament sensor", "off"] : s.sensor.enabled === false ? ["Sensor off", "off"] : on ? ["Filament detected", "good"] : ["No filament detected", "bad"];
    const line = on ? `<path d="M66 48 H190" stroke="var(--acc)" stroke-width="5" stroke-linecap="round"/><path class="sv-flow" d="M66 48 H190" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-dasharray="1 20" opacity=".8"/>` : `<path d="M66 48 H190" stroke="var(--line)" stroke-width="4" stroke-linecap="round" stroke-dasharray="3 9"/>`;
    const node = !s.sensor ? "" : on ? `<circle cx="128" cy="48" r="13" fill="var(--goodbg)" stroke="var(--good)" stroke-width="3.5"/><path d="M122 48l4 4 8-9" fill="none" stroke="var(--good)" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>` : `<circle cx="128" cy="48" r="13" fill="var(--card2)" stroke="var(--mut)" stroke-width="3" stroke-dasharray="4 3"/>`;
    return `<div class="sv-tile" style="grid-column:span 6"><div class="sv-tt">Filament</div><svg viewBox="0 0 250 96" width="100%" role="img" aria-label="Filament path: ${cap[0]}"><circle cx="34" cy="48" r="30" fill="var(--card)" stroke="var(--line)" stroke-width="3"/><circle cx="34" cy="48" r="22" fill="${on ? col : "var(--line)"}"/><circle cx="34" cy="48" r="8" fill="var(--card2)" stroke="var(--line)" stroke-width="2"/>${line}<rect x="190" y="22" width="46" height="52" rx="12" fill="var(--card)" stroke="var(--line)" stroke-width="3"/><path d="M213 74v14" stroke="var(--mut)" stroke-width="4" stroke-linecap="round"/>${node}</svg><div class="sv-st ${cap[1]}">${cap[0]}</div></div>`;
  }

  function bedTile(s) {
    const mesh = s.lev.mesh, ok = s.tiltOk;
    let squares = "", legend = "", range = "";
    if (mesh) {
      const [lo, hi] = meshRange(mesh), rows = mesh.length, cols = mesh[0].length, cell = Math.min(130 / cols, 130 / rows);
      squares = mesh.map((row, i) => row.map((v, j) => `<rect x="${4 + j * cell}" y="${4 + i * cell}" width="${cell - 3}" height="${cell - 3}" rx="4" fill="${meshColor((v - lo) / (hi - lo))}"/>`).join("")).join("");
      legend = `<rect x="146" y="68" width="98" height="8" rx="4" fill="url(#sv-lgd)"/>`;
      range = `<text x="146" y="92" class="mono" style="font-size:10px;fill:var(--mut)">${lo.toFixed(2)}</text><text x="244" y="92" text-anchor="end" class="mono" style="font-size:10px;fill:var(--mut)">+${hi.toFixed(2)} mm</text>`;
    } else {
      // nothing to draw: an empty, dashed grid with a caption, centred in the tile, and no slider or scale
      const cells = [];
      for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++) cells.push(`<rect x="${85 + j * 20}" y="${12 + i * 20}" width="17" height="17" rx="4" fill="none" stroke="var(--mut)" stroke-opacity=".45" stroke-width="1.8" stroke-dasharray="3 3"/>`);
      squares = cells.join("") + `<text x="125" y="116" text-anchor="middle" style="font-size:12px;fill:var(--mut)">No mesh loaded</text>`;
    }
    const cap = ok ? ["Tilt adjusted", "good"] : ["Tilt not adjusted yet", "warn"];
    const grad = `<defs><linearGradient id="sv-lgd"><stop offset="0" stop-color="${meshColor(0)}"/><stop offset=".5" stop-color="${meshColor(0.5)}"/><stop offset="1" stop-color="${meshColor(1)}"/></linearGradient></defs>`;
    return `<div class="sv-tile" style="grid-column:span 6"><div class="sv-tt">Bed mesh${s.lev.mesh_profile ? ` <span class="mono" style="font-weight:500">· ${esc(s.lev.mesh_profile)}</span>` : ""}</div><svg viewBox="0 0 250 136" width="100%" role="img" aria-label="Bed mesh map, ${cap[0]}">${grad}${squares}${mesh ? `<rect x="146" y="22" width="98" height="22" rx="11" fill="var(--card)" stroke="var(--line)" stroke-width="2"/><line x1="195" y1="22" x2="195" y2="44" stroke="var(--line)" stroke-width="2"/><circle cx="${146 + (ok ? 49 : 72)}" cy="33" r="8" fill="${ok ? "var(--good)" : "var(--amb)"}"/>` : ""}${legend}${range}</svg><div class="sv-st ${cap[1]}">${cap[0]}</div></div>`;
  }

  const EYE = `<path d="M0 12s4-7 12-7 12 7 12 7-4 7-12 7S0 12 0 12z"/><circle cx="12" cy="12" r="3"/>`;
  const SPG = `<path d="M1 7c4-4 6 4 11 0s7-4 11 0M1 13c4-4 6 4 11 0s7-4 11 0M1 19c4-4 6 4 11 0s7-4 11 0"/>`;
  function detCard(name, on, label, glyph) {
    const col = on ? "var(--cyant)" : "var(--mut)";
    return `<div class="sv-ai"><svg width="52" height="52" viewBox="0 0 52 52" aria-hidden="true"><circle cx="26" cy="26" r="21" fill="var(--card2)" stroke="${on ? "var(--cyan)" : "var(--line)"}" stroke-width="3"/>${on ? `<circle class="sv-pulse" cx="26" cy="26" r="24" fill="none" stroke="var(--cyan)" stroke-width="1.5" opacity=".4"/>` : ""}<g transform="translate(14 14)" fill="none" stroke="${col}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${glyph}</g></svg><div style="min-width:0"><b>${name}</b><div class="mono" style="font-size:11px;color:${col}">${label}</div></div></div>`;
  }
  function lightCard(on) {
    return `<div class="sv-ai"><svg width="52" height="52" viewBox="0 0 52 52" role="img" aria-label="Case light ${on ? "on" : "off"}">${on ? `<circle cx="26" cy="26" r="24" fill="var(--amb)" opacity=".28"/>` : ""}<path d="M26 8a13 13 0 00-7 24v5h14v-5A13 13 0 0026 8z" fill="${on ? "var(--amb)" : "var(--card)"}" stroke="${on ? "var(--amb)" : "var(--mut)"}" stroke-width="2.2"/><path d="M21 42h10M23 47h6" stroke="var(--mut)" stroke-width="2.2" stroke-linecap="round"/></svg><div style="min-width:0"><b>Case light</b><div class="mono" style="font-size:11px;color:${on ? "var(--good)" : "var(--mut)"}">${on ? "On" : "Off"}</div></div></div>`;
  }
  function detectionTile(s) {
    const ai = s.st.ai, cards = [];
    const lvl = (d) => (d.enabled ? `On · ${esc(d.sensitivity || "")}` : "Off");
    if (ai) {
      if (ai.foreign_object) cards.push(detCard("Foreign object", ai.foreign_object.enabled, lvl(ai.foreign_object), EYE));
      if (ai.spaghetti) cards.push(detCard("Spaghetti", ai.spaghetti.enabled, lvl(ai.spaghetti), SPG));
    }
    if ((s.st.lights || []).length) cards.push(lightCard(s.light));
    if (!cards.length) return "";
    const alert = ai && ai.error ? `<span style="color:var(--bad);font-weight:600"> · ${esc(ai.error)}${ai.count ? ` ×${ai.count}` : ""}</span>` : ai ? ` <span style="font-weight:500">· ${ai.count || 0} alerts</span>` : "";
    return `<div class="sv-tile" style="grid-column:span 12"><div class="sv-tt">Detection${(s.st.lights || []).length ? " and light" : ""}${alert}</div><div class="sv-ais">${cards.join("")}</div></div>`;
  }

  // the whole panel as HTML
  function panel(lv) {
    const s = state(lv), ph = lv.phase, seq = lv.sequence, st = s.st;
    const printing = lv.state === "printing" || lv.state === "paused";
    let head = "Ready", sub = "";
    if (ph && ph.busy) { head = ph.text || ph.main_label; sub = ph.text && ph.main_label !== head ? ph.main_label : ""; }
    else if (printing) { head = lv.state === "paused" ? "Paused" : "Printing"; sub = lv.total_layers ? `Layer ${lv.layer ?? "–"} of ${lv.total_layers}` : ""; }
    const check = `<svg width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 12l5 5L20 6"/></svg>`;
    const steps = seq && (printing || seq.steps.length > 1) ? seq.steps.map((x) => (x.state === "done" ? `<span class="step done">${check} ${esc(x.label)}</span>` : `<span class="step now"><span class="pulse" style="width:8px;height:8px;border-radius:4px;background:var(--acc)"></span>${esc(x.label)}</span>`)).join("") : "";
    const k = st.klippy, bad = k && k.state && k.state !== "ready";
    const kl = k ? (bad ? `<span class="sv-kl bad">${icon("shield", 14, 2)}Klipper: ${esc(k.state)}</span>` : `<span class="sv-kl"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="10"/><path d="M7 12l4 4 6-8"/></svg>Klipper ready</span>`) : "";
    const notice = bad && k.message ? `<div class="notice">${esc(k.message)}</div>` : "";
    const tiles = [
      s.fans.length ? `<div class="sv-tile" style="grid-column:span 12"><div class="sv-tt">Fans</div><div class="sv-fans">${s.fans.map((f) => fanRing(f.name, f.speed || 0)).join("")}</div></div>` : "",
      st.filament ? filamentTile(s) : "",
      st.leveling ? bedTile(s) : "",
      detectionTile(s),
    ].join("");
    return `<div class="between" style="flex-wrap:wrap;gap:10px">${h2("gauge", "Printer status")}<div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap">${ph && ph.step && ph.busy ? `<span class="chip printing">Step ${ph.step}</span>` : ""}${kl}</div></div>
      <div style="display:flex;align-items:baseline;gap:12px;flex-wrap:wrap"><span style="font-family:'Bricolage Grotesque',system-ui,sans-serif;font-size:28px;font-weight:600">${esc(head)}</span>${sub ? `<span class="muted">${esc(sub)}</span>` : ""}</div>
      ${notice}${steps ? `<div class="steps" aria-label="Steps so far">${steps}</div>` : ""}
      <div class="sv-body"><div class="sv-stage"><div class="sv-draw">${drawing(s)}</div></div>${tiles ? `<div class="sv-grid">${tiles}</div>` : ""}</div>`;
  }

  window.SV = { panel };
})();

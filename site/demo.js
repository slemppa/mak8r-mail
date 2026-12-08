// Interactive mock of the app on the landing page: click or j/k/Enter/e/Esc, swipe the panel on touch.
(() => {
  const mails = [
    { group: "Tänään", from: "Laura Niemi", subject: "Tilinpäätöksen aikataulu", when: "9.41", unread: true,
      body: ["Hei!", "Tilinpäätöksen luonnos on valmis tarkastettavaksi perjantaina. Ehditkö katsoa sen läpi ennen maanantain palaveria?", "Laura"] },
    { group: "Tänään", from: "Verkkokauppa", subject: "Kuitti tilauksesta #20418", when: "8.15", unread: true,
      body: ["Kiitos tilauksestasi!", "Tilaus #20418, yhteensä 89,90 €. Kuitti on liitteenä PDF-muodossa."] },
    { group: "Eilen", from: "Tiimi", subject: "Viikkopalaverin muistiinpanot", when: "ke", unread: true,
      body: ["Muistiinpanot eiliseltä: julkaisu siirtyy ensi viikolle, ja asiakastapaaminen sovitaan torstaille."] },
    { group: "Eilen", from: "Mikko Laine", subject: "Re: Tarjous verkkosivuista", when: "ke", unread: false,
      body: ["Kiitos tarjouksesta. Näyttää hyvältä, jatketaan tällä mallilla.", "Mikko"] },
    { group: "Viimeiset 7 päivää", from: "Pankki", subject: "Kuukauden tiliote on valmis", when: "ma", unread: false,
      body: ["Syyskuun tiliote on nähtävissä verkkopankissa."] },
    { group: "Viimeiset 7 päivää", from: "Uutiskirje", subject: "Syksyn parhaat työkalut pienyrittäjälle", when: "su", unread: false,
      body: ["Tässä kuussa esittelemme viisi työkalua, jotka säästävät aikaa arjessa."] },
  ];

  const list = document.getElementById("list");
  const peek = document.getElementById("peek");
  const count = document.getElementById("count");
  const demo = document.getElementById("demo");
  if (!list || !peek) return;

  let selected = -1;
  let open = false;

  function render() {
    const hadFocus = list.contains(document.activeElement);
    list.innerHTML = "";
    const title = document.createElement("div");
    title.className = "title";
    title.setAttribute("role", "presentation");
    title.textContent = "Inbox";
    list.append(title);
    let group = null;
    mails.forEach((m, i) => {
      if (m.group !== group) {
        group = m.group;
        const h = document.createElement("div");
        h.className = "group";
        h.setAttribute("role", "presentation");
        h.textContent = group;
        list.append(h);
      }
      const row = document.createElement("div");
      row.className = "row" + (m.unread ? " unread" : "") + (i === selected ? " sel" : "");
      row.setAttribute("role", "option");
      row.setAttribute("aria-selected", i === selected ? "true" : "false");
      row.tabIndex = i === Math.max(selected, 0) ? 0 : -1;
      row.innerHTML = `<span class="u"></span><span class="from"></span><span class="subj"></span><span class="when"></span>`;
      row.querySelector(".from").textContent = m.from;
      row.querySelector(".subj").textContent = m.subject;
      row.querySelector(".when").textContent = m.when;
      row.addEventListener("click", () => { select(i); openPeek(); list.querySelector(".row.sel")?.focus(); });
      list.append(row);
    });
    count.textContent = String(mails.filter((m) => m.unread).length || "");
    if (hadFocus) (list.querySelector(".row.sel") || list.querySelector(".row"))?.focus();
  }

  function select(i) {
    selected = Math.max(0, Math.min(mails.length - 1, i));
    if (open) openPeek(); else render();
  }

  // Paneeli liikkuu jousella (BRAND: springSheet, vaimennus 0.86, vaste 0.3 s). Jousi lähtee aina
  // ruudulla näkyvästä kohdasta ja nykyisestä nopeudesta, joten sen voi napata kesken liikkeen.
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
  const SHEET = { damping: 0.86, response: 0.3 };
  let x = null, v = 0, target = 0, raf = 0, last = 0;

  const closedX = () => peek.offsetWidth + 80; // varjo pysyy ikkunan ulkopuolella
  const setX = (px) => { x = px; peek.style.transform = `translateX(${px}px)`; };

  function settle() {
    raf = 0;
    if (!open) { peek.classList.remove("shown"); peek.inert = true; }
  }

  function step(now) {
    const dt = Math.min((now - last) / 1000, 1 / 30);
    last = now;
    const k = (2 * Math.PI / SHEET.response) ** 2;
    const c = (4 * Math.PI * SHEET.damping) / SHEET.response;
    v += (-k * (x - target) - c * v) * dt;
    setX(x + v * dt);
    if (Math.abs(x - target) < 0.5 && Math.abs(v) < 5) { setX(target); v = 0; settle(); return; }
    raf = requestAnimationFrame(step);
  }

  function springTo(t, velocity) {
    target = t;
    if (velocity !== undefined) v = velocity;
    if (reduceMotion.matches) { // ristihäivytys CSS:ssä, ei liukumaa
      cancelAnimationFrame(raf); raf = 0; peek.style.transform = ""; x = null;
      if (!open) { peek.classList.remove("shown"); peek.inert = true; }
      return;
    }
    if (x === null) setX(closedX());
    if (!raf) { last = performance.now(); raf = requestAnimationFrame(step); }
  }

  function openPeek() {
    const m = mails[selected];
    if (!m) return;
    m.unread = false;
    document.getElementById("p-subject").textContent = m.subject;
    document.getElementById("p-from").textContent = m.from;
    document.getElementById("p-av").textContent = m.from[0];
    document.getElementById("p-when").textContent = m.when;
    const body = document.getElementById("p-body");
    body.innerHTML = "";
    m.body.forEach((t) => { const p = document.createElement("p"); p.textContent = t; body.append(p); });
    if (!open) {
      open = true;
      peek.inert = false;
      peek.classList.add("shown", "open");
      springTo(0);
    }
    render();
  }

  function closePeek(velocity) {
    if (!open) return;
    open = false;
    peek.classList.remove("open");
    springTo(closedX(), velocity);
    if (peek.contains(document.activeElement)) list.querySelector(".row.sel")?.focus();
  }

  function archive() {
    if (selected < 0 || !mails.length) return;
    mails.splice(selected, 1);
    if (!mails.length) { closePeek(); selected = -1; render(); return; }
    selected = Math.min(selected, mails.length - 1);
    if (open) openPeek(); else render();
  }

  peek.addEventListener("click", (e) => {
    const act = e.target.closest("[data-act]")?.dataset.act;
    if (act === "archive") archive();
    else if (act === "close") closePeek();
  });

  // Kosketuksella paneelin voi pyyhkäistä kiinni: se seuraa sormea 1:1, vastustaa vasemmalle
  // (kumilenkki) ja irrotuksessa nopeus projisoidaan ja siirretään jouselle.
  let drag = null;
  const rubberband = (over, dim, c = 0.55) => (over * dim * c) / (dim + c * Math.abs(over));
  const project = (vel, d = 0.998) => (vel / 1000) * d / (1 - d);

  peek.addEventListener("pointerdown", (e) => {
    if (e.pointerType === "mouse" || !open || drag || reduceMotion.matches || e.target.closest("button")) return;
    drag = { id: e.pointerId, sx: e.clientX, sy: e.clientY, from: x ?? 0, active: false, samples: [] };
  });
  peek.addEventListener("pointermove", (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    const dx = e.clientX - drag.sx, dy = e.clientY - drag.sy;
    if (!drag.active) {
      if (Math.abs(dy) > 10 && Math.abs(dy) > Math.abs(dx)) { drag = null; return; } // pystyvieritys voitti
      if (Math.abs(dx) < 10) return;
      drag.active = true;
      drag.sx = e.clientX; // ei hyppäystä kynnyksen verran
      try { peek.setPointerCapture(e.pointerId); } catch {}
      cancelAnimationFrame(raf); raf = 0; v = 0;
      return;
    }
    const raw = drag.from + (e.clientX - drag.sx);
    setX(raw < 0 ? -rubberband(-raw, peek.offsetWidth) : raw);
    drag.samples.push([e.timeStamp, x]);
    if (drag.samples.length > 6) drag.samples.shift();
  });
  function endDrag(e) {
    if (!drag || e.pointerId !== drag.id) return;
    const d = drag; drag = null;
    if (!d.active) return;
    const s = d.samples.filter(([t]) => e.timeStamp - t < 100);
    const vel = s.length > 1 ? ((s[s.length - 1][1] - s[0][1]) / (s[s.length - 1][0] - s[0][0])) * 1000 : 0;
    if (x + project(vel) > peek.offsetWidth / 2) closePeek(vel);
    else springTo(0, vel);
  }
  peek.addEventListener("pointerup", endDrag);
  peek.addEventListener("pointercancel", endDrag);

  // Näppäimet toimivat, kun demo on näkyvissä eikä fokus ole muualla sivulla (linkissä tai kentässä).
  let visible = false;
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; }, { threshold: 0.4 }).observe(demo);

  document.addEventListener("keydown", (e) => {
    if (!visible || e.metaKey || e.ctrlKey || e.altKey) return;
    const a = document.activeElement;
    const inDemo = demo.contains(a);
    if (a && a !== document.body && !inDemo) return;
    const k = e.key;
    if (k === "j" || (inDemo && k === "ArrowDown")) select(selected + 1);
    else if (k === "k" || (inDemo && k === "ArrowUp")) select(selected - 1);
    else if ((k === "Enter" && !(a instanceof HTMLButtonElement)) || k === "o") { if (selected < 0) select(0); openPeek(); }
    else if (k === "Escape" || k === "u") closePeek();
    else if (k === "e") archive();
    else return;
    e.preventDefault();
  });

  peek.inert = true;
  render();
})();

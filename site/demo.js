// Interactive mock of the app on the landing page: click or j/k/Enter/e/Esc.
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
      row.addEventListener("click", () => { select(i); openPeek(); });
      list.append(row);
    });
    count.textContent = String(mails.filter((m) => m.unread).length || "");
  }

  function select(i) {
    selected = Math.max(0, Math.min(mails.length - 1, i));
    if (open) openPeek(); else render();
  }

  function openPeek() {
    const m = mails[selected];
    if (!m) return;
    m.unread = false;
    open = true;
    document.getElementById("p-subject").textContent = m.subject;
    document.getElementById("p-from").textContent = m.from;
    document.getElementById("p-av").textContent = m.from[0];
    document.getElementById("p-when").textContent = m.when;
    const body = document.getElementById("p-body");
    body.innerHTML = "";
    m.body.forEach((t) => { const p = document.createElement("p"); p.textContent = t; body.append(p); });
    peek.classList.add("open");
    render();
  }

  function closePeek() {
    open = false;
    peek.classList.remove("open");
  }

  function archive() {
    if (selected < 0 || !mails.length) return;
    mails.splice(selected, 1);
    if (!mails.length) { closePeek(); selected = -1; render(); return; }
    selected = Math.min(selected, mails.length - 1);
    if (open) openPeek(); else render();
  }

  // Keys work while the demo is on screen, as long as the visitor is not typing somewhere.
  let visible = false;
  new IntersectionObserver(([e]) => { visible = e.isIntersecting; }, { threshold: 0.4 }).observe(demo);

  document.addEventListener("keydown", (e) => {
    if (!visible || e.metaKey || e.ctrlKey || e.altKey) return;
    if (/^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName || "")) return;
    const k = e.key;
    if (k === "j" || k === "ArrowDown") select(selected + 1);
    else if (k === "k" || k === "ArrowUp") select(selected - 1);
    else if (k === "Enter" || k === "o") { if (selected < 0) select(0); openPeek(); }
    else if (k === "Escape" || k === "u") closePeek();
    else if (k === "e") archive();
    else return;
    e.preventDefault();
  });

  render();
})();

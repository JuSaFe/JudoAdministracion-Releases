// La web de los entrenadores. Sin bibliotecas ni nada de fuera: la wifi de entrenadores no tiene
// internet, y todo lo que necesita la página lo sirve el propio servicio.
//
// Pensada para el iPhone 17 (ver estilos.css): título grande arriba, barra de pestañas flotante abajo.
//
// Todo el texto que viene del servidor (nombres, clubes) se pone con textContent, nunca como HTML.
//
// Ningún texto va escrito aquí: los da el servidor al arrancar, en el idioma elegido o en el del
// navegador (ver /api/textos y Documentación/06-Internacionalizacion.md), y se ponen con t().
//
// La «agrupación» es el club en un autonómico, la comunidad en un nacional y el país en un
// internacional: la decide el ámbito del evento, y la sesión trae cómo rotularla (etiqueta, todos).
"use strict";

(function () {
  const app = document.getElementById("app");
  const CADA = 8000; // cada cuánto se pregunta si hay novedades
  const PREFERENCIAS = "judo-entrenadores";
  // Los competidores que el entrenador ha marcado con la estrella, por su inscripción. Se guardan en
  // ESTE móvil (como las demás preferencias): son cosa de quien mira, no de la competición, y así
  // valen igual en los tres modos de entrada, también con la contraseña común.
  const FAVORITOS = "judo-entrenadores-favoritos";

  let estado = { sesion: null, panel: null, etiqueta: null, pestana: "competidores", agrupacion: "", evento: "", busqueda: "", conectado: true, alineacion: null, ordenEquipo: null };
  let temporizador = null;

  // ── Textos ──────────────────────────────────────────────────────────────────────────────────

  // Lo justo para decir que no hay conexión si ni siquiera se han podido pedir los textos.
  let T = {
    SinConexion: "Sin conexión",
    SinConexionTexto: "No se llega al servidor. Comprueba que estás conectado a la wifi de entrenadores.",
    Reintentar: "Reintentar",
  };
  let idioma = "es";
  let idiomas = [];
  const COOKIE_IDIOMA = "judo-idioma";

  // El texto de una clave, con {0}, {1}… rellenos con lo que venga detrás.
  function t(clave, ...args) {
    const texto = T[clave] ?? clave;
    return texto.replace(/\{(\d+)(?::[^}]*)?\}/g, (_, i) => args[i] ?? "");
  }

  // Qué forma toca la decide el navegador con las reglas del idioma de la página (CLDR), igual que
  // Idiomas/Plural en el servidor: la clave de «uno» es la categoría «one» y la de «varios» trae las
  // demás que tenga el idioma, separadas por «|», en este orden (zero, two, few, many, other). En
  // portugués se pide «pt-PT»: el «pt» a secas es el de Brasil y trata el 0 como singular.
  const FORMAS = {
    ru: ["few", "many"], uk: ["few", "many"], pl: ["few", "many"],
    cs: ["few", "other"], sk: ["few", "other"], hr: ["few", "other"], sr: ["few", "other"],
    lt: ["few", "other"], ro: ["few", "other"],
    lv: ["zero", "other"], he: ["two", "other"], ar: ["zero", "two", "few", "many", "other"],
  };

  function plural(n, uno, varios) {
    let forma = n === 1 ? "one" : "other";
    try { forma = new Intl.PluralRules(idioma === "pt" ? "pt-PT" : idioma).select(n); } catch { }
    // Como en el servidor: un «uno» sin número solo vale para el 1.
    if (forma === "one" && (n === 1 || (T[uno] ?? uno).includes("{0"))) return t(uno, n);

    const formas = (T[varios] ?? varios).split("|");
    const orden = FORMAS[idioma.split("-")[0]] || ["other"];
    const i = orden.indexOf(forma);
    const texto = i >= 0 && i < formas.length ? formas[i] : formas[formas.length - 1];
    return texto.replace(/\{(\d+)(?::[^}]*)?\}/g, (_, i) => [n][i] ?? "");
  }

  // «1º» en español, «1st» en inglés: la forma la dice el navegador para el idioma de la página.
  function ordinal(n) {
    let forma = "other";
    try { forma = new Intl.PluralRules(idioma, { type: "ordinal" }).select(n); } catch { }
    return t(T["Ordinal_" + forma] ? "Ordinal_" + forma : "Ordinal_other", n);
  }

  async function cargarTextos() {
    const r = await llamar("GET", "api/textos");
    if (!r.datos || !r.datos.textos) return;
    T = r.datos.textos;
    idioma = r.datos.idioma;
    idiomas = r.datos.idiomas || [];
    document.documentElement.lang = idioma;
    document.documentElement.dir = /^(he|ar|fa|ur)(-|$)/.test(idioma) ? "rtl" : "ltr";
    document.title = t("Titulo");
  }

  // El idioma elegido va en una cookie y no solo en el navegador: así lo lleva también cada petición
  // y cada enlace a una hoja, y el servidor contesta en él (ver Program en el servidor).
  function selectorIdioma() {
    if (idiomas.length < 2) return null;
    return h("select", {
      class: "idioma",
      "aria-label": t("Idioma"),
      onchange: (ev) => {
        document.cookie = `${COOKIE_IDIOMA}=${encodeURIComponent(ev.target.value)}; path=/; max-age=31536000; SameSite=Lax`;
        location.reload();
      },
    }, idiomas.map(i => h("option", { value: i.codigo, selected: i.codigo === idioma }, i.nombre)));
  }

  // ── Utilidades ──────────────────────────────────────────────────────────────────────────────

  function h(etiqueta, atributos, ...hijos) {
    const el = document.createElement(etiqueta);
    for (const [k, v] of Object.entries(atributos || {})) {
      if (v === null || v === undefined || v === false) continue;
      if (k === "class") el.className = v;
      else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
      else el.setAttribute(k, v === true ? "" : v);
    }
    anadir(el, hijos);
    return el;
  }

  function anadir(el, hijos) {
    for (const hijo of hijos.flat(Infinity)) {
      if (hijo === null || hijo === undefined || hijo === false) continue;
      el.append(hijo instanceof Node ? hijo : document.createTextNode(aislar(String(hijo))));
    }
  }

  // En árabe, hebreo, persa y urdu, lo que empieza por un signo o un número se descoloca: «-50 kg» sale
  // «kg 50-». Se envuelve en los caracteres de aislamiento de Unicode, que no se ven, como en el resto de la
  // aplicación (ver TextoAislado.cs). Sin «(?<!…)»: un iPhone antiguo no lo entiende y no abriría la página.
  const ES_DE_DERECHAS = /[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]/;
  const MEDIDA = /(^|[^\w.,:/+\-])([+\-~]?\d[\d.,:]*\s?(?:kg|h|min|s|%)(?![a-z])(?:\s\d+\s(?:min|s)(?![a-z]))?(?:\s[A-H]{1,2}(?![a-z]))?|[+\-~]\d[\d.,:]*)/gi;

  function aislar(texto) {
    if (document.documentElement.dir !== "rtl" || texto.includes("\u2066")) return texto;
    if (!ES_DE_DERECHAS.test(texto)) {
      const dentro = texto.replace(/^[\s·—–/:]+|[\s·—–/:]+$/g, "");
      return /[A-Za-z\u00C0-\u024F]/.test(dentro) || /^[+\-~]\d|\d\s?%/.test(dentro) ? texto.replace(dentro, () => `\u2066${dentro}\u2069`) : texto;
    }
    return texto.replace(MEDIDA, (todo, antes, medida, desde) => {
      // Detrás de letras latinas («W -40 kg») ya sigue su dirección.
      const letras = texto.slice(0, desde).match(/[A-Za-z\u00C0-\u024F\u0590-\u08FF]/g);
      const trasLatina = letras && !ES_DE_DERECHAS.test(letras[letras.length - 1]);
      return trasLatina ? `${todo}\u200E` : `${antes}\u2066${medida}\u2069`;
    });
  }

  // Los iconos de la barra de pestañas, dibujados a trazo como los de iOS.
  function icono(trazos) {
    const ns = "http://www.w3.org/2000/svg";
    const svg = document.createElementNS(ns, "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("fill", "none");
    svg.setAttribute("stroke", "currentColor");
    svg.setAttribute("stroke-width", "1.9");
    svg.setAttribute("stroke-linecap", "round");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("aria-hidden", "true");
    for (const d of trazos) {
      const p = document.createElementNS(ns, "path");
      p.setAttribute("d", d);
      svg.append(p);
    }
    return svg;
  }

  const ICONOS = {
    competidores: ["M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7Z", "M2.5 20c.6-3.4 3.2-5.5 6.5-5.5s5.9 2.1 6.5 5.5",
                   "M16 4.3a3.3 3.3 0 0 1 0 6.4", "M18.2 14.8c1.8.7 3 2.5 3.3 5.2"],
    competicion: ["M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16Z", "M12 9v4l2.5 2.5", "M10 2.5h4", "M12 2.5V5"],
    hojas: ["M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8Z", "M14 3v5h5", "M9 13h6", "M9 17h4"],
    reparto: ["M4 4h7v7H4Z", "M13 4h7v7h-7Z", "M4 13h7v7H4Z", "M13 13h7v7h-7Z"],
    equipos: ["M4 21V9l8-5 8 5v12", "M9 21v-6h6v6", "M4 13h16"],
  };

  function pintar(clase, ...nodos) {
    app.className = clase || "";
    app.replaceChildren();
    anadir(app, nodos);
  }

  function leerPreferencias() {
    try { return JSON.parse(localStorage.getItem(PREFERENCIAS) || "{}"); } catch { return {}; }
  }

  function leerFavoritos() {
    try { return new Set(JSON.parse(localStorage.getItem(FAVORITOS) || "[]")); } catch { return new Set(); }
  }

  let favoritos = leerFavoritos();

  function esFavorito(c) { return favoritos.has(c.id); }

  // Marca o desmarca. Una persona inscrita en dos pesos (duplicado) son dos inscripciones: se marcan
  // las dos, que para el entrenador es la misma persona.
  function cambiarFavorito(c) {
    const marcar = !esFavorito(c);
    const mismos = estado.panel.competidores.filter(o => o.nombre === c.nombre && o.agrupacion === c.agrupacion);
    for (const o of mismos.length ? mismos : [c]) {
      if (marcar) favoritos.add(o.id); else favoritos.delete(o.id);
    }
    try { localStorage.setItem(FAVORITOS, JSON.stringify([...favoritos])); } catch { }
  }

  function guardarPreferencias() {
    try { localStorage.setItem(PREFERENCIAS, JSON.stringify({ pestana: estado.pestana, agrupacion: estado.agrupacion, evento: estado.evento })); } catch { }
  }

  // ── Varios eventos a la vez ─────────────────────────────────────────────────────────────────
  //
  // Una jornada puede tener varios eventos activos compartiendo los tatamis (infantil y cadete, por
  // ejemplo). La web es una sola: se entra con la credencial de cualquiera y se ve lo de todos, cada
  // cosa con su evento. Entonces la sesión trae cuáles son (s.eventos) y aparece un filtro por evento,
  // que se aplica AQUÍ sobre lo que ya ha llegado: el panel trae siempre lo de todos.

  function variosEventos() {
    return !!(estado.sesion && estado.sesion.eventos && estado.sesion.eventos.length > 1);
  }

  // Lo de una lista del panel que es del evento elegido (todo, si no hay ninguno elegido).
  function delEvento(lista) {
    const id = variosEventos() && estado.evento ? Number(estado.evento) : null;
    return id ? (lista || []).filter(x => x.idEvento === id) : (lista || []);
  }

  // Si un evento es por equipos. Con uno solo activo lo dice el panel entero.
  function esPorEquipos(idEvento) {
    const p = estado.panel;
    if (!p) return false;
    return p.eventosEquipos ? p.eventosEquipos.includes(idEvento) : !!p.porEquipos;
  }

  // El nombre del evento delante de un texto, cuando hay varios.
  function conEvento(evento, texto) {
    return evento ? `${evento} · ${texto}` : texto;
  }

  function selectorEvento(s) {
    return h("select", {
      class: "selector",
      "aria-label": t("Evento"),
      onchange: (ev) => { estado.evento = ev.target.value; guardarPreferencias(); pintarPanel(); },
    },
      h("option", { value: "", selected: !estado.evento }, t("TodosLosEventos")),
      s.eventos.map(e => h("option", { value: String(e.id), selected: String(e.id) === String(estado.evento) }, e.nombre)));
  }

  async function llamar(metodo, ruta, cuerpo, cabeceras) {
    const r = await fetch(ruta, {
      method: metodo,
      credentials: "same-origin",
      headers: Object.assign(cuerpo ? { "Content-Type": "application/json" } : {}, cabeceras || {}),
      body: cuerpo ? JSON.stringify(cuerpo) : undefined,
    });
    let datos = null;
    if (r.status !== 204 && r.status !== 304) {
      try { datos = await r.json(); } catch { datos = null; }
    }
    return { estado: r.status, datos, etiqueta: r.headers.get("ETag") };
  }

  // La contraseña como la compara el servidor: sin tildes, en minúsculas y solo letras y números
  // (ver ContrasenaEntrenador.Normalizar). Se manda ya así para que la copia de la web en internet
  // pueda comprobarla con un password_verify a secas (ver Documentación/04-Acceso-Entrenadores.md §8);
  // el servidor del pabellón la vuelve a normalizar, y da lo mismo.
  function normalizarContrasena(texto) {
    return (texto || "").normalize("NFD").replace(/\p{Mn}/gu, "").toLowerCase().replace(/[^a-z0-9]/g, "");
  }

  // La copia de la web en internet manda el panel entero, sin filtrar por la agrupación elegida en el
  // combo (sesion.filtroEnNavegador): el filtro se hace aquí, con las agrupaciones que trae cada cosa.
  // El servidor del pabellón filtra él, y entonces esto no toca nada.
  function filtrarEnNavegador(p) {
    if (!p || !estado.sesion || !estado.sesion.filtroEnNavegador || !estado.agrupacion) return p;
    const id = Number(estado.agrupacion);
    const tiene = (x) => (x.agrupaciones || []).includes(id);
    return Object.assign({}, p, {
      competidores: (p.competidores || []).filter(c => c.idAgrupacion === id),
      pesos: (p.pesos || []).filter(tiene),
      encuentros: (p.encuentros || []).filter(tiene),
      divisiones: (p.divisiones || []).filter(tiene),
    });
  }

  function mensajeDe(respuesta, porDefecto) {
    return (respuesta.datos && respuesta.datos.mensaje) || porDefecto;
  }

  // Un aviso flotante encima de la barra de pestañas, que se va solo. Es lo que se ve cuando una hoja
  // no se puede abrir, en vez de una pestaña nueva con un error dentro (ver enlaceHoja).
  let avisoFlotante = null;

  function avisar(texto, ms = 4000) {
    if (!avisoFlotante) {
      avisoFlotante = h("div", { class: "aviso-flotante", role: "status", "aria-live": "assertive" });
      document.body.append(avisoFlotante);
    }
    avisoFlotante.textContent = aislar(texto);
    avisoFlotante.classList.add("visible");
    clearTimeout(avisar.temporizador);
    avisar.temporizador = setTimeout(() => avisoFlotante.classList.remove("visible"), ms);
  }

  // Las hojas se abren con un enlace normal a una pestaña nueva (ver enlaceHoja), y no abriendo una
  // en blanco desde aquí para llevarla luego al PDF: así Safari sabe de qué pestaña viene y «atrás» la
  // cierra y devuelve aquí, en vez de volver a la página en blanco y dejar pestañas acumuladas.
  //
  // «rel=opener» para que, si la hoja no está disponible, la pestaña nueva pueda decírnoslo antes de
  // cerrarse sola (ver PaginaHoja en el servidor): el aviso sale aquí, como si no se hubiera abierto.
  //
  // El enlace dice de qué evento es el peso: con varios, dos de la misma categoría comparten los
  // identificadores de sus pesos, y la copia de la web en internet guarda las hojas por evento y peso.
  function enlaceHoja(clase, idPeso, idEvento, ...hijos) {
    const deCual = idEvento ? `?evento=${idEvento}` : "";
    return h("a", { class: clase, href: `api/pesos/${idPeso}/cuadro.pdf${deCual}`, target: "_blank", rel: "opener" }, ...hijos);
  }

  window.addEventListener("message", (ev) => {
    if (ev.origin !== location.origin || !ev.data || typeof ev.data.hojaNoDisponible !== "string") return;
    if (ev.data.caducada) { estado.sesion = null; iniciar(); return; }
    avisar(ev.data.hojaNoDisponible);
  });

  // ── Aviso de «prepárate» ────────────────────────────────────────────────────────────────────
  //
  // Cuando a uno de los suyos le queda un solo combate por delante en su tatami —sale en cuanto acabe
  // el que está ahora—, cartel arriba, pitido y vibración. Solo con la lista acotada a una agrupación
  // (el combo, o la suya en los modos por DNI): con todo el evento a la vista sonaría sin parar.
  //
  // Es un aviso DE LA PÁGINA, no del sistema: las notificaciones del móvil piden HTTPS o internet, y
  // la wifi de entrenadores no tiene ninguna de las dos. Así que solo avisa con la web abierta y a
  // la vista; con la pantalla bloqueada el móvil la duerme y no se entera.
  //
  // Se avisa una vez por combate. Lo que ya estaba preparado al abrir la web o al cambiar el combo no
  // suena: eso ya se ve en la lista.
  let avisados = null;       // combates ya avisados (o vistos preparados al empezar)
  let filtroAvisos = null;   // para qué agrupación se llevan

  function avisarPreparados(p, s) {
    const filtro = s.agrupacionFija ? "*" : estado.agrupacion;
    if (!filtro) { avisados = null; filtroAvisos = null; return; }

    const listos = p.competidores.filter(c => c.proximo && c.proximo.delante !== null
      && c.proximo.delante !== undefined && c.proximo.delante <= 1);

    if (filtroAvisos !== filtro || !avisados) {
      filtroAvisos = filtro;
      avisados = new Set(listos.map(c => c.proximo.idCombate));
      return;
    }

    const nuevos = listos.filter(c => !avisados.has(c.proximo.idCombate));
    nuevos.forEach(c => avisados.add(c.proximo.idCombate));
    if (nuevos.length) cartelPreparados(nuevos);
  }

  let cartel = null;

  function cartelPreparados(nuevos) {
    if (!cartel) {
      cartel = h("button", { class: "cartel-preparado", type: "button", role: "alert",
        onclick: () => { cartel.classList.remove("visible"); cartel.lista.replaceChildren(); document.title = t("Titulo"); } });
      cartel.lista = h("span", { class: "cartel-lista" });
      anadir(cartel, [h("span", { class: "cartel-titulo" }, t("Preparate")), cartel.lista, h("span", { class: "cartel-cerrar" }, t("TocarParaCerrar"))]);
      document.body.append(cartel);
    }
    for (const c of nuevos) {
      const pr = c.proximo;
      cartel.lista.append(h("span", { class: "cartel-linea" },
        h("b", null, c.nombre),
        ` · ${conEvento(c.evento, c.peso)} · ${t("Comun_TatamiN", pr.tatami)} · ${t("Color_" + pr.color)} · `,
        pr.delante === 0 ? t("CartelEnTatami") : t("CartelSaleDespues")));
    }
    cartel.classList.add("visible");
    document.title = "🔔 " + t("Titulo");
    pitar();
    try { if (navigator.vibrate) navigator.vibrate([250, 120, 250]); } catch { }
  }

  // Safari no deja sonar nada hasta que el usuario toca la página: el primer toque (el del combo, por
  // ejemplo) desbloquea el sonido para el resto de la visita.
  let audio = null;
  function desbloquearAudio() {
    try {
      const Contexto = window.AudioContext || window.webkitAudioContext;
      if (!audio && Contexto) audio = new Contexto();
      if (audio && audio.state === "suspended") audio.resume();
    } catch { }
  }
  document.addEventListener("pointerdown", desbloquearAudio, { passive: true });
  document.addEventListener("touchend", desbloquearAudio, { passive: true });

  function pitar() {
    if (!audio) return;
    try {
      const t = audio.currentTime;
      [0, 0.28].forEach((d, i) => {
        const o = audio.createOscillator(), g = audio.createGain();
        o.frequency.value = i ? 1175 : 880;
        g.gain.setValueAtTime(0.0001, t + d);
        g.gain.exponentialRampToValueAtTime(0.4, t + d + 0.02);
        g.gain.exponentialRampToValueAtTime(0.0001, t + d + 0.22);
        o.connect(g).connect(audio.destination);
        o.start(t + d);
        o.stop(t + d + 0.25);
      });
    } catch { }
  }

  // ── Arranque ────────────────────────────────────────────────────────────────────────────────

  async function iniciar() {
    Object.assign(estado, leerPreferencias());

    // El QR abre /q/<código>, que el servidor devuelve a la página con ?q=<código> (ver MapWeb).
    const codigoQr = new URLSearchParams(location.search).get("q");
    const qr = codigoQr && /^[A-Za-z0-9_-]{10,32}$/.test(codigoQr) ? [null, codigoQr] : null;
    let e;
    try {
      await cargarTextos();
      e = await llamar("GET", "api/estado");
    } catch {
      return pintarAviso(t("SinConexion"), t("SinConexionTexto"), t("Reintentar"), iniciar);
    }

    if (!e.datos || !e.datos.abierto)
      return pintarAviso((e.datos && e.datos.evento) || t("AccesoEntrenadores"),
        (e.datos && e.datos.motivo) || t("AccesoCerrado"), t("VolverAMirar"), iniciar);

    if (qr)
      return pintarActivar(qr[1], e.datos);

    const s = await llamar("GET", "api/sesion");
    if (s.estado === 200) {
      estado.sesion = s.datos;
      return arrancarPanel();
    }

    pintarEntrada(e.datos);
  }

  function cabeceraEntrada(titulo, subtitulo) {
    return [
      h("img", { class: "logo", src: "logo", alt: "", onerror: (ev) => ev.target.remove() }),
      h("h1", { class: "titulo-grande" }, titulo),
      h("p", { class: "subtitulo" }, subtitulo),
    ];
  }

  function pintarAviso(titulo, texto, boton, accion) {
    pintar("sin-barra", h("div", { class: "entrada" },
      cabeceraEntrada(titulo, texto),
      h("button", { class: "boton", onclick: accion }, boton),
      selectorIdioma()));
  }

  // ── Entrar ──────────────────────────────────────────────────────────────────────────────────

  function pintarEntrada(datos) {
    const conDni = datos.modo !== "evento";
    const dni = h("input", {
      class: "campo", placeholder: t("Dni"), "aria-label": t("Dni"), autocomplete: "username",
      autocapitalize: "characters", autocorrect: "off", spellcheck: "false", required: true,
    });
    const clave = h("input", {
      class: "campo", type: "password", placeholder: conDni ? t("Contrasena") : t("ContrasenaEvento"),
      "aria-label": t("Contrasena"), autocomplete: "current-password", required: true,
    });
    const error = h("p", { class: "error", hidden: true });
    const boton = h("button", { class: "boton", type: "submit" }, t("Entrar"));

    const formulario = h("form", {
      onsubmit: async (ev) => {
        ev.preventDefault();
        boton.disabled = true;
        error.hidden = true;
        try {
          const r = await llamar("POST", "api/entrar", { dni: conDni ? dni.value : null, contrasena: normalizarContrasena(clave.value) });
          if (r.estado === 204) {
            const s = await llamar("GET", "api/sesion");
            estado.sesion = s.datos;
            return arrancarPanel();
          }
          error.textContent = mensajeDe(r, t("NoSePudoEntrar"));
          error.hidden = false;
        } catch {
          error.textContent = t("SinServidorEntrar");
          error.hidden = false;
        } finally {
          boton.disabled = false;
        }
      },
    },
      h("div", { class: "grupo" }, conDni && dni, clave),
      error,
      boton,
      datos.modo === "qr" && h("p", { class: "nota" }, t("NotaQr")),
      datos.modo === "dni" && h("p", { class: "nota" }, t("NotaDni")));

    pintar("sin-barra", h("div", { class: "entrada" },
      cabeceraEntrada(datos.evento || t("Titulo"), t("AccesoEntrenadores")),
      formulario,
      selectorIdioma()));
  }

  // ── Abrir el QR ─────────────────────────────────────────────────────────────────────────────

  function pintarActivar(codigo, datos) {
    const dni = h("input", {
      class: "campo", placeholder: t("TuDni"), "aria-label": t("Dni"), autocomplete: "username",
      autocapitalize: "characters", autocorrect: "off", spellcheck: "false", required: true,
    });
    const error = h("p", { class: "error", hidden: true });
    const boton = h("button", { class: "boton", type: "submit" }, t("VerContrasena"));

    const formulario = h("form", {
      onsubmit: async (ev) => {
        ev.preventDefault();
        boton.disabled = true;
        error.hidden = true;
        try {
          const r = await llamar("POST", "api/activar", { codigo, dni: dni.value });
          if (r.estado === 200) return pintarContrasena(r.datos, dni.value);
          error.textContent = mensajeDe(r, t("NoSePudoQr"));
          error.hidden = false;
        } catch {
          error.textContent = t("SinServidorQr");
          error.hidden = false;
        } finally {
          boton.disabled = false;
        }
      },
    },
      h("div", { class: "grupo" }, dni),
      error,
      boton);

    pintar("sin-barra", h("div", { class: "entrada" },
      cabeceraEntrada(datos.evento || t("Titulo"), t("QrUnaVez")),
      formulario,
      selectorIdioma()));
  }

  function pintarContrasena(datos, dni) {
    // Se quita el código de la barra de direcciones: si alguien coge el móvil después, no puede
    // recargar y volver a intentarlo, y no se queda en el historial.
    try { history.replaceState(null, "", location.pathname); } catch { }

    pintar("sin-barra", h("div", { class: "entrada" },
      cabeceraEntrada(datos.nombre || t("TuAcceso"), t("Apuntala")),
      h("div", { class: "grupo" }, h("div", { class: "contrasena" }, datos.contrasena)),
      h("div", { class: "grupo" },
        h("div", { class: "celda dato" }, h("span", null, t("Usuario")), h("span", null, dni.toUpperCase()))),
      h("p", { class: "nota" }, t("YaHasEntrado")),
      h("button", { class: "boton", onclick: async () => {
        const s = await llamar("GET", "api/sesion");
        if (s.estado === 200) { estado.sesion = s.datos; arrancarPanel(); } else iniciar();
      } }, t("Continuar"))));
  }

  // ── Panel ───────────────────────────────────────────────────────────────────────────────────

  function arrancarPanel() {
    if (estado.sesion.agrupacionFija) estado.agrupacion = "";
    else if (estado.agrupacion && !estado.sesion.agrupaciones.some(c => String(c.id) === String(estado.agrupacion))) estado.agrupacion = "";
    if (estado.evento && !(variosEventos() && estado.sesion.eventos.some(e => String(e.id) === String(estado.evento)))) estado.evento = "";
    if (!["competidores", "equipos", "competicion", "reparto", "hojas"].includes(estado.pestana)) estado.pestana = "competidores";
    estado.etiqueta = null;
    estado.panel = null;
    pintarPanel();
    refrescar();
  }

  async function refrescar() {
    clearTimeout(temporizador);
    try {
      const ruta = "api/panel" + (estado.agrupacion ? "?agrupacion=" + encodeURIComponent(estado.agrupacion) : "");
      const r = await llamar("GET", ruta, null, estado.etiqueta ? { "If-None-Match": estado.etiqueta } : null);

      if (r.estado === 401 || r.estado === 403) {
        estado.sesion = null;
        return iniciar();
      }

      estado.conectado = r.estado === 200 || r.estado === 304;
      if (r.estado === 200) {
        estado.panel = filtrarEnNavegador(r.datos);
        estado.etiqueta = r.etiqueta;
        // Con el formulario de alineación abierto no se repinta: cerraría el desplegable que se esté
        // usando. Se pinta al volver.
        if (!estado.alineacion && !estado.ordenEquipo) pintarPanel();
        avisarPreparados(estado.panel, estado.sesion);
      } else {
        pintarPie();
      }
    } catch {
      estado.conectado = false;
      pintarPie();
    }

    temporizador = setTimeout(refrescar, document.hidden ? CADA * 4 : CADA);
  }

  document.addEventListener("visibilitychange", () => {
    if (!document.hidden && estado.sesion) refrescar();
  });

  let pie = null;

  function pintarPie() {
    if (!pie) return;
    pie.replaceChildren(
      estado.conectado
        ? t("Actualizado", estado.panel ? estado.panel.generado : "…")
        : h("span", { class: "desconectado" }, t("Reintentando")));
  }

  const TITULOS = {
    competidores: (s) => s.agrupacionFija ? t("MisCompetidores") : t("Competidores"),
    competicion: () => t("Competicion"),
    reparto: () => t("RepartoTitulo"),
    hojas: () => t("Hojas"),
    equipos: (s) => s.agrupacionFija ? t("MisEncuentros") : t("Encuentros"),
  };

  function pintarPanel() {
    const s = estado.sesion;
    const p = estado.panel;

    // Si se estaba escribiendo en el buscador, se le devuelve el foco tras repintar.
    const activo = document.activeElement;
    const buscando = activo && activo.classList && activo.classList.contains("buscador")
      ? { inicio: activo.selectionStart, fin: activo.selectionEnd } : null;

    pie = h("p", { class: "pie" });

    // Los combos de evento y de agrupación. En Competidores el buscador va con ellos (ver
    // pintarCompetidores): en horizontal, en la misma fila.
    const filtros = (variosEventos() || !s.agrupacionFija) && estado.pestana !== "competicion" && estado.pestana !== "reparto" && !estado.alineacion && !estado.ordenEquipo
      ? h("div", { class: "filtros" }, variosEventos() && selectorEvento(s), !s.agrupacionFija && selectorAgrupacion(s))
      : null;

    let cuerpo;
    if (!p) cuerpo = h("p", { class: "vacio" }, t("Cargando"));
    else if (estado.pestana === "competicion") cuerpo = pintarCompeticion(p);
    else if (estado.pestana === "reparto") cuerpo = pintarReparto(p);
    else if (estado.pestana === "equipos" && p.porEquipos && estado.alineacion) cuerpo = pintarAlineacion();
    else if (estado.pestana === "equipos" && p.porEquipos) cuerpo = pintarEncuentros(p, s);
    else if (estado.pestana === "hojas") cuerpo = pintarHojas(p);
    else if (estado.ordenEquipo) cuerpo = pintarOrdenEquipo();
    else cuerpo = pintarCompetidores(p, s, filtros);

    const quien = s.nombre && [s.nombre, ...s.agrupaciones.map(c => c.nombre)].join(" · ");

    pintar("",
      h("header", { class: "cabecera" },
        h("div", null,
          h("h1", { class: "titulo-grande" }, TITULOS[estado.pestana](s)),
          h("p", { class: "titulo-evento" }, s.evento),
          quien && h("p", { class: "titulo-quien" }, quien)),
        h("button", { class: "boton-texto", onclick: salir }, t("Salir"))),
      filtros,
      cuerpo,
      pie,
      selectorIdioma(),
      barraPestanas(s));

    pintarPie();

    if (buscando) {
      const nuevo = app.querySelector(".buscador");
      if (nuevo) { nuevo.focus(); try { nuevo.setSelectionRange(buscando.inicio, buscando.fin); } catch { } }
    }
  }

  function barraPestanas(s) {
    // Con la competición por equipos aparece la de los encuentros, la que más se mira en ella.
    const pestanas = [
      ["competidores", s.agrupacionFija ? t("MisCompetidores") : t("Competidores")],
      ...(estado.panel && estado.panel.porEquipos ? [["equipos", t("Encuentros")]] : []),
      ["competicion", t("Competicion")],
      // El reparto es de pesos: en una jornada que solo es por equipos no hay ninguno que enseñar.
      ...(!estado.panel || !estado.panel.porEquipos || (estado.panel.reparto || []).some(ta => ta.pesos.length)
        ? [["reparto", t("Reparto")]] : []),
      ["hojas", t("Hojas")],
    ];
    return h("nav", { class: "pestanas", role: "tablist", "aria-label": t("Secciones") },
      pestanas.map(([clave, texto]) => h("button", {
        role: "tab",
        "aria-selected": String(estado.pestana === clave),
        onclick: () => {
          if (estado.pestana === clave) { window.scrollTo({ top: 0, behavior: "smooth" }); return; }
          estado.pestana = clave;
          estado.alineacion = null;
          estado.ordenEquipo = null;
          guardarPreferencias();
          pintarPanel();
          window.scrollTo(0, 0);
        },
      }, icono(ICONOS[clave]), clave === "competidores" && s.agrupacionFija ? t("Mios") : texto)));
  }

  function selectorAgrupacion(s) {
    return h("select", {
      class: "selector",
      "aria-label": s.etiqueta,
      onchange: (ev) => { estado.agrupacion = ev.target.value; estado.etiqueta = null; guardarPreferencias(); refrescar(); },
    },
      h("option", { value: "", selected: !estado.agrupacion }, s.todos),
      s.agrupaciones.map(c => h("option", { value: String(c.id), selected: String(c.id) === String(estado.agrupacion) }, c.nombre)));
  }

  async function salir() {
    clearTimeout(temporizador);
    try { await llamar("POST", "api/salir"); } catch { }
    estado.sesion = null;
    iniciar();
  }

  // ── Competidores ────────────────────────────────────────────────────────────────────────────

  function pintarCompetidores(p, s, filtros) {
    const normalizar = (t) => (t || "").normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

    const competidores = delEvento(p.competidores);

    function filas() {
      const q = normalizar(estado.busqueda);
      const todos = competidores.filter(c => !q || normalizar(c.nombre).includes(q));
      if (!todos.length)
        return [h("p", { class: "vacio" }, s.agrupacionFija && !s.agrupaciones.length
          ? t("SinAgrupacion_" + s.ambito)
          : q ? t("NadieConEseNombre") : t("SinCompetidores"))];

      // Los favoritos van primero, todos juntos y en el mismo orden que el resto (los que están
      // compitiendo delante); los demás, agrupados como siempre.
      const estados = ["compitiendo", "esperando", "terminado"];
      const porEstado = (lista) => estados.flatMap(clave => lista.filter(c => c.estado === clave));
      const fav = porEstado(todos.filter(esFavorito));
      const resto = todos.filter(c => !esFavorito(c));

      const grupos = estados.map(clave => [clave, t("Grupo_" + clave)]);
      return [
        ...(fav.length ? [h("h2", { class: "titulo-grupo" }, `★ ${t("Grupo_favoritos")} · ${fav.length}`), ...fav.map(tarjetaCompetidor)] : []),
        ...grupos.flatMap(([clave, titulo]) => {
          const del = resto.filter(c => c.estado === clave);
          return del.length ? [h("h2", { class: "titulo-grupo" }, `${titulo} · ${del.length}`), ...del.map(tarjetaCompetidor)] : [];
        }),
      ];
    }

    const buscador = competidores.length > 6 && h("input", {
      class: "buscador",
      type: "search",
      placeholder: t("Buscar"),
      value: estado.busqueda,
      "aria-label": t("BuscarPorNombre"),
      enterkeyhint: "search",
      oninput: (ev) => { estado.busqueda = ev.target.value; lista.replaceChildren(...filas()); },
    });

    // En una rejilla: una columna en el móvil y varias en horizontal (ver .rejilla en estilos.css).
    const lista = h("div", { class: "rejilla" }, filas());
    repintarLista = () => lista.replaceChildren(...filas());

    // El buscador va junto a los combos de arriba, salvo que haya órdenes de equipo por entregar:
    // entonces se queda pegado a la lista que filtra, debajo de ellas.
    const ordenes = pintarOrdenesPendientes(p);
    if (buscador && filtros && !ordenes) {
      filtros.append(buscador);
      return lista;
    }
    return h("div", null, ordenes, buscador && h("div", { class: "filtros" }, buscador), lista);
  }

  // La lista de competidores pintada ahora mismo, para volver a ordenarla al marcar un favorito sin
  // repintar la pantalla entera (se perdería el buscador).
  let repintarLista = () => { };

  function tarjetaCompetidor(c) {
    const pr = c.proximo;
    const ya = pr && pr.delante === 0;
    const fav = esFavorito(c);

    return h("div", { class: "grupo" + (fav ? " favorito" : "") }, h("div", { class: "celda competidor" },
      h("div", { class: "fila" },
        h("span", { class: "nombre" + (c.descalificado ? " tachado" : "") }, c.nombre),
        h("span", { class: "fila-derecha" },
          c.puesto && h("span", { class: "puesto" }, medalla(c.puesto)),
          h("button", {
            class: "estrella" + (fav ? " marcada" : ""),
            "aria-pressed": String(fav),
            "aria-label": t(fav ? "QuitarFavorito" : "MarcarFavorito"),
            title: t(fav ? "QuitarFavorito" : "MarcarFavorito"),
            onclick: () => { cambiarFavorito(c); repintarLista(); },
          }, fav ? "★" : "☆"))),
      h("div", { class: "detalle" }, [c.evento, c.peso, c.agrupacion, c.descalificado && t("Descalificado")].filter(Boolean).join(" · ")),
      pr && h("div", { class: "proximo" + (ya ? " ya" : "") },
        h("div", { class: "fila" },
          h("span", { class: "tatami" }, pr.tatami ? t("Comun_TatamiN", pr.tatami) : t("SinTatami")),
          h("span", { class: "color " + pr.color }, t("Color_" + pr.color))),
        h("div", { class: "combate" }, pr.encuentro ? `${pr.fase} · ${pr.encuentro}` : t("CombateNFase", pr.numero, pr.fase)),
        h("div", { class: "combate" }, h("span", { class: "contra" }, t("Contra") + " "),
          pr.rival ? pr.rival + (pr.agrupacionRival ? ` · ${pr.agrupacionRival}` : "") : t("RivalPorDecidir")),
        h("div", { class: "cuando" }, textoCuando(pr)),
        c.pendientes > 1 && h("div", { class: "detalle" }, t("CombatesAsignados", c.pendientes))),
      !pr && c.estado === "esperando" && h("div", { class: "detalle" }, t("SinCombateAsignado")),
      // Por equipos no hay hoja por peso: el cuadro es el de la división (pestaña de hojas).
      !esPorEquipos(c.idEvento) && enlaceHoja("enlace", c.idPeso, c.idEvento, h("span", null, t("HojaDelPeso")))));
  }

  function textoCuando(pr) {
    if (pr.delante === 0) return t("EnElTatamiAhora");
    if (pr.delante === 1) return t("EsElSiguiente") + (pr.hora ? ` · ≈ ${pr.hora}` : "");
    if (pr.delante === null || pr.delante === undefined) return t("SinHora");
    return plural(pr.delante, "FaltanUno", "FaltanVarios") + (pr.minutos !== undefined ? ` · ≈ ${pr.minutos} min` : "") + (pr.hora ? ` (${pr.hora})` : "");
  }

  function medalla(puesto) {
    const icono = ({ 1: "🥇 ", 2: "🥈 ", 3: "🥉 " })[puesto] || "";
    return icono + ordinal(puesto);
  }

  // ── Competición ─────────────────────────────────────────────────────────────────────────────

  function pintarCompeticion(p) {
    const r = p.resumen;
    const relleno = h("div");
    relleno.style.width = Math.min(100, r.porcentaje || 0) + "%";

    return h("div", null,
      h("div", { class: "grupo" }, h("div", { class: "celda" },
        h("div", { class: "progreso" },
          // Con la coma o el punto del idioma de la página: «18,8 %» en español, «18.8 %» en inglés.
          h("span", { class: "porcentaje" }, `${(r.porcentaje || 0).toLocaleString(idioma)} %`),
          h("span", { class: "detalle" }, t("DeLosCombatesHechos"))),
        h("div", { class: "barra-progreso" }, relleno),
        h("div", { class: "cifras" },
          h("div", null, h("b", null, r.disputados), h("span", null, t("Disputados"))),
          h("div", null, h("b", null, r.pendientes), h("span", null, t("Pendientes"))),
          h("div", null, h("b", null, r.horaFin ? "≈ " + r.horaFin : "—"), h("span", null, t("FinEstimado")))))),
      r.bloqueFinal && r.bloqueFinalPendientes > 0 && h("p", { class: "pie-grupo" },
        t("BloqueFinal", r.bloqueFinal, r.bloqueFinalPendientes)),
      h("h2", { class: "titulo-grupo" }, t("Tatamis")),
      (r.tatamis || []).length
        ? h("div", { class: "rejilla" }, r.tatamis.map(tarjetaTatami))
        : h("p", { class: "vacio" }, t("SinRepartir")));
  }

  function tarjetaTatami(ta) {
    return h("div", { class: "grupo" }, h("div", { class: "celda" },
      h("div", { class: "fila progreso" },
        h("span", { class: "tatami" }, t("Comun_TatamiN", ta.tatami)),
        h("span", { class: "detalle" }, ta.pendientes ? t("PorDisputar", ta.pendientes) : t("Terminado"))),
      ta.pendientes > 0 && h("div", { class: "detalle" },
        [ta.horaFin && t("FinAprox", ta.horaFin), ta.segundosMediana && t("PorCombate", duracion(ta.segundosMediana))]
          .filter(Boolean).join(" · ")),
      ta.actual && lineaCombate(t("Ahora"), ta.actual),
      ta.siguiente && lineaCombate(t("Despues"), ta.siguiente)));
  }

  function lineaCombate(titulo, c) {
    const lado = (color, nombre, agrupacion) => h("div", { class: "lado" },
      h("span", { class: `color mini ${color}` }, t("ColorInicial_" + color)),
      h("span", null, nombre || t("PorDecidir"), agrupacion && h("span", { class: "agrupacion" }, ` · ${agrupacion}`)));
    return [
      h("div", { class: "etiqueta-combate" }, t("EtiquetaCombate", titulo, conEvento(c.evento, c.peso), c.fase, c.numero)),
      lado("blanco", c.blanco, c.agrupacionBlanco),
      lado("azul", c.azul, c.agrupacionAzul),
    ];
  }

  function duracion(segundos) {
    const m = Math.floor(segundos / 60), s = segundos % 60;
    return `${m}:${String(s).padStart(2, "0")}`;
  }

  // ── Reparto ─────────────────────────────────────────────────────────────────────────────────

  // Qué pesos van a cada tatami, en el orden en que se disputan, y nada más: ni horas ni combates.
  // Es para ver de un vistazo dónde va cada peso; a alguien en concreto se le busca en Competidores.
  // Lo mismo para todos (no se filtra por agrupación) y, con varios eventos, el de la jornada entera,
  // cada peso con su evento.
  function pintarReparto(p) {
    const tatamis = (p.reparto || []).filter(ta => ta.pesos.length);
    if (!tatamis.length) return h("p", { class: "vacio" }, t("SinRepartir"));

    // Con la jornada partida en bloques, cada tatami los enseña por separado.
    const conBloques = tatamis.some(ta => ta.pesos.some(x => x.bloque > 1));

    const chip = (x) => h("span", { class: "chip-peso" },
      x.evento && h("span", { class: "chip-evento" }, x.evento),
      h("span", null, x.etiqueta),
      x.hoja && h("span", { class: "chip-hoja" }, x.hoja));

    return h("div", null,
      h("div", { class: "rejilla" }, tatamis.map(ta => {
        const bloques = conBloques ? [...new Set(ta.pesos.map(x => x.bloque))].sort((a, b) => a - b) : [null];
        return h("div", { class: "grupo" }, h("div", { class: "celda" },
          h("div", { class: "tatami" }, t("Comun_TatamiN", ta.tatami)),
          bloques.map(b => [
            b !== null && h("div", { class: "detalle bloque-reparto" }, t("Bloque", b)),
            h("div", { class: "chips-pesos" }, ta.pesos.filter(x => b === null || x.bloque === b).map(chip)),
          ])));
      })),
      h("p", { class: "pie-grupo" }, t("RepartoPie")));
  }

  // ── Hojas ───────────────────────────────────────────────────────────────────────────────────

  // Los pesos con cuadro y, de los eventos por equipos, las divisiones. Con varios eventos, cada uno
  // con los suyos bajo su nombre.
  function pintarHojas(p) {
    // De un evento por equipos no hay hoja por peso: su cuadro es el de la división.
    const individuales = (p.pesos || []).filter(x => !esPorEquipos(x.idEvento));
    const pesos = delEvento(individuales), divisiones = delEvento(p.divisiones);

    if (!pesos.length && !divisiones.length) {
      const soloEquipos = p.porEquipos && !individuales.length;
      if (soloEquipos)
        return h("p", { class: "vacio" }, estado.sesion.agrupacionFija ? t("SinDivisionesTuyas") : t("SinDivisiones"));
      return h("p", { class: "vacio" }, estado.sesion.agrupacionFija ? t("SinHojasTuyas_" + estado.sesion.ambito) : t("SinHojas"));
    }

    const bloque = (lista, evento, sexo, titulo) => {
      const suyos = lista.filter(x => x.sexo === sexo);
      return suyos.length ? h("section", null,
        h("h2", { class: "titulo-grupo" }, conEvento(evento, titulo)),
        h("div", { class: "grupo" }, suyos.map(x => h("div", { class: "celda" },
          enlaceHoja("fila-enlace", x.idPeso, x.idEvento,
            h("span", null, x.etiqueta),
            h("span", { class: "detalle" }, plural(x.competidores, "CompetidoresUno", "CompetidoresVarios"))))))
      ) : null;
    };

    const bloqueDivisiones = (lista, evento) => lista.length ? h("section", null,
      h("h2", { class: "titulo-grupo" }, conEvento(evento, t("Divisiones"))),
      h("div", { class: "grupo" }, lista.map(d => h("div", { class: "celda" },
        h("a", { class: "fila-enlace", href: `api/divisiones/${d.idDivision}/cuadro.pdf`, target: "_blank", rel: "opener" },
          h("span", null, d.nombre),
          h("span", { class: "detalle" }, plural(d.equipos, "EquiposUno", "EquiposVarios"))))))
    ) : null;

    // Un tramo por evento, en el orden en que los da la sesión; con uno solo, uno sin nombre.
    const tramos = variosEventos()
      ? estado.sesion.eventos.map(e => ({ id: e.id, nombre: e.nombre }))
      : [{ id: null, nombre: null }];

    // Masculino, femenino y divisiones, uno debajo del otro en el móvil y en columnas en horizontal.
    return h("div", null,
      h("div", { class: "columnas" }, tramos.map(ev => {
        const suyos = ev.id === null ? pesos : pesos.filter(x => x.idEvento === ev.id);
        const suyas = ev.id === null ? divisiones : divisiones.filter(x => x.idEvento === ev.id);
        return [
          bloque(suyos, ev.nombre, "M", t("Masculino")),
          bloque(suyos, ev.nombre, "W", t("Femenino")),
          bloqueDivisiones(suyas, ev.nombre),
        ];
      })),
      h("p", { class: "pie-grupo" }, t("SeAbreEnPdf")));
  }

  // ── Competición por equipos ─────────────────────────────────────────────────────────────────

  // Los encuentros de sus equipos: primero los que quedan, por lo que les falta para salir, y luego
  // los ya decididos. Los combates de cada uno solo salen con las alineaciones cerradas: antes son
  // secretas.
  function pintarEncuentros(p, s) {
    const lista = delEvento(p.encuentros);
    if (!lista.length)
      return h("p", { class: "vacio" }, s.agrupacionFija ? t("SinEncuentrosTuyos") : t("SinEncuentros"));

    const pendientes = lista.filter(e => !e.resuelto);
    const hechos = lista.filter(e => e.resuelto);
    return h("div", { class: "rejilla" },
      pendientes.length > 0 && h("h2", { class: "titulo-grupo" }, t("GrupoPorDisputar", pendientes.length)),
      pendientes.map(tarjetaEncuentro),
      hechos.length > 0 && h("h2", { class: "titulo-grupo" }, t("GrupoDecididos", hechos.length)),
      hechos.map(tarjetaEncuentro));
  }

  function tarjetaEncuentro(e) {
    const ya = e.delante === 0;
    const p = estado.panel;
    // El evento solo hace falta decirlo si hay más de uno por equipos a la vez.
    const evento = (p.eventosEquipos || []).length > 1 ? e.evento : null;
    // Dónde puede entregar alineaciones esta sesión: lo dice el panel, evento a evento.
    const alineable = p.alineacionesEn ? p.alineacionesEn.includes(e.idEvento) : p.alineaciones;
    const cuando = e.resuelto ? null
      : !e.tatami ? t("SinTatamiAun")
      : e.delante === 0 ? (e.cerrada ? t("EncuentroEnTatami") : t("SiguienteSinCerrar"))
      : e.delante !== null && e.delante !== undefined
        ? plural(e.delante, "FaltanUno", "FaltanVarios") + (e.minutos !== null && e.minutos !== undefined ? ` · ≈ ${e.minutos} min` : "") + (e.hora ? ` (${e.hora})` : "")
        : null;

    return h("div", { class: "grupo" }, h("div", { class: "celda competidor" },
      h("div", { class: "etiqueta-combate" }, conEvento(evento, t("EtiquetaEncuentro", e.division, e.fase, e.numero))),
      h("div", { class: "fila" },
        h("span", { class: "nombre" }, `${e.equipo1 || t("PorDecidir")} – ${e.equipo2 || t("PorDecidir")}`),
        h("span", { class: "puesto" }, e.marcador)),
      h("div", { class: "detalle" }, e.estado),
      // Entregar la alineación desde aquí, si la competición lo deja y el entrenador está identificado
      // (ver EntregaAlineaciones en el servidor, que lo vuelve a comprobar todo al guardar).
      alineable && estado.sesion.agrupacionFija && !e.cerrada && !e.resuelto && e.equipo1 && e.equipo2 &&
        h("button", { class: "boton", style: "margin-top:10px", onclick: () => abrirAlineacion(e.idEncuentro) }, t("Alineacion")),
      !e.resuelto && h("div", { class: "proximo" + (ya ? " ya" : "") },
        h("div", { class: "fila" },
          h("span", { class: "tatami" }, e.tatami ? t("Comun_TatamiN", e.tatami) : t("SinTatami")),
          h("span", { class: "detalle" }, e.cerrada ? t("AlineacionesCerradas") : t("AlineacionesSinCerrar"))),
        cuando && h("div", { class: "cuando" }, cuando)),
      (e.combates || []).map(c => h("div", { class: "lado" },
        h("span", { class: "detalle" }, c.peso + " · "),
        h("span", { class: c.ganaBlanco ? "nombre" : "" }, c.blanco || "—"),
        h("span", { class: "detalle" }, " vs "),
        h("span", { class: c.ganaAzul ? "nombre" : "" }, c.azul || "—"),
        c.resultado !== "hecho" && h("span", { class: "detalle" }, " · " + textoResultado(c.resultado))))));
  }

  // El resultado llega como código («sin rival», «pendiente»…), que es lo que se compara arriba.
  function textoResultado(codigo) {
    const clave = ({ "sin rival": "Resultado_sinRival", "sin disputa": "Resultado_sinDisputa", "pendiente": "Resultado_pendiente" })[codigo];
    return clave ? t(clave) : codigo;
  }

  // ── Entregar la alineación ──────────────────────────────────────────────────────────────────
  //
  // El formulario se pide al servidor en el momento (no viene en el panel: las alineaciones son
  // secretas y el panel se comparte) y solo trae los equipos propios. Lo elegido se guarda en
  // estado.alineacion, así que el refresco automático del panel lo repinta sin perderlo.

  async function abrirAlineacion(idEncuentro) {
    const r = await llamar("GET", `api/encuentros/${idEncuentro}/alineacion`);
    if (r.estado !== 200) return avisar(mensajeDe(r, t("NoAbrirAlineacion")));
    estado.alineacion = { id: idEncuentro, datos: r.datos, guardando: false };
    pintarPanel();
    window.scrollTo(0, 0);
  }

  function cerrarAlineacion() {
    estado.alineacion = null;
    pintarPanel();
  }

  function pintarAlineacion() {
    const a = estado.alineacion, d = a.datos;
    return h("div", null,
      h("div", { class: "filtros" }, h("button", { class: "boton-texto", onclick: cerrarAlineacion }, t("VolverEncuentros"))),
      h("h2", { class: "titulo-grupo" }, d.titulo),
      d.cerrada && h("p", { class: "vacio" }, t("AlineacionYaCerrada")),
      // Los dos equipos, uno al lado del otro en horizontal.
      h("div", { class: "columnas" }, d.equipos.map(eq => h("section", null,
        h("h2", { class: "titulo-grupo" }, eq.nombre),
        eq.origen ? h("p", { class: "pie-grupo" }, eq.origen)
          : eq.entregada ? h("p", { class: "pie-grupo" }, t("MetidaPorMesa"))
          : h("p", { class: "pie-grupo" }, t("SinEntregar")),
        h("div", { class: "grupo" }, eq.posiciones.map(pos => h("div", { class: "celda" },
          h("div", { class: "detalle" }, `${pos.orden}. ${pos.peso}`),
          h("select", {
            class: "selector",
            disabled: d.cerrada || a.guardando,
            "aria-label": pos.peso,
            onchange: (ev) => { pos.idRegistro = ev.target.value ? Number(ev.target.value) : null; },
          }, pos.opciones.map(o => h("option", {
            value: o.idRegistro === null ? "" : String(o.idRegistro),
            selected: (o.idRegistro ?? null) === (pos.idRegistro ?? null),
          }, o.texto)))))),
        !d.cerrada && h("button", {
          class: "boton", style: "margin:10px 0 18px", disabled: a.guardando,
          onclick: () => entregarAlineacion(eq),
        }, t("EntregarAlineacionDe", eq.nombre))))),
      h("p", { class: "pie-grupo" }, t("NotaAlineacion")));
  }

  async function entregarAlineacion(eq) {
    const a = estado.alineacion;
    a.guardando = true;
    pintarPanel();
    try {
      const r = await llamar("PUT", `api/encuentros/${a.id}/alineacion`, {
        idEquipo: eq.idEquipo,
        posiciones: eq.posiciones.map(p => ({ posicion: p.posicion, idRegistro: p.idRegistro ?? null })),
      });
      if (r.estado === 401) { estado.sesion = null; return iniciar(); }
      if (r.estado !== 204) { avisar(mensajeDe(r, t("NoEntregada"))); return; }
      avisar(t("Entregada", eq.nombre));
      const otra = await llamar("GET", `api/encuentros/${a.id}/alineacion`);
      if (otra.estado === 200 && estado.alineacion) estado.alineacion.datos = otra.datos;
    } catch {
      avisar(t("SinConexionAlineacion"));
    } finally {
      if (estado.alineacion) estado.alineacion.guardando = false;
      pintarPanel();
    }
  }

  // ── Orden de equipo ─────────────────────────────────────────────────────────────────────────
  //
  // En un evento que se sortea por orden equipo, la mesa puede abrir un peso a la web: entonces cada
  // agrupación dice aquí en qué orden van sus competidores (el 1 elige primero). Cuando han entregado
  // todas, el peso queda sorteado con ese orden (ver EntregaOrdenEquipo en el servidor). El panel solo
  // dice qué pesos esperan; los competidores se piden al abrir uno.

  function pintarOrdenesPendientes(p) {
    const lista = delEvento(p.ordenesEquipo);
    if (!lista.length) return null;
    return h("div", null,
      h("h2", { class: "titulo-grupo" }, t("OrdenEquipo")),
      h("div", { class: "grupo" }, lista.map(o => h("div", { class: "celda" },
        h("button", { class: "fila-enlace fila-boton", onclick: () => abrirOrdenEquipo(o.idPeso, o.idEvento) },
          h("span", null, conEvento(o.evento, o.peso)),
          h("span", { class: "detalle" + (o.entregado ? " entregado" : " pendiente") },
            o.entregado ? t("OrdenEntregado") : t("OrdenPendiente")))))),
      h("p", { class: "pie-grupo" }, t("OrdenEquipoNota")));
  }

  // La dirección del orden de un peso; con varios eventos dice de cuál es el peso.
  function rutaOrdenEquipo(idPeso, idEvento) {
    return `api/orden-equipo/${idPeso}` + (variosEventos() && idEvento ? `?evento=${idEvento}` : "");
  }

  async function abrirOrdenEquipo(idPeso, idEvento) {
    const r = await llamar("GET", rutaOrdenEquipo(idPeso, idEvento));
    if (r.estado === 401) { estado.sesion = null; return iniciar(); }
    if (r.estado !== 200) return avisar(mensajeDe(r, t("NoAbrirOrden")));
    estado.ordenEquipo = { datos: r.datos, idEvento, guardando: false };
    pintarPanel();
    window.scrollTo(0, 0);
  }

  function cerrarOrdenEquipo() {
    estado.ordenEquipo = null;
    pintarPanel();
    refrescar();
  }

  function moverCompetidor(ag, i, paso) {
    const j = i + paso;
    if (j < 0 || j >= ag.competidores.length) return;
    const [c] = ag.competidores.splice(i, 1);
    ag.competidores.splice(j, 0, c);
    pintarPanel();
  }

  function pintarOrdenEquipo() {
    const o = estado.ordenEquipo, d = o.datos;
    return h("div", null,
      h("div", { class: "filtros" }, h("button", { class: "boton-texto", onclick: cerrarOrdenEquipo }, t("VolverCompetidores"))),
      h("p", { class: "titulo-peso" }, d.peso),
      h("div", { class: "columnas" }, d.agrupaciones.map(ag => h("section", null,
        h("h2", { class: "titulo-grupo" }, ag.nombre),
        h("p", { class: "pie-grupo" }, ag.entregado ? t("OrdenYaEntregado") : t("OrdenSinEntregar")),
        h("div", { class: "grupo" }, ag.competidores.map((c, i) => h("div", { class: "celda fila-orden" },
          h("span", { class: "puesto-orden" }, String(i + 1)),
          h("div", { class: "nombre-orden" },
            h("div", { class: "nombre" }, c.nombre),
            c.club && h("div", { class: "detalle" }, c.club)),
          h("button", {
            class: "flecha", disabled: i === 0 || o.guardando, "aria-label": t("Subir"),
            onclick: () => moverCompetidor(ag, i, -1),
          }, "▲"),
          h("button", {
            class: "flecha", disabled: i === ag.competidores.length - 1 || o.guardando, "aria-label": t("Bajar"),
            onclick: () => moverCompetidor(ag, i, 1),
          }, "▼")))),
        h("button", {
          class: "boton", style: "margin:10px 0 18px", disabled: o.guardando,
          onclick: () => entregarOrdenEquipo(ag),
        }, t("EntregarOrdenDe", ag.nombre))))),
      h("p", { class: "pie-grupo nota-orden" }, t("NotaOrdenEquipo")));
  }

  async function entregarOrdenEquipo(ag) {
    const o = estado.ordenEquipo;
    o.guardando = true;
    pintarPanel();
    try {
      const r = await llamar("PUT", rutaOrdenEquipo(o.datos.idPeso, o.idEvento), {
        idAgrupacion: ag.idAgrupacion,
        registros: ag.competidores.map(c => c.idRegistro),
      });
      if (r.estado === 401) { estado.sesion = null; return iniciar(); }
      if (r.estado !== 200) { avisar(mensajeDe(r, t("OrdenNoEntregado"))); return; }
      const sorteado = !!(r.datos && r.datos.sorteado);
      avisar(sorteado ? t("OrdenEntregadoSorteado", ag.nombre) : t("OrdenEntregadoDe", ag.nombre), sorteado ? 7000 : 4000);
      // El panel se pone al día ya, sin esperar a la foto siguiente del servidor: si no, el peso
      // seguía saliendo «Pendiente» unos segundos después de entregar (o de quedar sorteado).
      const lista = (estado.panel && estado.panel.ordenesEquipo) || [];
      const enPanel = lista.find(x => x.idPeso === o.datos.idPeso && (!o.idEvento || x.idEvento === o.idEvento));
      if (sorteado) estado.panel.ordenesEquipo = lista.filter(x => x !== enPanel);
      else if (enPanel && o.datos.agrupaciones.length === 1) enPanel.entregado = true;
      if (sorteado) { estado.ordenEquipo = null; return; }
      const otra = await llamar("GET", rutaOrdenEquipo(o.datos.idPeso, o.idEvento));
      if (otra.estado === 200 && estado.ordenEquipo) estado.ordenEquipo.datos = otra.datos;
    } catch {
      avisar(t("SinConexionOrden"));
    } finally {
      if (estado.ordenEquipo) estado.ordenEquipo.guardando = false;
      pintarPanel();
      if (!estado.ordenEquipo) refrescar();
    }
  }

  iniciar();
})();

// Progressive install menu: pure state transitions (reduce), pure view (view)
// and an in-place renderer. No dependencies; used by setup-ai.mjs.

export const PRESETS = [
  { id: "core", label: "Core", desc: "Default set" },
  { id: "all", label: "Everything", desc: "Every module, including optional ones" },
  { id: "custom", label: "Custom", desc: "Pick modules by category" },
  { id: "minimal", label: "Minimal", desc: "base, node, pi" },
  { id: "gentle-ai", label: "Gentle AI", desc: "Foundation + Gentle AI workflows" },
  { id: "lifecycle", label: "Lifecycle", desc: "Status, versions, doctor (read-only)" },
];
const MINIMAL = ["base", "node", "pi"];
const GENTLE_AI = ["base", "node", "pi", "pi-workflows", "gentle-ai"];
export const CATEGORY_ORDER = ["System", "Context", "Agents", "Skills & workflows", "Memory & review", "Editors", "Extras", "Gateway"];
export const DEFAULT_MENU_CONFIG = { title: "AI Dev Suite setup", presets: PRESETS, categoryOrder: CATEGORY_ORDER, minimal: MINIMAL, gentleAi: GENTLE_AI };
const cfgOf = (config) => ({ ...DEFAULT_MENU_CONFIG, ...(config ?? {}) });

// 18 = title width: the narrowest frame that still renders the banner.
export const frameWidth = (cols) => Math.max(18, Math.min(70, (Number.isFinite(cols) ? cols : 80) - 3));

const presetSelection = (id, modules, config) => {
  const cfg = cfgOf(config);
  return id === "all" ? modules.map((m) => m.name)
    : id === "minimal" ? modules.filter((m) => cfg.minimal.includes(m.name)).map((m) => m.name)
      : id === "gentle-ai" ? modules.filter((m) => cfg.gentleAi.includes(m.name)).map((m) => m.name)
        : modules.filter((m) => m.core).map((m) => m.name);
};

export const categoriesOf = (modules, config) =>
  cfgOf(config).categoryOrder.filter((c) => modules.some((m) => m.category === c));
const inCategory = (modules, c) => modules.filter((m) => m.category === c);

export function initState(modules) {
  return { screen: "preset", cursor: 0, category: null, custom: false, done: null,
    selected: new Set(modules.filter((m) => m.core).map((m) => m.name)) };
}

// Split a raw stdin chunk into single keys. Complete escape sequences are one
// key; a trailing lone ESC or incomplete CSI prefix is returned as ""-prefixed
// remainder via { rest } so the caller can buffer it for the next chunk.
export function splitKeys(raw) {
  const keys = [];
  let i = 0;
  while (i < raw.length) {
    if (raw[i] === "\x1b") {
      if (i + 1 >= raw.length) return { keys, rest: raw.slice(i) };
      if (raw[i + 1] !== "[") { keys.push("\x1b"); i++; continue; }
      let j = i + 2;
      while (j < raw.length && !/[A-Za-z@~]/.test(raw[j])) j++;
      if (j >= raw.length) return { keys, rest: raw.slice(i) };
      keys.push(raw.slice(i, j + 1)); i = j + 1; continue;
    }
    keys.push(raw[i]); i++;
  }
  return { keys, rest: "" };
}

export function normalizeKey(raw) {
  if (raw === "\x1b[A" || raw === "k") return "up";
  if (raw === "\x1b[B" || raw === "j") return "down";
  if (raw === " ") return "space";
  if (raw === "\r" || raw === "\n") return "enter";
  if (raw === "\x1b" || raw === "\x7f" || raw === "\b") return "back";
  if (raw === "a") return "all";
  if (raw === "l") return "lifecycle";
  if (raw === "q" || raw === "\x03") return "quit";
  return null;
}

const rowCount = (s, modules, config) =>
  s.screen === "lifecycle" ? Math.max(0, (cfgOf(config).lifecycleLines ?? []).length)
    : s.screen === "preset" ? cfgOf(config).presets.length
    : s.screen === "categories" ? categoriesOf(modules, config).length + 1
      : s.screen === "modules" ? inCategory(modules, s.category).length + 2
        : s.screen === "extras" ? inCategory(modules, "Extras").length + 2
          : 0;

// Returns a new state; state.done becomes "confirm" or "quit" when finished.
export function reduce(state, rawKey, modules, config) {
  const key = normalizeKey(rawKey);
  if (!key) return state;
  const cfg = cfgOf(config);
  const s = { ...state, selected: new Set(state.selected) };
  if (key === "quit") return { ...s, done: "quit" };
  const go = (screen) => Object.assign(s, { screen, cursor: 0 });
  if (key === "up" || key === "down") {
    const n = rowCount(s, modules, cfg);
    if (n) s.cursor = (s.cursor + (key === "up" ? -1 : 1) + n) % n;
    return s;
  }
  if (s.screen === "lifecycle") {
    if (key === "back") return go("preset");
    return s;
  }
  if (s.screen === "preset") {
    if (key === "back") return { ...s, done: "quit" };
    if (key === "lifecycle") return go("lifecycle");
    if (key !== "enter") return s;
    const id = cfg.presets[s.cursor].id;
    if (id === "lifecycle") return go("lifecycle");
    s.custom = id === "custom";
    if (s.custom) return go("categories");
    s.selected = new Set(presetSelection(id, modules, cfg));
    return go("summary");
  }
  if (s.screen === "categories") {
    const cats = categoriesOf(modules, cfg);
    if (key === "back") return go("preset");
    if (key !== "enter") return s;
    if (s.cursor === cats.length) return go("summary");
    s.category = cats[s.cursor];
    if (s.category === "Extras") return go("extras");
    return go("modules");
  }
  if (s.screen === "extras") {
    const extras = inCategory(modules, "Extras");
    const returnIdx = extras.length;
    const summaryIdx = extras.length + 1;
    if (key === "back") {
      go("categories");
      s.cursor = categoriesOf(modules, cfg).indexOf("Extras");
      return s;
    }
    if (key === "space") {
      if (s.cursor < extras.length) {
        const name = extras[s.cursor].name;
        s.selected.has(name) ? s.selected.delete(name) : s.selected.add(name);
      } else if (s.cursor === returnIdx) {
        go("categories");
        s.cursor = categoriesOf(modules, cfg).indexOf("Extras");
      } else if (s.cursor === summaryIdx) {
        go("summary");
      }
      return s;
    }
    if (key === "all") {
      const allOn = extras.every((m) => s.selected.has(m.name));
      extras.forEach((m) => (allOn ? s.selected.delete(m.name) : s.selected.add(m.name)));
      return s;
    }
    if (key === "enter") {
      if (s.cursor < extras.length) {
        const name = extras[s.cursor].name;
        s.selected.has(name) ? s.selected.delete(name) : s.selected.add(name);
      } else if (s.cursor === returnIdx) {
        go("categories");
        s.cursor = categoriesOf(modules, cfg).indexOf("Extras");
      } else if (s.cursor === summaryIdx) {
        go("summary");
      }
      return s;
    }
    return s;
  }
  if (s.screen === "modules") {
    const mods = inCategory(modules, s.category);
    const returnIdx = mods.length;
    const summaryIdx = mods.length + 1;
    if (key === "back") {
      go("categories");
      s.cursor = categoriesOf(modules, cfg).indexOf(s.category);
      return s;
    }
    if (key === "space") {
      if (s.cursor < mods.length) {
        const name = mods[s.cursor].name;
        s.selected.has(name) ? s.selected.delete(name) : s.selected.add(name);
      } else if (s.cursor === returnIdx) {
        go("categories");
        s.cursor = categoriesOf(modules, cfg).indexOf(s.category);
      } else if (s.cursor === summaryIdx) {
        go("summary");
      }
      return s;
    }
    if (key === "all") {
      const allOn = mods.every((m) => s.selected.has(m.name));
      mods.forEach((m) => (allOn ? s.selected.delete(m.name) : s.selected.add(m.name)));
      return s;
    }
    if (key === "enter") {
      if (s.cursor < mods.length) {
        const name = mods[s.cursor].name;
        s.selected.has(name) ? s.selected.delete(name) : s.selected.add(name);
      } else if (s.cursor === returnIdx) {
        go("categories");
        s.cursor = categoriesOf(modules, cfg).indexOf(s.category);
      } else if (s.cursor === summaryIdx) {
        go("summary");
      }
      return s;
    }
    return s;
  }
  // summary
  if (key === "back") return go(s.custom ? "categories" : "preset");
  if (key === "enter") return { ...s, done: "confirm" };
  return s;
}

export const chosenNames = (state, modules) =>
  modules.filter((m) => state.selected.has(m.name)).map((m) => m.name);

// Rose Pine palette, mirroring gentle-ai's TUI (internal/tui/styles/styles.go).
const rose = {
  lavender: "196;167;231", mauve: "235;188;186", text: "224;222;244",
  subtext: "144;140;170", green: "156;207;216", red: "235;111;146",
  yellow: "241;202;147", blue: "49;116;143",
};
const paint = (rgb, t) => `\x1b[38;2;${rgb}m${t}\x1b[0m`;
const bold = (rgb, t) => `\x1b[1;38;2;${rgb}m${t}\x1b[0m`;
const B = (t) => bold(rose.lavender, t);   // title and primary emphasis
const H = (t) => bold(rose.mauve, t);       // section headings
const M = (t) => paint(rose.subtext, t);    // muted help text
const pointer = (on) => (on ? paint(rose.lavender, "▸") : " ");

export function view(state, modules, cols, config) {
  const cfg = cfgOf(config);
  const inner = frameWidth(cols);
  const title = String(cfg.title).slice(0, inner);
  const left = Math.floor((inner - title.length) / 2);
  const rule = paint(rose.lavender, "╔" + "═".repeat(inner) + "╗");
  const footer = paint(rose.lavender, "╚" + "═".repeat(inner) + "╝");
  const header = paint(rose.lavender, "║") + " ".repeat(left) + B(title) + " ".repeat(inner - title.length - left) + paint(rose.lavender, "║");
  const lines = [rule, header, footer];
  const count = `${state.selected.size}/${modules.length} selected`;
  if (state.screen === "preset") {
    lines.push(`  ${H("Step 1/3: choose a preset")}`, `  ${M("Arrows/j-k move   Enter select   q quit")}`, "");
    cfg.presets.forEach((p, i) => {
      const count = (p.id === "custom" || p.id === "lifecycle") ? "" : `${presetSelection(p.id, modules, cfg).length} modules`;
      lines.push(`${pointer(i === state.cursor)} ${p.label.padEnd(12)} ${count.padEnd(11)} ${p.desc}`);
    });
  } else if (state.screen === "lifecycle") {
    const all = cfg.lifecycleLines ?? ["lifecycle snapshot unavailable"];
    const page = 16;
    const offset = Math.min(state.cursor ?? 0, Math.max(0, all.length - page));
    lines.push(`  ${H("Lifecycle (read-only)")}`, `  ${M("Arrows/j-k scroll   Esc back   q quit")}`, "");
    for (const l of all.slice(offset, offset + page)) lines.push(`  ${l}`);
  } else if (state.screen === "categories") {
    lines.push(`  ${H("Step 2/3: pick a category")} (${B(count)})`, `  ${M("Arrows/j-k move   Enter open   Esc back   q quit")}`, "");
    categoriesOf(modules, cfg).forEach((c, i) => {
      const mods = inCategory(modules, c);
      const n = mods.filter((m) => state.selected.has(m.name)).length;
      const subtitle = c === "Extras" ? " [submenu]" : "";
      lines.push(`${pointer(i === state.cursor)} ${(c + subtitle).padEnd(25)} ${n}/${mods.length}`);
    });
    lines.push(`${pointer(state.cursor === categoriesOf(modules, cfg).length)} Continue to summary`);
  } else if (state.screen === "extras") {
    const extras = inCategory(modules, "Extras");
    const countSelected = extras.filter((m) => state.selected.has(m.name)).length;
    lines.push(
      `  ${H("Extras: Optional Skills & Software")} (${B(`${countSelected}/${extras.length} selected`)})`,
      `  ${M("Arrows/j-k move   Space toggle   a all/none   Enter choose   Esc back")}`,
      ""
    );
    extras.forEach((m, i) => {
      const box = state.selected.has(m.name) ? paint(rose.green, "[x]") : "[ ]";
      const isSkill = m.extra || m.kind === "skill";
      const badge = isSkill ? paint(rose.lavender, "[skill]   ") : paint(rose.blue, "[software]");
      lines.push(`${pointer(i === state.cursor)} ${box} ${m.name.padEnd(12)} ${badge} ${m.desc}`);
    });
    lines.push("");
    lines.push(`${pointer(state.cursor === extras.length)} ${B("<")} Return to category menu`);
    lines.push(`${pointer(state.cursor === extras.length + 1)} ${B(">")} Proceed directly to installation summary`);
    lines.push("");
    lines.push(`  ${M(`${countSelected} extras selected. Use Space to multi-select, then return or proceed.`)}`);
  } else if (state.screen === "modules") {
    const mods = inCategory(modules, state.category);
    const countSelected = mods.filter((m) => state.selected.has(m.name)).length;
    lines.push(
      `  ${H(state.category)} (${B(`${countSelected}/${mods.length} selected`)})`,
      `  ${M("Arrows/j-k move   Space toggle   a all/none   Enter choose   Esc back")}`,
      ""
    );
    mods.forEach((m, i) => {
      const box = state.selected.has(m.name) ? paint(rose.green, "[x]") : "[ ]";
      const tag = m.core ? ` ${paint(rose.green, "[core]    ")}` : ` ${paint(rose.yellow, "[optional]")}`;
      lines.push(`${pointer(i === state.cursor)} ${box} ${m.name.padEnd(14)} ${tag} ${m.desc}`);
    });
    lines.push("");
    lines.push(`${pointer(state.cursor === mods.length)} ${B("<")} Return to category menu`);
    lines.push(`${pointer(state.cursor === mods.length + 1)} ${B(">")} Proceed directly to installation summary`);
    lines.push("");
    lines.push(`  ${M(`${countSelected} in ${state.category} selected. Use Space to multi-select, then return or proceed.`)}`);
  } else {
    const names = chosenNames(state, modules);
    lines.push(`  ${H("Step 3/3: summary")} (${B(`${names.length} selected`)})`, `  ${M("Enter install   Esc back   q quit")}`, "");
    if (!names.length) {
      lines.push("  (nothing selected)");
    } else {
      categoriesOf(modules, cfg).forEach((c) => {
        const inCat = inCategory(modules, c).filter((m) => state.selected.has(m.name));
        if (inCat.length) {
          lines.push(`  ${B(c)} (${inCat.length}): ` + inCat.map((m) => m.name).join(", "));
        }
      });
    }
  }
  return lines;
}

// Truncate to `max` visible characters, skipping ANSI colour sequences.
export function fit(line, max) {
  let visible = 0;
  let out = "";
  for (let i = 0; i < line.length; i++) {
    const esc = /^\x1b\[[0-9;]*m/.exec(line.slice(i));
    if (esc) { out += esc[0]; i += esc[0].length - 1; continue; }
    if (visible === max) return out + "\x1b[0m";
    out += line[i];
    visible++;
  }
  return out;
}

// True when the terminal honours relative cursor-up. Legacy Windows consoles
// ignore it, so win32 needs a sign of a VT-capable host; TERM=dumb never does.
export function supportsCursorUp(env = process.env, platform = process.platform) {
  if (env.TERM === "dumb") return false;
  if (platform !== "win32") return true;
  return Boolean(env.WT_SESSION || env.ANSICON || env.ConEmuANSI === "ON" || env.TERM_PROGRAM || env.TERM);
}

// Redraws in place: moves up over the previous frame, clears to the end of the
// screen and prints once. Lines are truncated so none wraps and the line count
// stays exact. Without cursor-up support it clears the screen and homes the
// cursor instead, so only one frame is ever visible.
export function createRenderer(out, relative = supportsCursorUp()) {
  let prev = 0;
  return (lines) => {
    const cols = out.columns || 80;
    const fitted = lines.map((l) => fit(l, cols - 1));
    const head = relative ? (prev ? `\x1b[${prev}A\r` : "") + "\x1b[J" : "\x1b[2J\x1b[H";
    out.write(head + fitted.join("\n") + "\n");
    prev = fitted.length;
  };
}

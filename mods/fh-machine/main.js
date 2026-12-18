// Подключение SSH-машины к Herdr с fh-agent: форма → план → установка.
// Движок — CLI fh-machine (ставится тем же install.sh); мод — только диалог.
// Ключи мод не видит и не печатает: выбирается источник, переносит CLI по scp.

import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { exec, home, readTextFile, pickFolder, notify, closeOverlay, props, theme } from "herdr";

const FH = () => `${home()}/.local/bin/fh-machine`;
const INSTALL_HINT =
  "fh-machine не найден. Поставь интеграцию: curl -fsSL https://raw.githubusercontent.com/oartemios/freehand-herdr/main/install.sh | sh";

export default class FhMachine extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.stage = "form"; // form | plan | done
    this.busy = "";
    this.error = "";
    this.plan = [];
    this.result = [];
    this.keysMode = "local";
    this.smoke = true;
    this.localCfg = true;
    this.target = "";
    this.name = "";
    this.dir = "";
    this.envvar = "";

    const mk = (ph, set) => {
      const st = InputState.new({ placeholder: ph });
      st.on("change", (_e, cx) => { set(st.value()); this.error = ""; cx.notify(); });
      st.on("submit", (_e, cx) => this.next(cx));
      return st;
    };
    this.inTarget = mk("vps · user@10.0.0.7 · user@host:2222 · Host из ~/.ssh/config", (v) => (this.target = v));
    this.inName = mk("имя машины в Herdr (по умолчанию — хост)", (v) => (this.name = v));
    this.inDir = mk("каталог с config.toml / roles.toml / key-файлом", (v) => (this.dir = v));
    this.inEnv = mk("например OPENAI_API_KEY", (v) => (this.envvar = v));

    this.handle.focus();
    cx.timer.after(100, () => this.inTarget.focus());
    cx.spawn(async (cx) => {
      try {
        const txt = await readTextFile(`${home()}/.config/freehand-herdr/config.toml`);
        this.localCfg = txt != null;
      } catch { this.localCfg = false; }
      if (!this.localCfg && this.keysMode === "local") this.keysMode = "none";
      cx.notify();
    });
  }

  close() {
    const overlay = props()?.overlay;
    if (overlay) closeOverlay(overlay);
  }

  args() {
    const t = this.target.trim();
    if (!t) throw new Error("Укажи ssh-таргет.");
    const n = this.name.trim();
    if (n && !/^[a-z0-9-_]{1,32}$/.test(n)) throw new Error("Имя машины: 1–32 символа a-z 0-9 - _");
    let keys = this.keysMode;
    if (keys === "path") {
      const d = this.dir.trim();
      if (!d) throw new Error("Укажи каталог с конфигами.");
      keys = `path:${d}`;
    }
    if (keys === "env") {
      const v = this.envvar.trim();
      if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(v)) throw new Error("Непохоже на имя переменной окружения.");
      keys = `env:${v}`;
    }
    const a = [t];
    if (n) a.push("--name", n);
    a.push("--keys", keys);
    return a;
  }

  errText(e) {
    const msg = e?.message ? String(e.message) : String(e);
    if (/spawn|start|installed|ENOENT|No such/i.test(msg)) return INSTALL_HINT;
    return msg;
  }

  next(cx) {
    if (this.busy) return;
    if (this.stage === "done") { this.close(); return; }
    let a;
    try { a = this.args(); } catch (e) { this.error = e.message; cx.notify(); return; }
    this.error = "";
    if (this.stage === "form") {
      this.busy = "Проверяю машину…";
      cx.notify();
      cx.spawn(async (cx) => {
        try {
          const r = await exec(FH(), [...a, "--plan"], { timeout: 120000 });
          if (r.code !== 0) throw new Error(r.stderr || r.stdout || `fh-machine: код ${r.code}`);
          this.plan = r.stdout.trim().split("\n");
          this.stage = "plan";
        } catch (e) { this.error = this.errText(e); }
        this.busy = "";
        cx.notify();
      });
    } else {
      this.busy = "Ставлю… это может занять пару минут";
      cx.notify();
      cx.spawn(async (cx) => {
        try {
          const a2 = [...a, "--yes"];
          if (this.smoke) a2.push("--smoke");
          const r = await exec(FH(), a2, { timeout: 600000 });
          if (r.code !== 0) throw new Error(r.stderr || r.stdout || `fh-machine: код ${r.code}`);
          this.result = r.stdout.trim().split("\n").slice(-12);
          this.stage = "done";
          const m = this.name.trim() || this.target.trim();
          notify({
            title: "Машина подключена",
            body: `${m}: hc run --bg --on ${this.name.trim() || "<машина>"} --name dev --cwd <репо> fh-implementer`,
            level: "success",
          });
        } catch (e) { this.error = this.errText(e); }
        this.busy = "";
        cx.notify();
      });
    }
  }

  back(cx) { this.stage = "form"; this.error = ""; cx.notify(); }

  pickDir(cx) {
    cx.spawn(async (cx) => {
      const p = await pickFolder({ prompt: "Каталог с конфигами fh-agent" });
      if (p) { this.dir = p; this.inDir.set_value(p); cx.notify(); }
    });
  }

  button(primary, label, action) {
    const t = theme();
    return div()
      .h(32).px(14).flex().items_center().rounded(8)
      .bg(primary ? t.solid : t.raised)
      .text_color(primary ? t.solid_foreground : t.foreground)
      .text_size(12.5).font_medium().cursor_pointer()
      .when(this.busy && primary, (el) => el.opacity(0.5))
      .hover((s) => s.opacity(0.86))
      .on_click(() => action())
      .child(label);
  }

  input(st) {
    const t = theme();
    return Input.new(st)
      .w_full().h(34).px(10).gap(6).items_center().rounded(8)
      .border_1().border_color(t.input).bg(t.background)
      .text_size(13).text_color(t.foreground);
  }

  label(text) {
    const t = theme();
    return div().pt(14).pb(6).text_size(11.5).font_medium().text_color(t.dim).child(text);
  }

  radio(cx, mode, title, sub) {
    const t = theme();
    const on = this.keysMode === mode;
    const disabled = mode === "local" && !this.localCfg;
    return div()
      .id(`fhm-key-${mode}`)
      .mt(6).p(10).rounded(8).border_1()
      .border_color(on ? t.accent : t.input)
      .bg(on ? t.raised : t.background)
      .when(disabled, (el) => el.opacity(0.45))
      .when(!disabled, (el) => el.cursor_pointer().hover((s) => s.opacity(0.9)).on_click(() => { this.keysMode = mode; this.error = ""; cx.notify(); }))
      .child(div().text_size(13).font_medium().child(title))
      .child(div().pt(2).text_size(11.5).text_color(t.dim).child(disabled ? "нет локального ~/.config/freehand-herdr/config.toml" : sub));
  }

  lines(arr, size = 12.5) {
    const t = theme();
    return v_flex().pt(10).gap(2).children(
      arr.map((l) => div().text_size(size).line_height("18px").text_color(t.muted).child(l)),
    );
  }

  render(cx) {
    const t = theme();
    return v_flex()
      .id("fh-machine")
      .track_focus(this.handle)
      .on_key_down((event, cx) => {
        if (event.key === "escape") this.close();
        else if (event.key === "enter") this.next(cx);
      })
      .w_full().min_h(0).p(18)
      .bg(t.popover).text_color(t.foreground)
      .child(
        h_flex().items_center()
          .child(div().flex_1().text_size(15).font_semibold().child("Подключить машину с fh-agent"))
          .child(
            div().id("fhm-esc").px(6).py(2).rounded(5).text_size(11).text_color(t.dim)
              .cursor_pointer().hover((s) => s.bg(t.hover).text_color(t.foreground))
              .on_click(() => this.close()).child("Esc"),
          ),
      )
      .when(this.stage === "form", (el) =>
        el
          .child(this.label("SSH-таргет"))
          .child(this.input(this.inTarget))
          .child(this.label("Имя машины (опционально)"))
          .child(this.input(this.inName))
          .child(this.label("Ключи для удалённого агента"))
          .child(this.radio(cx, "local", "Из локального конфига", "~/.config/freehand-herdr: config + roles + key-файл"))
          .child(this.radio(cx, "path", "Из каталога…", "свой config.toml / roles.toml / key-файл"))
          .when(this.keysMode === "path", (el2) =>
            el2.child(
              h_flex().pt(6).gap(8).items_center()
                .child(div().flex_1().child(this.input(this.inDir)))
                .child(this.button(false, "Выбрать…", () => this.pickDir(cx))),
            ),
          )
          .child(this.radio(cx, "env", "Переменная окружения на машине", "ключ не переносится; пишется только config с api_key_env"))
          .when(this.keysMode === "env", (el2) => el2.child(div().pt(6).child(this.input(this.inEnv))))
          .child(this.radio(cx, "none", "Не переносить", "провайдер freehand по умолчанию / freehand login на машине"))
          .child(div().pt(8).text_size(11.5).text_color(t.dim).child("Значения ключей не печатаются: перенос только scp, права 700/600."))
          .child(
            h_flex().id("fhm-smoke").pt(12).gap(8).items_center().cursor_pointer()
              .on_click(() => { this.smoke = !this.smoke; cx.notify(); })
              .child(
                div().w(16).h(16).rounded(4).border_1()
                  .border_color(this.smoke ? t.accent : t.input)
                  .bg(this.smoke ? t.solid : t.background)
                  .flex().items_center().justify_center()
                  .text_size(11).text_color(t.solid_foreground)
                  .child(this.smoke ? "✓" : ""),
              )
              .child(div().text_size(12.5).child("Дымовой тест после установки (fh-scout, ~минута)")),
          )
          .when(Boolean(this.error), (el2) => el2.child(div().pt(10).text_size(12).text_color(t.blocked).child(this.error)))
          .child(
            h_flex().pt(16).gap(8).justify_end()
              .child(this.button(false, "Отмена", () => this.close()))
              .child(this.button(true, this.busy || "Дальше", () => this.next(cx))),
          ),
      )
      .when(this.stage === "plan", (el) =>
        el
          .child(this.lines(this.plan))
          .child(div().pt(10).text_size(11.5).text_color(t.dim).child("«Подключить» — единственный шаг, который меняет машину."))
          .when(Boolean(this.error), (el2) => el2.child(div().pt(10).text_size(12).text_color(t.blocked).child(this.error)))
          .child(
            h_flex().pt(16).gap(8).justify_end()
              .child(this.button(false, "Назад", () => this.back(cx)))
              .child(this.button(true, this.busy || "Подключить", () => this.next(cx))),
          ),
      )
      .when(this.stage === "done", (el) =>
        el
          .child(div().pt(12).text_size(13).font_medium().child("Готово. Агенты запускаются как локальные, только с --on:"))
          .child(this.lines(this.result, 12))
          .when(Boolean(this.error), (el2) => el2.child(div().pt(10).text_size(12).text_color(t.blocked).child(this.error)))
          .child(h_flex().pt(16).justify_end().child(this.button(true, "Закрыть", () => this.close()))),
      );
  }
}

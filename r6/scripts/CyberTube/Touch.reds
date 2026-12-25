module CyberTube
import Codeware.UI.*
import Codeware.UI.TextInput.*

// The player's controls, on the TV itself: point at the screen and they come up, click them like a touchscreen,
// look away or leave them alone and only the picture is left.
public struct NCSpot { public let name: CName; public let x: Float; public let y: Float; public let w: Float; public let h: Float; public let page: Int32; }   // page 0 = player, 1 = settings, 2 = search, 3 to 6 = one setting

public class CyberTubeTouch extends IScriptable {
  private let m_sys: wref<CyberTubeSystem>;
  private let m_k: Float; private let m_w: Float; private let m_h: Float;      // units per sheet unit, sheet size
  private let m_all: ref<inkCanvas>;
  private let m_bar: ref<inkCanvas>;
  private let m_low: ref<inkCanvas>;
  private let m_mid: ref<inkCanvas>;
  private let m_set: ref<inkCanvas>;
  private let m_find: ref<inkCanvas>;
  private let m_dot: ref<inkImage>;
  private let m_spots: array<NCSpot>;
  private let m_looks: array<wref<inkWidget>>;
  private let m_picked: array<Bool>;                 // a choice that is on
  private let m_halo: ref<inkImage>; private let m_glass: ref<inkImage>;
  private let m_names: array<wref<inkText>>;
  private let m_title: ref<inkText>; private let m_by: ref<inkText>; private let m_time: ref<inkText>; private let m_total: ref<inkText>;
  private let m_play: ref<inkImage>; private let m_vol: ref<inkImage>;
  private let m_back: ref<inkCanvas>; private let m_fwd: ref<inkCanvas>; private let m_prev: ref<inkImage>; private let m_next: ref<inkImage>;
  private let m_track: ref<inkImage>; private let m_gear: ref<inkImage>;
  private let m_fill: ref<inkImage>; private let m_knob: ref<inkImage>; private let m_part: ref<inkRectangle>; private let m_loud: ref<inkImage>; private let m_loudKnob: ref<inkImage>;
  private let m_from: ref<inkText>; private let m_to: ref<inkText>; private let m_note: ref<inkText>;
  private let m_ticks: array<ref<inkImage>>; private let m_tickOf: array<CName>; private let m_pages: array<ref<inkCanvas>>; private let m_pageOf: array<Int32>;
  private let m_sizes: array<ref<inkCanvas>>; private let m_sizeName: array<ref<inkText>>;
  private let m_ask: ref<inkCanvas>; private let m_old: ref<inkCanvas>; private let m_fast: ref<inkText>; private let m_pace: ref<inkImage>; private let m_paceKnob: ref<inkImage>;
  private let m_tone: ref<inkImage>; private let m_pin: ref<inkImage>; private let m_pinIn: ref<inkImage>; private let m_tones: array<Int32>; private let m_toneOn: array<ref<inkImage>>; private let m_tint: Int32;
  private let m_query: ref<inkText>; private let m_info: ref<inkText>; private let m_hits: array<ref<inkCanvas>>;
  private let m_up: Bool; private let m_page: Int32; private let m_over: Int32;
  private let m_x: Float; private let m_y: Float; private let m_ox: Float; private let m_oy: Float; private let m_gx: Float; private let m_moved: Float; private let m_rx: Float; private let m_ry: Float; private let m_hold: Float;      // the dot, how far the mouse took it from where V looks, and where V looked
  public let m_wait: Bool;            // about to play, no picture yet: the middle belongs to the waiting card
  private let m_began: Float; private let m_web: Bool;            // on a computer: its own pointer is there already
  private let m_drag: CName; private let m_n: Int32;
  private let m_typing: CName; private let m_keys: wref<CyberTubeKeys>;
  private let m_start: String; private let m_end: String; private let m_words: String; private let m_say: String; private let m_shown: Int32;

  // ---- drawing helpers: everything is placed in sheet units and turned into the set's own
  private func S(v: Float) -> Float = v * this.m_k
  private func At(w: ref<inkWidget>, x: Float, y: Float) -> Void { w.SetMargin(new inkMargin(this.S(x), this.S(y), 0.0, 0.0)); }
  private func Sheet(to: ref<inkCanvas>, name: CName) -> ref<inkCanvas> {
    let c = new inkCanvas(); c.SetName(name); c.SetSize(new Vector2(this.S(this.m_w), this.S(this.m_h))); c.Reparent(to); return c;
  }
  // y is the middle of the line
  private func Text(to: ref<inkCanvas>, name: CName, text: String, size: Float, style: CName, x: Float, y: Float) -> ref<inkText> {
    let t = NCSInk.Text(to, name, Max(RoundMath(this.S(size)), 8), style, n"MainColors.White"); t.SetText(text); t.SetAnchorPoint(new Vector2(0.0, 0.5)); this.At(t, x, y); return t;
  }
  private func Right(to: ref<inkCanvas>, name: CName, size: Float, style: CName, x: Float, y: Float) -> ref<inkText> { let t = this.Text(to, name, "", size, style, x, y); t.SetAnchorPoint(new Vector2(1.0, 0.5)); return t; }
  private func Mid(to: ref<inkCanvas>, name: CName, text: String, size: Float, style: CName, x: Float, y: Float) -> ref<inkText> { let t = this.Text(to, name, text, size, style, x, y); t.SetAnchorPoint(new Vector2(0.5, 0.5)); return t; }
  private func Round(to: ref<inkCanvas>, name: CName, x: Float, y: Float, w: Float, h: Float, r: Float) -> ref<inkImage> { let i = NCSInk.Round(to, name, this.S(w), this.S(h), this.S(r)); this.At(i, x, y); return i; }
  private func Box(to: ref<inkCanvas>, name: CName, x: Float, y: Float, w: Float, h: Float, color: CName) -> ref<inkRectangle> {
    let b = NCSInk.Box(to, name, this.S(w), MaxF(this.S(h), 1.0), color); this.At(b, x, y); return b;
  }
  private func Icon(to: ref<inkCanvas>, name: CName, x: Float, y: Float, w: Float, h: Float) -> ref<inkImage> {      // x, y = middle
    let i = new inkImage(); i.SetName(name); i.SetAtlasResource(r"base\\gameplay\\gui\\cybertube\\icons.inkatlas"); i.SetTexturePart(name);
    i.SetSize(new Vector2(this.S(w), this.S(h))); i.SetAnchorPoint(new Vector2(0.5, 0.5)); i.SetRenderTransformPivot(new Vector2(0.5, 0.5));
    this.At(i, x, y); i.Reparent(to); return i;
  }
  private func Spot(name: CName, x: Float, y: Float, w: Float, h: Float, page: Int32, look: ref<inkWidget>, opt label: ref<inkText>) -> Void {
    let s: NCSpot; s.name = name; s.x = x; s.y = y; s.w = w; s.h = h; s.page = page;
    ArrayPush(this.m_spots, s); ArrayPush(this.m_looks, look); ArrayPush(this.m_names, label); ArrayPush(this.m_picked, false);
  }
  private func Tap(name: CName, part: CName, x: Float, y: Float, size: Float, area: Float, opt page: Int32) -> ref<inkImage> {
    let i = this.Icon(this.m_bar, part, x, y, size, size); i.SetOpacity(0.9); this.Spot(name, x - area / 2.0, y - area / 2.0, area, area, page, i); return i;
  }
  private func Button(to: ref<inkCanvas>, name: CName, text: String, x: Float, y: Float, w: Float, h: Float, page: Int32) -> ref<inkText> {
    let b = this.Round(to, name, x, y, w, h, h / 2.0); b.SetOpacity(0.13);
    let t = this.Mid(to, name, text, 28.0, n"Medium", x + w / 2.0, y + h / 2.0); this.Spot(name, x, y, w, h, page, b, t); return t;
  }

  public func Build(sys: ref<CyberTubeSystem>, root: ref<inkCanvas>, k: Float, w: Float, h: Float, web: Bool) -> Void {
    this.m_sys = sys; this.m_web = web; this.m_k = k; this.m_w = w; this.m_h = h; this.m_over = -1; this.m_x = -1.0; this.m_shown = -1;
    this.m_all = this.Sheet(root, n"touch"); this.m_all.SetVisible(false);
    this.m_bar = this.Sheet(this.m_all, n"player"); let c = this.m_bar;
    this.m_low = this.Sheet(c, n"low"); let l = this.m_low;
    this.m_halo = this.Icon(c, n"dot", 0.0, 0.0, 10.0, 10.0); this.m_halo.SetOpacity(0.0);
    // top: close and title, then search, volume, settings. Page -1 = there on every page.
    this.Tap(n"close", n"close", 66.0, 66.0, 56.0, 88.0, -1);
    this.m_title = this.Text(c, n"title", "", 36.0, n"Bold", 126.0, 50.0);
    this.m_by = this.Text(c, n"by", "", 25.0, n"Regular", 126.0, 90.0); this.m_by.SetOpacity(0.75);
    this.m_gear = this.Tap(n"gear", n"gear", w - 66.0, 66.0, 54.0, 88.0, -1);
    let lx = w - 290.0;
    let rail = this.Round(c, n"rail", lx, 63.0, 150.0, 6.0, 3.0); rail.SetOpacity(0.35);
    this.m_loud = this.Round(c, n"loud", lx, 63.0, 6.0, 6.0, 3.0);
    this.m_loudKnob = this.Icon(c, n"dot", lx, 66.0, 22.0, 22.0); this.Spot(n"volume", lx - 10.0, 36.0, 170.0, 60.0, -1, rail);
    this.m_vol = this.Tap(n"mute", n"vol", w - 342.0, 66.0, 56.0, 80.0, -1);
    this.m_glass = this.Tap(n"search", n"search", w - 440.0, 66.0, 52.0, 84.0, -1);
    // middle: play, ten seconds back and on, previous and next
    this.m_mid = this.Sheet(c, n"middle"); let m = this.m_mid; let y = h / 2.0;
    this.m_play = this.Icon(m, n"pause", w / 2.0, y, 170.0, 170.0); this.Spot(n"play", w / 2.0 - 95.0, y - 95.0, 190.0, 190.0, 0, this.m_play);
    this.m_back = this.Ten(m, n"back", w / 2.0 - 230.0, y); this.m_fwd = this.Ten(m, n"fwd", w / 2.0 + 230.0, y);
    this.m_prev = this.Icon(m, n"prev", w / 2.0 - 420.0, y, 90.0, 90.0); this.Spot(n"prev", w / 2.0 - 480.0, y - 60.0, 120.0, 120.0, 0, this.m_prev);
    this.m_next = this.Icon(m, n"next", w / 2.0 + 420.0, y, 90.0, 90.0); this.Spot(n"next", w / 2.0 + 360.0, y - 60.0, 120.0, 120.0, 0, this.m_next);
    // bottom: time, progress, length
    y = h - 62.0;
    this.m_time = this.Text(l, n"time", "", 28.0, n"Medium", 44.0, y); this.m_total = this.Right(l, n"total", 28.0, n"Medium", w - 44.0, y);
    let track = this.Round(l, n"track", 170.0, y - 4.0, w - 340.0, 8.0, 4.0); track.SetOpacity(0.35); this.m_track = track; this.Spot(n"seek", 150.0, y - 38.0, w - 300.0, 76.0, 0, track);
    this.m_fill = this.Round(l, n"fill", 170.0, y - 4.0, 8.0, 8.0, 4.0); this.m_fill.SetTintColor(NCSInk.Red());
    this.m_part = this.Box(l, n"part", 170.0, y - 13.0, 1.0, 26.0, n"MainColors.Yellow"); this.m_part.SetOpacity(0.55);
    this.m_knob = this.Icon(l, n"dot", 170.0, y, 30.0, 30.0); this.m_knob.SetTintColor(NCSInk.Red());
    // YouTube said no: the two things that help. A refused connection: try again, sign in. Too young: sign in, then try again
    this.m_ask = this.Sheet(this.m_all, n"ask"); y = h * 0.8; this.Button(this.m_ask, n"ask_again", "Try again", w / 2.0 - 270.0, y - 34.0, 260.0, 68.0, 0); this.Button(this.m_ask, n"ask_sign", "Sign in", w / 2.0 + 10.0, y - 34.0, 260.0, 68.0, 0);
    this.m_old = this.Sheet(this.m_all, n"old"); this.Button(this.m_old, n"ask_old", "Sign in", w / 2.0 - 130.0, y - 34.0, 260.0, 68.0, 0);
    this.Settings(); this.Colours(); this.Search(); this.m_tint = 0 - 1;
    this.m_dot = this.Icon(this.m_all, n"dot", 0.0, 0.0, 20.0, 20.0);
  }
  private func Ten(to: ref<inkCanvas>, name: CName, x: Float, y: Float) -> ref<inkCanvas> {
    let c = this.Sheet(to, name); this.Icon(c, name, x, y, 104.0, 104.0); this.Mid(c, n"ten", "10", 24.0, n"Bold", x, y + 5.0);
    this.Spot(name, x - 65.0, y - 65.0, 130.0, 130.0, 0, c); return c;
  }
  // Settings, in the order and shape everybody knows: a row for each, and a page of its own behind the ones with more than two answers.
  // Pages: 1 all of them, 3 speed, 4 quality, 5 loop, 6 the part that repeats, 7 the colour.
  private func Left() -> Float = this.m_w - 642.0
  private func Tall(p: Int32) -> Float { switch p { case 1: return 556.0; case 3: return 404.0; case 4: return 166.0 + 64.0 * Cast<Float>(this.Sizes()); case 5: return 294.0; case 6: return 322.0; case 7: return 366.0; } return 0.0; }
  private func Line(c: ref<inkCanvas>, name: CName, icon: CName, label: String, y: Float, h: Float, page: Int32, more: Bool) -> ref<inkText> {
    let x = this.Left(); let bg = this.Round(c, name, x + 10.0, y, 600.0, h, 24.0); bg.SetOpacity(0.001); let m = y + h / 2.0;
    if NotEquals(icon, n"") { this.Icon(c, icon, x + 50.0, m, 46.0, 46.0); }
    let t = this.Text(c, n"label", label, 30.0, n"Medium", x + 92.0, m); let v = this.Right(c, n"value", 28.0, n"Regular", x + (more ? 556.0 : 588.0), m); v.SetOpacity(0.75);
    if more { let a = this.Icon(c, n"right", x + 580.0, m, 30.0, 30.0); a.SetOpacity(0.75); }
    this.Spot(name, x + 10.0, y, 600.0, h, page, bg, v); return t;
  }
  private func Choice(c: ref<inkCanvas>, name: CName, label: String, y: Float, page: Int32) -> ref<inkText> {
    let l = this.Line(c, name, n"", label, y, 64.0, page, false); let t = this.Icon(c, n"tick", this.Left() + 50.0, y + 32.0, 40.0, 40.0); t.SetVisible(false); ArrayPush(this.m_ticks, t); ArrayPush(this.m_tickOf, name); return l;
  }
  // the quality page lists what this video has, best first: row_z0 to row_z5
  private func Sizes() -> Int32 { let n = 0; while n < 6 && NCS_Got(10 + n) > 0 { n += 1; } return n; }
  private func SizeRow(i: Int32) -> CName = StringToName("row_z" + IntToString(i))
  private func Size(h: Int32) -> String = IntToString(h) + "p" + (h >= 720 ? " HD" : "")
  private func Tick(name: CName, on: Bool) -> Void { let i = 0; while i < ArraySize(this.m_ticks) { if Equals(this.m_tickOf[i], name) { this.m_ticks[i].SetVisible(on); } i += 1; } }
  private func Under(page: Int32, title: String) -> ref<inkCanvas> {
    let c = this.Sheet(this.m_all, StringToName("page" + IntToString(page))); c.SetVisible(false); let x = this.Left(); ArrayPush(this.m_pages, c); ArrayPush(this.m_pageOf, page);
    let bg = this.Round(c, n"up", x + 10.0, 138.0, 600.0, 64.0, 24.0); bg.SetOpacity(0.001); this.Icon(c, n"left", x + 50.0, 170.0, 34.0, 34.0); this.Text(c, n"title", title, 30.0, n"Bold", x + 92.0, 170.0);
    this.Spot(n"row_up", x + 10.0, 138.0, 600.0, 64.0, page, bg); let r = this.Box(c, n"rule", x, 211.0, 620.0, 1.5, n"MainColors.White"); r.SetOpacity(0.16); return c;
  }
  private func Settings() -> Void {
    this.m_set = this.Sheet(this.m_all, n"settings"); let c = this.m_set; let x = this.Left(); let y = 140.0; c.SetVisible(false);
    this.Line(c, n"row_speed", n"speed", "Playback speed", y, 66.5, 1, true);
    this.Line(c, n"row_quality", n"tune", "Quality", y + 66.5, 66.5, 1, true);
    this.Line(c, n"row_words", n"words", "Captions", y + 133.0, 66.5, 1, false);
    this.Line(c, n"row_loop", n"loop", "Loop", y + 199.5, 66.5, 1, true);
    this.Line(c, n"row_part", n"ab", "Repeat a part", y + 266.0, 66.5, 1, true);
    this.Line(c, n"row_over", n"show", "Show controls", y + 332.5, 66.5, 1, false);
    this.Line(c, n"row_colour", n"", "Colour", y + 399.0, 66.5, 1, true);
    this.Line(c, n"row_sign", n"user", "YouTube sign-in", y + 465.5, 66.5, 1, false);
    this.m_tone = this.Icon(c, n"dot", x + 50.0, y + 432.25, 36.0, 36.0);
    // speed: the value, a slider between minus and plus, and the usual steps below
    c = this.Under(3, "Playback speed"); this.m_fast = this.Mid(c, n"fast", "1.00x", 46.0, n"Bold", x + 310.0, 266.0);
    let l = this.Round(c, n"less", x + 26.0, 306.0, 64.0, 64.0, 32.0); l.SetOpacity(0.13); this.Icon(c, n"minus", x + 58.0, 338.0, 36.0, 36.0); this.Spot(n"less", x + 26.0, 306.0, 64.0, 64.0, 3, l);
    let m = this.Round(c, n"faster", x + 530.0, 306.0, 64.0, 64.0, 32.0); m.SetOpacity(0.13); this.Icon(c, n"plus", x + 562.0, 338.0, 36.0, 36.0); this.Spot(n"faster", x + 530.0, 306.0, 64.0, 64.0, 3, m);
    let rail = this.Round(c, n"pace", x + 120.0, 334.0, 380.0, 8.0, 4.0); rail.SetOpacity(0.35); this.Spot(n"pace", x + 104.0, 306.0, 412.0, 64.0, 3, rail);
    this.m_pace = this.Round(c, n"pacefill", x + 120.0, 334.0, 8.0, 8.0, 4.0); this.m_paceKnob = this.Icon(c, n"dot", x + 120.0, 338.0, 30.0, 30.0);
    this.Button(c, n"s100", "1.0", x + 22.0, 396.0, 88.0, 56.0, 3); this.Button(c, n"s125", "1.25", x + 119.6, 396.0, 88.0, 56.0, 3); this.Button(c, n"s150", "1.5", x + 217.2, 396.0, 88.0, 56.0, 3);
    this.Button(c, n"s175", "1.75", x + 314.8, 396.0, 88.0, 56.0, 3); this.Button(c, n"s200", "2.0", x + 412.4, 396.0, 88.0, 56.0, 3); this.Button(c, n"s300", "3.0", x + 510.0, 396.0, 88.0, 56.0, 3);
    let u = this.Mid(c, n"normal", "Normal", 23.0, n"Regular", x + 66.0, 478.0); u.SetOpacity(0.7);
    c = this.Under(4, "Quality"); this.Choice(c, n"row_q0", "Auto", 220.0, 4); let i = 0;
    while i < 6 { let r = this.Sheet(c, this.SizeRow(i)); ArrayPush(this.m_sizes, r); ArrayPush(this.m_sizeName, this.Choice(r, this.SizeRow(i), " ", 284.0 + 64.0 * Cast<Float>(i), 4)); i += 1; }
    c = this.Under(5, "Loop"); this.Choice(c, n"row_l0", "Off", 220.0, 5); this.Choice(c, n"row_l1", "This video", 284.0, 5); this.Choice(c, n"row_l2", "Whole playlist", 348.0, 5);
    c = this.Under(6, "Repeat a part"); this.m_from = this.Button(c, n"from", "0:00", x + 26.0, 236.0, 254.0, 64.0, 6); this.Mid(c, n"dash", "to", 28.0, n"Regular", x + 310.0, 268.0); this.m_to = this.Button(c, n"to", "0:00", x + 340.0, 236.0, 254.0, 64.0, 6);
    this.Button(c, n"repeat", "Repeat this part", x + 26.0, 318.0, 568.0, 64.0, 6); this.m_note = this.Text(c, n"note", "", 25.0, n"Regular", x + 34.0, 416.0); this.m_note.SetOpacity(0.7);
  }
  // colour: a wheel to drag on (painted into the picture), six ready ones, and the way back
  private func Wx() -> Float = this.Left() + 156.0
  private func Wy() -> Float = 353.0
  private func Colours() -> Void {
    let c = this.Under(7, "Colour"); let x = this.Left(); let w = this.Round(c, n"wheel", this.Wx() - 118.0, this.Wy() - 118.0, 236.0, 236.0, 118.0); w.SetOpacity(0.001); this.Spot(n"wheel", this.Wx() - 124.0, this.Wy() - 124.0, 248.0, 248.0, 7, w);
    this.m_pin = this.Icon(c, n"dot", this.Wx(), this.Wy(), 38.0, 38.0); this.m_pinIn = this.Icon(c, n"dot", this.Wx(), this.Wy(), 26.0, 26.0);
    this.Tone(c, n"tone0", 1 + 55 * 101 + 92, x + 354.0, 270.0); this.Tone(c, n"tone1", 1 + 185 * 101 + 80, x + 452.0, 270.0); this.Tone(c, n"tone2", 1 + 325 * 101 + 78, x + 550.0, 270.0);
    this.Tone(c, n"tone3", 1 + 140 * 101 + 75, x + 354.0, 358.0); this.Tone(c, n"tone4", 1 + 268 * 101 + 68, x + 452.0, 358.0); this.Tone(c, n"tone5", 1 + 24 * 101 + 88, x + 550.0, 358.0);
    this.Button(c, n"plain", "Default", x + 316.0, 412.0, 272.0, 58.0, 7);
  }
  private func Tone(c: ref<inkCanvas>, name: CName, colour: Int32, x: Float, y: Float) -> Void {
    let i = this.Icon(c, n"dot", x, y, 66.0, 66.0); i.SetTintColor(NCSInk.Hue(Cast<Float>((colour - 1) / 101), Cast<Float>((colour - 1) % 101) / 100.0)); i.SetOpacity(0.85);
    let t = this.Icon(c, n"tick", x, y, 40.0, 40.0); t.SetTintColor(NCSInk.Dark()); t.SetVisible(false); this.Spot(name, x - 44.0, y - 42.0, 88.0, 84.0, 7, i); ArrayPush(this.m_tones, colour); ArrayPush(this.m_toneOn, t);
  }
  private func Turn(x: Float, y: Float) -> Void {
    let a = x - this.Wx(); let b = y - this.Wy(); let far = MinF(SqrtF(a * a + b * b) / 118.0, 1.0); if a == 0.0 && b == 0.0 { a = 1.0; }
    let h = Rad2Deg(AtanF(b, a)); if h < 0.0 { h += 360.0; } this.m_sys.SetColour(1 + Min(RoundMath(h), 359) * 101 + RoundMath(100.0 * far));
  }
  // The search page lies over the dimmed video like the player's controls do: the bar sits in the top row, the results are open rows below.
  // Thumbnails and the highlighted row are painted into the picture itself.
  private func Search() -> Void {
    this.m_find = this.Sheet(this.m_all, n"find"); let c = this.m_find; let w = this.m_w; let x = 60.0; c.SetVisible(false);
    let bw = w - 400.0 - 126.0; let f = this.Round(c, n"field", 126.0, 22.0, bw, 88.0, 44.0); f.SetOpacity(0.001); this.Spot(n"field", 126.0, 22.0, bw - 80.0, 88.0, 2, f);
    this.m_query = this.Text(c, n"query", "", 29.0, n"Regular", 158.0, 66.0);
    let go = this.Icon(c, n"search", 126.0 + bw - 44.0, 66.0, 42.0, 42.0); go.SetOpacity(0.9); this.Spot(n"go", 126.0 + bw - 80.0, 30.0, 80.0, 72.0, 2, go);
    this.m_info = this.Mid(c, n"info", "", 30.0, n"Regular", w / 2.0, this.m_h / 2.0); this.m_info.SetOpacity(0.7);
    let i = 0; let tw = 208.0; let th = 117.0;
    while i < 5 {
      let r = this.Sheet(c, StringToName("hit" + IntToString(i))); let y = this.Row(i); let tx = x + tw + 30.0;
      let b = this.Box(r, n"bg", x, y, 1.0, 1.0, n"MainColors.White"); b.SetOpacity(0.001); this.Spot(StringToName("hit" + IntToString(i)), x - 14.0, y - 9.0, w - 2.0 * x + 28.0, th + 18.0, 2, b);
      this.Text(r, n"name", "", 31.0, n"Medium", tx, y + 40.0); let by = this.Text(r, n"by", "", 25.0, n"Regular", tx, y + 82.0); by.SetOpacity(0.65);
      let plate = this.Round(r, n"plate", x + tw - 8.0, y + th - 40.0, 40.0, 32.0, 9.0); plate.SetAnchorPoint(new Vector2(1.0, 0.0)); plate.SetTintColor(NCSInk.Dark()); plate.SetOpacity(0.82);
      this.Right(r, n"len", 21.0, n"Medium", x + tw - 17.0, y + th - 24.0);
      r.SetVisible(false); ArrayPush(this.m_hits, r); i += 1;
    }
  }
  private func Row(i: Int32) -> Float = 144.0 + Cast<Float>(i) * MinF((this.m_h - 158.0) / 5.0, 150.0)
  private func Browse(on: Bool) -> Void { NCS_Browse(on, 60.0 / this.m_w, this.Row(0) / this.m_h, 208.0 / this.m_w, 117.0 / this.m_h, (this.Row(1) - this.Row(0)) / this.m_h); }

  // ---- pointing
  private func Now() -> Float = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_sys.GetGameInstance()))
  public func IsUp() -> Bool = this.m_up
  // the panes behind the controls, painted into the picture so the video really shows through them
  private func Pane(i: Int32, on: Bool, x: Float, y: Float, w: Float, h: Float, r: Float) -> Void {
    if on { NCS_Glass(i, x / this.m_w, y / this.m_h, w / this.m_w, h / this.m_h, r / this.m_h, 0.0); } else { NCS_Glass(i, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); }
  }
  private func Glass() -> Void {
    if !this.m_sys.Leads(this) { return; }
    NCS_GlassShow(this.m_up, this.m_page != 2 && this.Video()); NCS_Wheel(this.m_up && this.m_page == 7, this.Wx() / this.m_w, this.Wy() / this.m_h, 112.0 / this.m_h); if !this.m_up { return; }
    let w = this.m_w; let y = this.m_h / 2.0; let p = this.m_page; let video = this.Video(); let shut = p > 0 || NCS_State() != 0;
    let long = this.m_title.IsVisible() ? MaxF(this.m_title.GetDesiredWidth(), this.m_by.GetDesiredWidth()) / this.m_k + 140.0 : 88.0;
    this.Pane(0, shut, 22.0, 22.0, MinF(long, w - 530.0), 88.0, 44.0);
    let left = p == 2 ? w - 388.0 : w - 488.0; this.Pane(1, true, left, 22.0, (this.m_gear.IsVisible() ? w - 22.0 : w - 116.0) - left, 88.0, 44.0);
    let mid = p == 0 && video && !this.m_wait;
    this.Pane(2, mid, w / 2.0 - 90.0, y - 90.0, 180.0, 180.0, 90.0); this.Pane(3, mid && this.m_back.IsVisible(), w / 2.0 - 295.0, y - 65.0, 130.0, 130.0, 65.0); this.Pane(4, mid && this.m_fwd.IsVisible(), w / 2.0 + 165.0, y - 65.0, 130.0, 130.0, 65.0);
    this.Pane(5, mid && this.m_prev.IsVisible(), w / 2.0 - 475.0, y - 55.0, 110.0, 110.0, 55.0); this.Pane(6, mid && this.m_next.IsVisible(), w / 2.0 + 365.0, y - 55.0, 110.0, 110.0, 55.0);
    this.Pane(7, p != 2 && video, 22.0, this.m_h - 104.0, w - 44.0, 84.0, 42.0);
    let ask = this.Asks(); let old = ask && NCS_Got(4) == 2; this.Pane(10, ask, w / 2.0 - (old ? 130.0 : 270.0), this.m_h * 0.8 - 34.0, 260.0, 68.0, 34.0); this.Pane(11, ask && !old, w / 2.0 + 10.0, this.m_h * 0.8 - 34.0, 260.0, 68.0, 34.0);
    this.Pane(8, p == 1 || p > 2, this.Left(), 128.0, 620.0, this.Tall(p), 36.0); this.Pane(9, p == 2, 126.0, 22.0, w - 526.0, 88.0, 44.0);
  }
  public func IsAimed() -> Bool = this.m_x >= 0.0 && (this.m_up || this.Silent())
  private func Silent() -> Bool = this.m_sys.Quiet() && this.Video()
  public func IsFaced() -> Bool = this.m_x >= 0.0
  public func Typing() -> Bool = NotEquals(this.m_typing, n"") && this.Now() - this.m_began > 0.4      // not the click that opened the box
  public func IsPage() -> Bool = this.m_page > 0
  public func IsSearch() -> Bool = this.m_page == 2
  private func Asks() -> Bool = this.m_page == 0 && NCS_State() == 5 && NCS_Got(4) > 0
  public func Video() -> Bool { let st = NCS_State(); return st == 2 || st == 3 || st == 4 || st == 6; }
  // called every frame: where V points on the glass, 0..1, or away from it
  public func Point(on: Bool, x: Float, y: Float) -> Void {
    let t = this.Now(); x *= this.m_w; y *= this.m_h;
    if this.m_ox != 0.0 || this.m_oy != 0.0 {      // moved while typing: the dot glides back under V's eyes once V looks around again
      if on && Equals(this.m_typing, n"") && AbsF(x + y - this.m_gx) > 1.0 { this.m_ox *= 0.86; this.m_oy *= 0.86; if AbsF(this.m_ox) + AbsF(this.m_oy) < 1.5 { this.m_ox = 0.0; this.m_oy = 0.0; } }
      this.m_gx = x + y; if on { x = ClampF(x + this.m_ox, 0.0, this.m_w); y = ClampF(y + this.m_oy, 0.0, this.m_h); }
    } else { this.m_gx = x + y; }
    if on {
      if this.m_x < 0.0 || AbsF(x - this.m_rx) + AbsF(y - this.m_ry) > 26.0 { this.m_moved = t; this.m_rx = x; this.m_ry = y; }      // V's breathing sways the view about 8 at the Glen's distance, twice that from a far couch
      this.m_x = x; this.m_y = y;
      this.At(this.m_dot, x, y);
    } else { this.m_x = -1.0; }
    let busy = NotEquals(this.m_typing, n"") || NotEquals(this.m_drag, n"");
    let up = busy || (this.Asks() && this.m_sys.Leads(this)) || t < this.m_hold || (on && (this.m_up || !this.Silent()) && t - this.m_moved < (this.m_page > 0 || !this.Video() ? 15.0 : NCS_State() == 3 ? 6.0 : 3.0));
    if NotEquals(up, this.m_up) { this.Raise(up); }
    if !this.m_up { return; }
    this.m_dot.SetVisible(on && !this.m_web && !Equals(this.m_typing, n"search"));
    this.Hover(on ? this.Find(x, y) : -1);
    if on && Equals(this.m_drag, n"volume") { this.Loud(x); }
    if on && Equals(this.m_drag, n"pace") { NCS_SetSpeed(0.25 + 2.75 * ClampF((x - this.Left() - 120.0) / 380.0, 0.0, 1.0)); }
    if on && Equals(this.m_drag, n"wheel") { this.Turn(x, y); }
    this.m_n += 1; if this.m_n % 4 == 0 || busy { this.Draw(); }
  }
  private func Raise(up: Bool) -> Void {
    this.m_up = up; this.m_all.StopAllAnimations(); if !up { NCS_GlassShow(false, false); }
    if up { this.m_all.SetVisible(true); this.Draw(); NCSInk.Fade(this.m_all, this.m_all.GetOpacity() < 1.0 ? this.m_all.GetOpacity() : 0.0, 1.0, 0.15); }
    else { this.Page(0); this.Hover(-1); NCSInk.Fade(this.m_all, 1.0, 0.0, 0.25); }
  }
  // a page on a computer has the picture now: this TV shows it without controls
  public func Rests() -> Void { this.m_x = -1.0; this.m_hold = 0.0; this.m_drag = n""; this.Typed(false); this.m_hold = 0.0; if this.m_up { this.Raise(false); } }
  // brings the controls up for a while without pointing: chosen in the TV's menu
  public func Call() -> Void { this.m_hold = this.Now() + 5.0; if !this.Video() && NCS_State() != 1 { this.Page(2); this.Type(n"search"); } }
  public func Hide() -> Void { if this.m_up { this.Raise(false); } this.Page(0); this.m_all.SetVisible(false); this.m_hold = 0.0; this.m_x = -1.0; if IsDefined(this.m_keys) { this.m_keys.Close(); } }

  private func Usable(s: NCSpot) -> Bool {
    if s.page != this.m_page && s.page >= 0 { return false; }
    let video = this.Video();
    switch s.name {
      case n"close": return this.m_page > 0 || NCS_State() != 0;
      case n"ask_again": case n"ask_sign": return this.Asks() && NCS_Got(4) == 1; case n"ask_old": return this.Asks() && NCS_Got(4) == 2;
      case n"search": return this.m_page != 2;
      case n"row_sign": return this.m_sys.CanSign(); case n"gear": return video; case n"play": return video && !this.m_wait;
      case n"back": case n"fwd": return video && !this.m_wait && !NCS_Live() && NCS_Duration() > 0.0;
      case n"seek": return video && !NCS_Live() && NCS_Duration() > 0.0;
      case n"prev": case n"next": return video && !this.m_wait && NCS_ListCount() > 0;
      case n"row_l2": return NCS_ListCount() > 0; case n"row_speed": return !NCS_Live(); case n"row_part": return !NCS_Live() && NCS_Duration() > 0.0; case n"row_words": return NCS_Got(3) > 0;
      case n"row_z0": return NCS_Got(10) > 0; case n"row_z1": return NCS_Got(11) > 0; case n"row_z2": return NCS_Got(12) > 0;
      case n"row_z3": return NCS_Got(13) > 0; case n"row_z4": return NCS_Got(14) > 0; case n"row_z5": return NCS_Got(15) > 0;
      case n"hit0": return StrLen(NCS_Found(0, 0)) > 0; case n"hit1": return StrLen(NCS_Found(1, 0)) > 0; case n"hit2": return StrLen(NCS_Found(2, 0)) > 0;
      case n"hit3": return StrLen(NCS_Found(3, 0)) > 0; case n"hit4": return StrLen(NCS_Found(4, 0)) > 0;
    }
    return true;
  }
  private func Find(x: Float, y: Float) -> Int32 {
    let i = 0;
    while i < ArraySize(this.m_spots) {
      let s = this.m_spots[i];
      if x >= s.x && x <= s.x + s.w && y >= s.y && y <= s.y + s.h && this.Usable(s) { return i; }
      i += 1;
    }
    return -1;
  }
  private func Rest(i: Int32) -> Float {
    let s = this.m_spots[i]; if this.m_picked[i] { return 0.82; }
    if Equals(s.name, n"seek") || Equals(s.name, n"volume") { return 0.35; }
    if StrBeginsWith(NameToString(s.name), "ask") { return 0.13; }
    if s.page <= 0 || Equals(s.name, n"go") { return 0.9; } if Equals(s.name, n"wheel") { return 0.001; } if StrBeginsWith(NameToString(s.name), "tone") { return 0.85; }
    if StrBeginsWith(NameToString(s.name), "row") { return 0.001; } if Equals(s.name, n"pace") { return 0.35; }
    return StrBeginsWith(NameToString(s.name), "hit") ? 0.001 : Equals(s.name, n"field") ? 0.001 : 0.13;
  }
  private func Lit(i: Int32) -> Float {
    let s = this.m_spots[i]; if this.m_picked[i] { return 0.95; } if Equals(s.name, n"wheel") { return 0.001; } if StrBeginsWith(NameToString(s.name), "tone") { return 1.0; } if StrBeginsWith(NameToString(s.name), "ask") { return 0.3; } if s.page <= 0 && NotEquals(s.name, n"seek") && NotEquals(s.name, n"volume") || Equals(s.name, n"go") { return 1.0; }
    if s.page <= 0 || Equals(s.name, n"pace") { return 0.55; } if StrBeginsWith(NameToString(s.name), "row") { return 0.13; }
    return StrBeginsWith(NameToString(s.name), "hit") ? 0.001 : Equals(s.name, n"field") ? 0.05 : 0.26;
  }
  private func Hover(i: Int32) -> Void {
    if i == this.m_over { return; }
    if this.m_over >= 0 { this.m_looks[this.m_over].SetOpacity(this.Rest(this.m_over)); }
    this.m_over = i; this.m_halo.SetOpacity(0.0); let row = -1;
    if i >= 0 {
      let s = this.m_spots[i]; this.m_looks[i].SetOpacity(this.Lit(i)); let name = NameToString(s.name);
      if StrBeginsWith(name, "hit") { row = StringToInt(StrRight(name, 1)); }
      if s.page <= 0 && !StrBeginsWith(name, "ask") && NotEquals(s.name, n"seek") && NotEquals(s.name, n"volume") {       // a soft disc behind the icon, as on a phone
        this.m_halo.SetSize(new Vector2(this.S(s.w), this.S(s.h))); this.At(this.m_halo, s.x + s.w / 2.0, s.y + s.h / 2.0); this.m_halo.SetOpacity(0.16);
      }
      this.Sound(n"ui_menu_hover");
    }
    NCS_Hover(row);
  }
  private func Sound(name: CName) -> Void { GameObject.PlaySoundEvent(GetPlayer(this.m_sys.GetGameInstance()), name); }

  public func State() -> String = "up=" + ToString(this.m_up) + " page=" + IntToString(this.m_page) + " at " + FloatToStringPrec(this.m_x, 1) + "," + FloatToStringPrec(this.m_y, 1) + " over=" + (this.m_over >= 0 ? NameToString(this.m_spots[this.m_over].name) : "-") + " frames=" + IntToString(this.m_n) + " typing=" + NameToString(this.m_typing) + " keys=" + ToString(IsDefined(this.m_keys)) + " drag=" + NameToString(this.m_drag) + " sheet=" + IntToString(RoundMath(this.m_w)) + "x" + IntToString(RoundMath(this.m_h)) + " idle=" + FloatToStringPrec(this.Now() - this.m_moved, 1) + " say=" + this.m_say

  // ---- touching
  public func Press() -> Bool {
    if this.m_x < 0.0 { return false; }
    this.m_moved = this.Now(); if !this.m_up { if this.Silent() { this.Raise(true); return true; } return false; }
    let i = this.Find(this.m_x, this.m_y);
    if NotEquals(this.m_typing, n"") {
      let n = i >= 0 ? this.m_spots[i].name : n""; if Equals(n, this.m_typing) || (Equals(n, n"field") && Equals(this.m_typing, n"search")) { return true; }
      if NotEquals(n, n"from") && NotEquals(n, n"to") { this.Typed(i >= 0 && NotEquals(n, n"close")); }      // from one time to the other the keyboard stays with us
    }
    if i < 0 {
      if this.m_page > 0 && this.m_page != 2 && this.m_x > this.Left() && this.m_y > 128.0 && this.m_y < 128.0 + this.Tall(this.m_page) { return true; }
      if this.m_page > 0 { this.Page(0); this.Sound(n"ui_menu_onpress"); } else { if this.Video() { this.m_sys.Toggle(); } else { if NCS_State() != 1 && !this.Asks() { this.Do(n"search"); } } }      // next to a page: back to the picture; on the picture: pause and go on
      return true;
    }
    let name = this.m_spots[i].name;
    if Equals(name, n"seek") || Equals(name, n"volume") || Equals(name, n"pace") || Equals(name, n"wheel") { this.m_drag = name; return true; }
    this.Sound(n"ui_menu_onpress"); this.Do(name); return true;
  }
  public func Release() -> Void {
    if Equals(this.m_drag, n"seek") && this.m_x >= 0.0 { NCS_Seek(this.Spotted() * NCS_Duration()); }
    this.m_drag = n""; this.m_moved = this.Now();
  }
  private func Spotted() -> Float = ClampF((this.m_x - 170.0) / (this.m_w - 340.0), 0.0, 1.0)
  private func Loud(x: Float) -> Void { this.m_sys.SetVolume(RoundMath(100.0 * ClampF((x - (this.m_w - 290.0)) / 150.0, 0.0, 1.0))); }
  public func Do(name: CName) -> Void {
    let s = this.m_sys;
    switch name {
      case n"close": if this.m_page > 0 { this.Page(0); } else { NCS_Stop(); } break;
      case n"gear": this.m_say = ""; this.Page(this.m_page == 0 || this.m_page == 2 ? 1 : 0); break;
      case n"search": this.Page(2); this.Type(n"search"); break;
      case n"ask_again": s.Retry(); break;
      case n"ask_old": if s.Waits() { s.Retry(); } else { if s.Refused() { s.UseFirefox(); } else { s.SignIn(); } } break;
      case n"ask_sign": s.SignIn(); break;
      case n"mute": s.Mute(); break;
      case n"play": s.Toggle(); break;
      case n"back": s.Skip(-10.0); break;
      case n"fwd": s.Skip(10.0); break;
      case n"prev": NCS_Skip(-1); break;
      case n"next": NCS_Skip(1); break;
      case n"row_up": this.Page(1); break;
      case n"row_speed": this.Page(3); break;
      case n"row_quality": this.Page(4); break;
      case n"row_loop": this.Page(5); break;
      case n"row_part": this.m_say = ""; this.Page(6); break;
      case n"row_colour": this.Page(7); break;
      case n"tone0": s.SetColour(this.m_tones[0]); break;
      case n"tone1": s.SetColour(this.m_tones[1]); break;
      case n"tone2": s.SetColour(this.m_tones[2]); break;
      case n"tone3": s.SetColour(this.m_tones[3]); break;
      case n"tone4": s.SetColour(this.m_tones[4]); break;
      case n"tone5": s.SetColour(this.m_tones[5]); break;
      case n"plain": s.SetColour(0); break;
      case n"row_words": s.SetWords(!s.Words()); break;
      case n"row_over": s.SetQuiet(!s.Quiet()); break;
      case n"row_sign": if s.Signed() > 0 { s.SignOut(); } else { s.SignIn(); } break;
      case n"less": NCS_SetSpeed(NCS_Speed() - 0.05); break;
      case n"faster": NCS_SetSpeed(NCS_Speed() + 0.05); break;
      case n"s100": NCS_SetSpeed(1.0); break;
      case n"s125": NCS_SetSpeed(1.25); break;
      case n"s150": NCS_SetSpeed(1.5); break;
      case n"s175": NCS_SetSpeed(1.75); break;
      case n"s200": NCS_SetSpeed(2.0); break;
      case n"s300": NCS_SetSpeed(3.0); break;
      case n"row_q0": s.SetQuality(0); break;
      case n"row_z0": s.SetQuality(NCS_Got(10)); break;
      case n"row_z1": s.SetQuality(NCS_Got(11)); break;
      case n"row_z2": s.SetQuality(NCS_Got(12)); break;
      case n"row_z3": s.SetQuality(NCS_Got(13)); break;
      case n"row_z4": s.SetQuality(NCS_Got(14)); break;
      case n"row_z5": s.SetQuality(NCS_Got(15)); break;
      case n"row_l0": NCS_SetLoop(0); break;
      case n"row_l1": NCS_SetLoop(1); break;
      case n"row_l2": NCS_SetLoop(2); break;
      case n"from": this.Type(n"from"); break;
      case n"to": this.Type(n"to"); break;
      case n"repeat": if NCS_MarkA() >= 0.0 { NCS_SetMarks(-1.0, -1.0); this.m_say = ""; } else { this.Repeat(); } break;
      case n"field": this.Type(n"search"); break;
      case n"go": this.Go(); break;
      case n"hit0": this.Pick(0); break;
      case n"hit1": this.Pick(1); break;
      case n"hit2": this.Pick(2); break;
      case n"hit3": this.Pick(3); break;
      case n"hit4": this.Pick(4); break;
    }
    this.Draw();
  }
  private func Page(p: Int32) -> Void {
    if p == this.m_page { return; }
    if p != 2 { NCS_FindEnd(); this.m_words = ""; }
    if IsDefined(this.m_keys) && p < 2 { this.m_typing = n""; this.m_keys.Close(); }
    this.m_page = p; this.m_shown = -1; this.m_set.SetVisible(p == 1); this.m_find.SetVisible(p == 2); this.m_mid.SetVisible(p == 0); this.m_low.SetVisible(p != 2); this.Browse(p == 2); this.Hover(-1);
    let i = 0; while i < ArraySize(this.m_pages) { this.m_pages[i].SetVisible(this.m_pageOf[i] == p); i += 1; }
    if p == 6 { let a = NCS_MarkA(); if a >= 0.0 { this.m_start = CyberTubeInfo.Clock(a); this.m_end = CyberTubeInfo.Clock(NCS_MarkB()); } }
  }
  private func Pick(i: Int32) -> Void { let l = NCS_Found(i, 3); if StrLen(l) > 0 { this.m_sys.Play(l); this.Page(0); } }
  private func Go() -> Void {
    if StrLen(this.m_words) == 0 { this.Type(n"search"); return; }
    if !NCS_Find(this.m_words) { this.m_sys.Play(this.m_words); this.Page(0); }
  }

  // ---- typing: V's keyboard writes into the box that was touched
  // the game holds V's head still while a text box is open: the mouse moves the dot instead
  public func Nudge(dx: Float, dy: Float) -> Void {
    if this.m_web || Equals(this.m_typing, n"") || this.m_x < 0.0 { return; }
    this.m_ox += ClampF(this.m_x + dx, 0.0, this.m_w) - this.m_x; this.m_oy += ClampF(this.m_y + dy, 0.0, this.m_h) - this.m_y;
    this.m_x = ClampF(this.m_x + dx, 0.0, this.m_w); this.m_y = ClampF(this.m_y + dy, 0.0, this.m_h); this.m_moved = this.Now();
  }
  // Enter or Tab on the start goes on to the end
  public func Next() -> Bool { if Equals(this.m_typing, n"from") { this.Type(n"to"); this.Draw(); return true; } return false; }
  private func Type(what: CName) -> Void {
    if IsDefined(this.m_keys) && NotEquals(this.m_typing, n"") && NotEquals(this.m_typing, what) {     // one text box for all of them: closing it for a new one would let V's keys through to the game
      let was = this.m_typing; let text = this.m_keys.Text(); this.m_typing = what; if NotEquals(was, n"search") { this.Enter(was, text); }
      this.m_say = ""; this.m_keys.Again(Equals(what, n"search") ? this.m_words : "", Equals(what, n"search") ? 300 : 8); return;
    }
    this.m_typing = what; this.m_say = ""; this.m_began = this.Now();
    if Equals(what, n"search") { NCS_FindEnd(); }
    if IsDefined(this.m_keys) { return; }
    let k = new CyberTubeKeys(); this.m_keys = k; let copied = Equals(what, n"search") ? this.m_sys.Fresh() : "";
    k.Begin(this, Equals(what, n"search") ? (StrLen(this.m_words) > 0 ? this.m_words : copied) : "", Equals(what, n"search") ? 300 : 8);
  }
  public func Gone(k: ref<CyberTubeKeys>) -> Void { if this.m_keys == k { this.Typed(false); } }
  public func Keys() -> ref<CyberTubeKeys> = this.m_keys
  public func Typed(done: Bool) -> Void {
    let what = this.m_typing; if Equals(what, n"") { return; }
    let text = IsDefined(this.m_keys) ? this.m_keys.Text() : ""; this.m_typing = n""; if IsDefined(this.m_keys) { this.m_keys.Close(); } this.m_keys = null;
    this.m_moved = this.Now(); this.m_hold = this.m_moved + 4.0;
    if !done { if Equals(what, n"search") && !this.Video() { this.Page(0); } this.Draw(); return; }
    this.Enter(what, text);
  }
  public func Enter(what: CName, text: String) -> Void {
    if Equals(what, n"search") { this.m_words = text; if StrLen(text) > 0 { this.Go(); } }
    if Equals(what, n"from") && StrLen(text) > 0 { this.m_start = text; this.Repeat(); }
    if Equals(what, n"to") && StrLen(text) > 0 { this.m_end = text; this.Repeat(); }
    this.Draw();
  }
  // typed times: "1:23", "83" or "1:02:03". No start means the beginning, no end means the end of the video.
  public func Repeat() -> Void {
    let dur = NCS_Duration(); if NCS_Live() || dur <= 0.0 { this.m_say = "This one cannot be repeated"; return; }
    let a = this.Read(this.m_start, 0.0); let b = this.Read(this.m_end, dur);
    if a < 0.0 || b < 0.0 { this.m_say = "Type a time like 1:23"; return; }
    if a >= dur { this.m_say = "This video is only " + CyberTubeInfo.Clock(dur) + " long"; return; }
    b = MinF(b, dur); if b < a + 1.0 { this.m_say = "The end has to come after the start"; return; }
    this.m_start = CyberTubeInfo.Clock(a); this.m_end = CyberTubeInfo.Clock(b); this.m_say = "Repeating " + this.m_start + " to " + this.m_end;
    NCS_SetMarks(a, b); if NCS_Position() < a || NCS_Position() > b { NCS_Seek(a); }
  }
  private func Read(t: String, none: Float) -> Float {
    let i = 0; let all = 0; let part = 0; let any = false;
    while i < StrLen(t) {
      let c = StrMid(t, i, 1);
      if Equals(c, ":") || Equals(c, ".") { all = (all + part) * 60; part = 0; }
      else { if NotEquals(c, " ") { let d = StrFindFirst("0123456789", c); if d < 0 { return -1.0; } part = part * 10 + d; any = true; } }
      i += 1;
    }
    return any ? Cast<Float>(all + part) : none;
  }

  // ---- what is shown
  private func Lines() -> String { let h = NCS_Got(0); if h <= 0 { return ""; } return IntToString(h) + "p" + (NCS_Got(1) > 30 ? IntToString(NCS_Got(1)) : "") + (h >= 720 ? " HD" : ""); }
  private func Label(name: CName, text: String, on: Bool) -> Void {
    let i = 0;
    while i < ArraySize(this.m_spots) {
      if Equals(this.m_spots[i].name, name) { if StrLen(text) > 0 { this.m_names[i].SetText(text); } 
        if NotEquals(on, this.m_picked[i]) { this.m_picked[i] = on; this.m_names[i].BindProperty(n"tintColor", on ? n"MainColors.Black" : n"MainColors.White"); this.m_names[i].SetFontStyle(on ? n"Bold" : n"Medium"); this.m_looks[i].SetOpacity(i == this.m_over ? this.Lit(i) : this.Rest(i)); }
        return;
      }
      i += 1;
    }
  }
  private func Typing(what: CName, text: String, none: String) -> String {
    if NotEquals(this.m_typing, what) || !IsDefined(this.m_keys) { return StrLen(text) > 0 ? text : none; }
    let t = this.m_keys.Text(); let most = Equals(what, n"search") ? Cast<Int32>((this.m_w - 680.0) / 15.5) : 8;
    if StrLen(t) > most { t = StrRight(t, most); }
    return t + (Cast<Int32>(this.Now() * 2.0) % 2 == 0 ? "|" : " ");
  }
  private func Draw() -> Void { this.Paint(); this.Glass(); }
  private func Paint() -> Void {
    let st = NCS_State(); let video = this.Video(); let live = NCS_Live(); let dur = NCS_Duration(); let list = NCS_ListCount(); let vol = this.m_sys.Volume();
    NCSInk.Say(this.m_title, video || st == 1 ? NCS_Cut(NCS_Title(), Cast<Int32>((this.m_w - 620.0) / 19.5)) : "CyberTube", n"Bold"); let top = this.m_page != 2; this.m_title.SetVisible(top && (video || st == 1)); this.m_by.SetVisible(top); this.m_glass.SetVisible(top);
    NCSInk.Say(this.m_by, video ? NCS_Detail() + (list > 0 ? "   " + IntToString(NCS_ListAt()) + " / " + IntToString(list) : "") : "", n"Regular");
    this.At(this.m_title, 126.0, StrLen(this.m_by.GetText()) > 0 ? 50.0 : 66.0);
    this.m_vol.SetTexturePart(vol == 0 ? n"mute" : vol < 50 ? n"low" : n"vol");
    this.m_loud.SetSize(new Vector2(MaxF(this.S(1.5 * Cast<Float>(vol)), this.S(6.0)), this.S(6.0))); this.At(this.m_loudKnob, this.m_w - 290.0 + 1.5 * Cast<Float>(vol), 66.0);
    this.Label(n"ask_old", this.m_sys.Waits() ? "Try again" : (this.m_sys.Refused() ? "Use Firefox" : "Sign in"), false);
    this.m_ask.SetVisible(this.Asks() && NCS_Got(4) == 1); this.m_old.SetVisible(this.Asks() && NCS_Got(4) == 2); this.m_play.SetVisible(video && !this.m_wait); this.m_play.SetTexturePart(st == 4 ? n"replay" : st == 3 ? n"play" : n"pause");
    let mid = video && !this.m_wait; this.m_back.SetVisible(mid && !live && dur > 0.0); this.m_fwd.SetVisible(mid && !live && dur > 0.0); this.m_prev.SetVisible(mid && list > 0); this.m_next.SetVisible(mid && list > 0);
    let at = dur > 0.0 ? ClampF(NCS_Position() / dur, 0.0, 1.0) : 0.0; if Equals(this.m_drag, n"seek") { at = this.Spotted(); }
    let wide = this.m_w - 340.0; let y = this.m_h - 62.0;
    this.m_time.SetText(!video ? "" : live ? "LIVE" : CyberTubeInfo.Clock(at * dur)); this.m_total.SetText(video && !live ? CyberTubeInfo.Clock(dur) : "");
    this.m_fill.SetSize(new Vector2(MaxF(this.S(wide * at), this.S(8.0)), this.S(8.0))); this.At(this.m_knob, 170.0 + wide * at, y);
    let a = NCS_MarkA(); let b = NCS_MarkB(); let line = video && !live; this.m_knob.SetVisible(line); this.m_fill.SetVisible(line); this.m_track.SetVisible(line); this.m_gear.SetVisible(video); this.m_part.SetVisible(a >= 0.0 && b > a && dur > 0.0);
    if a >= 0.0 && b > a && dur > 0.0 { this.m_part.SetSize(new Vector2(MaxF(this.S(wide * (b - a) / dur), 1.0), this.S(26.0))); this.At(this.m_part, 170.0 + wide * a / dur, y - 13.0); }
    let mine = this.m_sys.Colour(); if mine != this.m_tint {
      this.m_tint = mine; let own = mine > 0; let c = own ? NCSInk.Hue(this.m_sys.Hue(), this.m_sys.Strength()) : NCSInk.Red(); let soft = own ? c : NCSInk.White();
      this.m_fill.SetTintColor(c); this.m_knob.SetTintColor(c); this.m_tone.SetTintColor(c); this.m_pinIn.SetTintColor(c); this.m_pace.SetTintColor(soft); this.m_paceKnob.SetTintColor(soft); for t in this.m_ticks { t.SetTintColor(soft); }
      let r = Deg2Rad(this.m_sys.Hue()); let d = 112.0 * this.m_sys.Strength(); this.At(this.m_pin, this.Wx() + CosF(r) * d, this.Wy() + SinF(r) * d); this.At(this.m_pinIn, this.Wx() + CosF(r) * d, this.Wy() + SinF(r) * d);
      this.m_pin.SetVisible(own); this.m_pinIn.SetVisible(own); let i = 0; while i < ArraySize(this.m_tones) { this.m_toneOn[i].SetVisible(this.m_tones[i] == mine); i += 1; }
    }
    if this.m_page == 7 { this.Label(n"plain", "", mine == 0); }
    if this.m_page == 1 {
      this.Label(n"row_colour", mine == 0 ? "Default" : "Your own", false);
      let sp = NCS_Speed(); let q = NCS_Quality(); let got = this.Lines(); let mode = NCS_LoopMode();
      this.Label(n"row_speed", live ? "Live" : AbsF(sp - 1.0) < 0.01 ? "Normal" : FloatToStringPrec(sp, 2) + "x", false); this.Label(n"row_quality", q == 0 ? (StrLen(got) > 0 ? "Auto (" + got + ")" : "Auto") : got, false);
      this.Label(n"row_words", NCS_Got(3) == 0 ? "Not available" : this.m_sys.Words() ? "On" : "Off", false); this.Label(n"row_loop", mode == 0 ? "Off" : mode == 1 ? "This video" : "Playlist", false);
      this.Label(n"row_part", a >= 0.0 ? CyberTubeInfo.Clock(a) + " to " + CyberTubeInfo.Clock(b) : "Off", false); this.Label(n"row_sign", CyberTubeSystem.Browser(this.m_sys.Signed()), false); this.Label(n"row_over", this.m_sys.Quiet() ? "On click" : "When pointing", false);
    }
    if this.m_page == 3 {
      let sp = NCS_Speed(); this.m_fast.SetText(FloatToStringPrec(sp, 2) + "x"); let at = 380.0 * (sp - 0.25) / 2.75; this.m_pace.SetSize(new Vector2(MaxF(this.S(at), this.S(8.0)), this.S(8.0))); this.At(this.m_paceKnob, this.Left() + 120.0 + at, 338.0);
      this.Label(n"s100", "", AbsF(sp - 1.0) < 0.01); this.Label(n"s125", "", AbsF(sp - 1.25) < 0.01); this.Label(n"s150", "", AbsF(sp - 1.5) < 0.01); this.Label(n"s175", "", AbsF(sp - 1.75) < 0.01); this.Label(n"s200", "", AbsF(sp - 2.0) < 0.01); this.Label(n"s300", "", AbsF(sp - 3.0) < 0.01);
    }
    if this.m_page == 4 {
      let q = NCS_Quality(); let n = this.Sizes(); let i = 0; this.Tick(n"row_q0", q == 0); this.Label(n"row_q0", this.Lines(), false);
      while i < 6 {       // asked for more than there is: the mark goes to the best one below it
        let h = NCS_Got(10 + i); this.m_sizes[i].SetVisible(i < n); this.m_sizeName[i].SetText(this.Size(h));
        this.Tick(this.SizeRow(i), q > 0 && (h <= q || i == n - 1) && (i == 0 || NCS_Got(9 + i) > q)); i += 1;
      }
    }
    if this.m_page == 5 { let mode = NCS_LoopMode(); this.Tick(n"row_l0", mode == 0); this.Tick(n"row_l1", mode == 1); this.Tick(n"row_l2", mode == 2); this.Label(n"row_l2", list > 0 ? " " : "No playlist open", false); }
    if this.m_page == 6 {
      this.m_from.SetText(this.Typing(n"from", this.m_start, "0:00")); this.m_to.SetText(this.Typing(n"to", this.m_end, CyberTubeInfo.Clock(dur)));
      this.Label(n"repeat", a >= 0.0 ? "Stop repeating" : "Repeat this part", a >= 0.0); this.m_note.SetText(StrLen(this.m_say) > 0 ? this.m_say : "Click a time to type it, like 1:23");
    }
    if this.m_page == 2 {
      let f = NCS_Finding(); NCSInk.Say(this.m_query, this.Typing(n"search", NCS_Cut(this.m_words, Cast<Int32>((this.m_w - 680.0) / 15.5)), "Search or paste a link"), n"Regular");
      let none = f == 2 && StrLen(NCS_Found(0, 0)) == 0;
      this.m_info.SetText(none ? "Nothing found" : f == 0 ? (Equals(this.m_typing, n"search") ? "Press Enter to search, Esc to close" : "") : "");
      if f != this.m_shown {
        this.m_shown = f; let i = 0;
        while i < 5 {
          let r = this.m_hits[i]; let t = f == 2 ? NCS_Found(i, 0) : ""; r.SetVisible(StrLen(t) > 0);
          if StrLen(t) > 0 { NCSInk.Say(r.GetWidget(n"name") as inkText, NCS_Cut(t, Cast<Int32>((this.m_w - 380.0) / 16.5)), n"Medium"); NCSInk.Say(r.GetWidget(n"by") as inkText, NCS_Found(i, 1), n"Regular"); let len = NCS_Found(i, 2); (r.GetWidget(n"len") as inkText).SetText(len);
            let plate = r.GetWidget(n"plate"); plate.SetVisible(StrLen(len) > 0); plate.SetSize(new Vector2(this.S(Cast<Float>(StrLen(len)) * 12.2 + 20.0), this.S(32.0))); }
          i += 1;
        }
      }
    }
  }
}

// the box V types into opens with everything selected, as in a browser: Enter takes the old words or the copied link, typing replaces them
public class CyberTubeField extends HubTextInput {
  public static func Make() -> ref<CyberTubeField> { let f = new CyberTubeField(); f.CreateInstance(); return f; }
  public func All() -> Void { this.m_selection.SetMaxPosition(this.m_text.GetLength()); this.m_selection.SelectAll(); }
}

// Takes V's keyboard while something is typed on the TV. Nothing of it is seen: the words appear on the TV.
public class CyberTubeKeys extends InGamePopup {
  private let m_field: wref<CyberTubeField>;
  private let m_touch: wref<CyberTubeTouch>;
  private let m_first: String; private let m_most: Int32;
  public func Begin(t: ref<CyberTubeTouch>, first: String, most: Int32) -> Void {
    this.m_touch = t; this.m_first = first; this.m_most = most;
    this.Open(GameInstance.GetInkSystem().GetLayer(n"inkHUDLayer").GetGameController() as inkGameController);
  }
  public func Again(first: String, most: Int32) -> Void { this.m_first = first; this.m_most = most; if IsDefined(this.m_field) { this.m_field.SetMaxLength(most); this.m_field.SetText(first); this.m_field.All(); } }
  public func Fill(t: String) -> Void { if IsDefined(this.m_field) { this.m_field.SetText(t); } }
  public func Text() -> String = IsDefined(this.m_field) ? this.m_field.GetText() : ""
  protected func CreateVignette() -> Void {}
  protected func SetBackgroundBlur() -> Void {}
  protected func ResetBackgroundBlur() -> Void {}
  protected func SetTimeDilation() -> Void {}
  protected func ResetTimeDilation() -> Void {}
  // the usual popup look ("inkModalPopupState") blurs the whole world: only the keyboard is taken here, the TV stays sharp
  protected func SetUIContext() -> Void { GameInstance.GetUISystem(this.GetGame()).PushGameContext(UIGameContext.ModalPopup); }
  protected func ResetUIContext() -> Void { GameInstance.GetUISystem(this.GetGame()).PopGameContext(UIGameContext.ModalPopup); }
  protected func CreateContainer() -> Void { super.CreateContainer(); this.m_container.SetOpacity(0.001); }
  protected cb func OnCreate() -> Void {
    super.OnCreate(); let f = CyberTubeField.Make(); f.SetName(n"keys"); f.SetMaxLength(this.m_most); f.SetWidth(900.0); f.Reparent(this.m_container); f.SetText(this.m_first); this.m_field = f; f.All();
  }
  protected cb func OnShow() -> Void { super.OnShow(); this.m_closeAction = n"NCS_none"; GameInstance.GetCallbackSystem().RegisterCallback(n"Input/Key", this, n"OnKey"); GameInstance.GetCallbackSystem().RegisterCallback(n"Input/Axis", this, n"OnAxis"); this.GetGameController().RequestSetFocus(this.m_field.GetRootWidget()); }      // "cancel" also sits on the C key, which has to type a c here
  protected cb func OnShown() -> Void { super.OnShown(); this.GetGameController().RequestSetFocus(this.m_field.GetRootWidget()); this.m_field.All(); }
  protected cb func OnHide() -> Void { super.OnHide(); GameInstance.GetCallbackSystem().UnregisterCallback(n"Input/Key", this); GameInstance.GetCallbackSystem().UnregisterCallback(n"Input/Axis", this); if IsDefined(this.m_touch) { this.m_touch.Gone(this); } }
  public func UseCursor() -> Bool = false
  private cb func OnAxis(evt: ref<AxisInputEvent>) -> Void {
    if !IsDefined(this.m_touch) { return; } let v = evt.GetValue();
    switch evt.GetKey() { case EInputKey.IK_MouseX: this.m_touch.Nudge(v * 1.4, 0.0); break; case EInputKey.IK_MouseY: this.m_touch.Nudge(0.0, v * 1.4); break; }
  }
  private cb func OnKey(evt: ref<KeyInputEvent>) -> Void {
    if NotEquals(evt.GetAction(), EInputAction.IACT_Release) || !IsDefined(this.m_touch) { return; }
    if (Equals(evt.GetKey(), EInputKey.IK_Enter) || Equals(evt.GetKey(), EInputKey.IK_Tab)) && !this.m_touch.Next() { this.m_touch.Typed(true); return; }
    if Equals(evt.GetKey(), EInputKey.IK_Escape) || Equals(evt.GetKey(), EInputKey.IK_Pad_B_CIRCLE) { this.m_touch.Typed(false); }
  }
}

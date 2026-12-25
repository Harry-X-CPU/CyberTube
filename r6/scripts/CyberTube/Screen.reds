module CyberTube

public abstract class NCSInk {
  public static func Text(to: wref<inkCompoundWidget>, name: CName, size: Int32, style: CName, color: CName) -> ref<inkText> {
    let t = new inkText(); t.SetName(name);
    t.SetFontFamily("base\\gameplay\\gui\\fonts\\foreign\\japanese\\mgenplus\\mgenplus.inkfontfamily");   // the game's cleanest typeface, and it knows Japanese titles
    t.SetFontStyle(style); t.SetFontSize(size);
    t.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle"); t.BindProperty(n"tintColor", color);
    t.SetFitToContent(true); t.Reparent(to); return t;
  }
  // a text of somebody else: titles come in every language, and no font of the game knows them all
  public static func Say(t: ref<inkText>, text: String, style: CName) -> Void {
    if Equals(t.GetText(), text) { return; }
    let family = "base\\gameplay\\gui\\fonts\\foreign\\japanese\\mgenplus\\mgenplus.inkfontfamily"; let plain = Equals(style, n"Bold") ? n"Bold" : n"Regular";
    switch NCS_Font(text) {
      case 1: family = "base\\gameplay\\gui\\fonts\\arial\\arial.inkfontfamily"; style = plain; break;
      case 2: family = "base\\gameplay\\gui\\fonts\\foreign\\korean\\kbiz_go\\kbiz_go.inkfontfamily"; break;
      case 3: family = "base\\gameplay\\gui\\fonts\\foreign\\chinese\\jing_xi_heig\\jing_xi_heig.inkfontfamily"; style = n"Regular"; break;
      case 4: family = "base\\gameplay\\gui\\fonts\\foreign\\chinese_traditional\\jing_xi_heig_b5\\jing_xi_heig_b5.inkfontfamily"; style = Equals(style, n"Bold") ? n"Bold" : n"Medium"; break;
      case 5: family = "base\\gameplay\\gui\\fonts\\foreign\\thai\\printable4u\\printable4u.inkfontfamily"; style = plain; break;
    }
    t.SetFontFamily(family); t.SetFontStyle(style); t.SetText(text);
  }
  public static func Box(to: wref<inkCompoundWidget>, name: CName, w: Float, h: Float, color: CName) -> ref<inkRectangle> {
    let r = new inkRectangle(); r.SetName(name); r.SetSize(new Vector2(w, h));
    r.SetStyle(r"base\\gameplay\\gui\\common\\main_colors.inkstyle"); r.BindProperty(n"tintColor", color); r.Reparent(to); return r;
  }
  public static func Part(to: wref<inkCompoundWidget>, name: CName, part: CName, w: Float, h: Float) -> ref<inkImage> {
    let i = new inkImage(); i.SetName(name); i.SetAtlasResource(r"base\\gameplay\\gui\\cybertube\\icons.inkatlas"); i.SetTexturePart(part); i.SetSize(new Vector2(w, h)); i.Reparent(to); return i;
  }
  // a box with round corners, sizes in the set's own units; the corners come ready-made in a few sizes and never stretch
  public static func Round(to: wref<inkCompoundWidget>, name: CName, w: Float, h: Float, r: Float) -> ref<inkImage> {
    let sizes = [3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 18, 20, 24, 30, 36, 44]; let use = 3; let most = MinF(r, MinF(w, h) / 2.0);
    for s in sizes { if Cast<Float>(s) <= most + 0.01 { use = s; } }
    let i = NCSInk.Part(to, name, StringToName("round" + IntToString(use)), w, h); i.SetNineSliceScale(true); return i;
  }
  public static func Dark() -> HDRColor = new HDRColor(0.006, 0.006, 0.008, 1.0)
  public static func White() -> HDRColor = new HDRColor(1.0, 1.0, 1.0, 1.0)
  // hue 0..360, strength 0..1, always bright
  public static func Hue(h: Float, s: Float) -> HDRColor = new HDRColor(NCSInk.Part(h, 0.0, s), NCSInk.Part(h, 240.0, s), NCSInk.Part(h, 120.0, s), 1.0)
  private static func Part(h: Float, o: Float, s: Float) -> Float { let q = h + o; if q >= 360.0 { q -= 360.0; } let v = 1.0 - s + s * ClampF(AbsF(q / 60.0 - 3.0) - 1.0, 0.0, 1.0); return PowF(v, 2.2); }      // the TV's own light is not gamma coded
  public static func Red() -> HDRColor = new HDRColor(1.0, 0.09, 0.09, 1.0)
  public static func Fade(w: wref<inkWidget>, from: Float, to: Float, time: Float) -> Void {
    let a = new inkAnimTransparency(); a.SetStartTransparency(from); a.SetEndTransparency(to); a.SetDuration(time);
    let d = new inkAnimDef(); d.AddInterpolator(a); w.PlayAnimation(d);
  }
}

// The standby card, only while there is no picture. A video has the whole screen to itself: its controls come up when V points at it.
public class CyberTubeScreen extends IScriptable {
  public let m_tv: wref<TV>;
  public let m_web: Bool; private let m_dev: wref<GameObject>; private let m_wide: Float;      // a page on a computer instead of a TV, and that computer; width of the picture by its height
  private let m_on: Bool; private let m_px: Float; private let m_py: Float;                    // the computer's pointer on the page, 0..1
  private let m_root: ref<inkCanvas>;
  private let m_in: wref<inkCompoundWidget>;
  private let m_card: ref<inkCanvas>;
  public let m_touch: ref<CyberTubeTouch>;
  private let m_facing: Int32; private let m_fit: ref<CyberTubeFit>;
  private let m_glass: Vector4;      // left, right, bottom, top edge of the picture, in metres from the set's middle
  private let m_page: ref<inkVideo>; private let m_video: wref<inkWidget>; private let m_gap: inkMargin;
  private let m_line: ref<inkText>;
  private let m_hint: ref<inkText>;
  private let m_said: ref<inkText>; private let m_sys: wref<CyberTubeSystem>; private let m_plate: Bool;
  private let m_state: Int32;
  private let m_blank: Bool = true;  // no picture to show
  private let m_k: Float;            // the set's units per sheet unit
  private let m_have: Vector2;       // the set's canvas
  private let m_w: Float;            // our sheet
  private let m_h: Float;

  // Every set has its own canvas size (800x450, 1920x1080, tall ones). Sizes below are for a sheet 1500 wide (1100 on tall sets)
  // and are turned into the set's own units one by one: scaling the finished sheet would cut its edges off.
  private func S(v: Float) -> Float = v * this.m_k
  private func Text(to: wref<inkCompoundWidget>, name: CName, size: Float, style: CName, color: CName) -> ref<inkText> = NCSInk.Text(to, name, Max(RoundMath(this.S(size)), 8), style, color)
  private func Box(to: wref<inkCompoundWidget>, name: CName, x: Float, y: Float, w: Float, h: Float, color: CName) -> ref<inkRectangle> {
    let r = NCSInk.Box(to, name, this.S(w), MaxF(this.S(h), 1.0), color); r.SetMargin(new inkMargin(this.S(x), this.S(y), 0.0, 0.0)); return r;
  }
  private func Mark(to: ref<inkCanvas>, name: CName, dx: Float, dy: Float) -> ref<inkImage> {
    let i = NCSInk.Part(to, name, n"logo", this.S(820.0), this.S(224.0)); i.SetAnchorPoint(new Vector2(0.5, 0.5));
    i.SetMargin(new inkMargin(this.S(this.m_w / 2.0 + dx), this.S(this.m_h * 0.42 + dy), 0.0, 0.0)); return i;
  }
  private func Middle(t: ref<inkText>, y: Float) -> Void { t.SetAnchorPoint(new Vector2(0.5, 0.5)); t.SetMargin(new inkMargin(this.S(this.m_w / 2.0), this.S(this.m_h * y), 0.0, 0.0)); }
  public func Shape() -> Void { NCS_Shape(this.m_wide); }
  // the same player on a page of a computer's browser: the whole page is the screen, and the computer's own pointer touches it
  public func Build(sys: ref<CyberTubeSystem>, dev: wref<GameObject>, to: wref<inkCompoundWidget>, have: Vector2) -> Void {
    this.m_web = true; this.m_dev = dev; let v = new inkVideo(); v.SetName(n"picture"); v.SetSize(have); v.Reparent(to); v.SetVideoPath(CyberTubeInfo.Clip()); v.SetLoop(true); v.Play();
    this.m_page = v; this.Card(sys, to, have); this.m_wide = have.X / have.Y; this.Shape();
    this.m_touch = new CyberTubeTouch(); this.m_touch.Build(sys, this.m_root, this.m_k, this.m_w, this.m_h, true);
  }
  public func Pointer(on: Bool, x: Float, y: Float) -> Void { this.m_on = on && x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0; if this.m_on { this.m_px = x; this.m_py = y; } }
  public func At() -> String = (this.m_on ? "on " : "off ") + FloatToStringPrec(this.m_px, 3) + "," + FloatToStringPrec(this.m_py, 3)
  public func AimWeb() -> Void { this.Cover(); this.Said(); this.m_touch.Point(this.m_on, this.m_px, this.m_py); }
  // where the picture stands in the world; a browser without a computer of its own is wherever V is
  public func Place(ear: Vector4) -> Vector4 { if this.m_web { return IsDefined(this.m_dev) ? this.m_dev.GetWorldPosition() : ear; } return this.m_tv.GetWorldPosition(); }
  public func Alive() -> Bool { if this.m_web { return CyberTubeScreen.Seen(this.m_in); } return IsDefined(this.m_tv) && this.m_tv.IsAttached(); }
  // a page is on screen when every widget above it is shown, up to the window of the computer. One that was left or thrown away does not reach a window.
  public static func Seen(w: wref<inkWidget>) -> Bool {
    if !IsDefined(w) { return false; } let top = w; let up = 0;
    while IsDefined(w) && up < 60 { if !w.IsVisible() { return false; } top = w; w = w.GetParentWidget(); up += 1; }
    return top.IsA(n"inkVirtualWindow") || top.IsA(n"inkWindow");
  }
  // the page is open: this TV only mirrors its picture, without panes or captions of its own
  public func Mirror() -> Void { this.m_touch.Rests(); if this.m_plate { this.m_plate = false; this.m_said.SetText(""); } }
  private func Card(sys: ref<CyberTubeSystem>, to: wref<inkCompoundWidget>, have: Vector2) -> Void {
    this.m_in = to; this.m_sys = sys;
    this.m_have = have; this.m_k = have.X < have.Y ? have.X / 1100.0 : MinF(have.X / 1500.0, have.Y / 800.0); this.m_w = have.X / this.m_k; this.m_h = have.Y / this.m_k;
    let root = new inkCanvas(); root.SetName(n"ncs"); root.SetAnchor(inkEAnchor.TopLeft); root.SetSize(have); root.SetInteractive(false); root.Reparent(to); this.m_root = root;
    // standby card
    let card = new inkCanvas(); card.SetName(n"card"); card.SetSize(have); card.Reparent(root); this.m_card = card;
    // the word mark: a cyan edge under the yellow letters. The background behind it is painted into the picture, like the glass.
    let edge = this.Mark(card, n"logo", 5.0, 8.0); edge.SetTintColor(new HDRColor(0.03, 0.42, 0.62, 1.0));
    let mark = this.Mark(card, n"logo", 0.0, 0.0); mark.SetTintColor(new HDRColor(1.0, 0.82, 0.0, 1.0));
    this.m_line = this.Text(card, n"line", 38.0, n"Medium", n"MainColors.White"); this.Middle(this.m_line, 0.64);
    this.m_hint = this.Text(card, n"hint", 30.0, n"Regular", n"MainColors.White"); this.m_hint.SetOpacity(0.6); this.Middle(this.m_hint, 0.71);
    this.m_said = this.Text(root, n"said", 36.0, n"Medium", n"MainColors.White"); this.m_said.SetAnchorPoint(new Vector2(0.5, 1.0)); this.m_said.SetHorizontalAlignment(textHorizontalAlignment.Center);
  }
  public func Build(sys: ref<CyberTubeSystem>, tv: wref<TV>, to: wref<inkCompoundWidget>) -> Void {
    this.m_tv = tv; let have = to.GetSize(); if have.X < 50.0 || have.Y < 50.0 { have = new Vector2(1920.0, 1080.0); }
    this.Card(sys, to, have);
    this.m_fit = CyberTubeFit.Of(tv); this.m_glass = CyberTubeHome.Glass(tv.GetEntityID()); this.m_facing = CyberTubeHome.Facing(tv.GetEntityID()); let q = CyberTubeHome.Named(tv.GetEntityID()) ? this.m_glass : IsDefined(this.m_fit) ? this.m_fit.glass : new Vector4(0.0, have.X, 0.0, have.Y); if q.X == q.Y { q = new Vector4(0.0, have.X, 0.0, have.Y); } this.m_wide = (q.Y - q.X) / (q.W - q.Z); this.Shape();
    this.m_touch = new CyberTubeTouch(); this.m_touch.Build(sys, this.m_root, this.m_k, this.m_w, this.m_h, false);
    // the game leaves a gap around video files on some sets; ours goes to the edge, and the gap is put back afterwards
    this.m_video = to.GetWidget(n"main_display"); if IsDefined(this.m_video) { this.m_gap = this.m_video.GetMargin(); this.m_video.SetMargin(new inkMargin(0.0, 0.0, 0.0, 0.0)); }
  }
  public func IsIn(w: wref<inkCompoundWidget>) -> Bool { if !IsDefined(this.m_in) || this.m_in != w { return false; } let z = w.GetSize(); return z.X < 50.0 || z.Y < 50.0 || (z.X == this.m_have.X && z.Y == this.m_have.Y); }
  public func Clear() -> Void { this.m_touch.Hide(); NCS_Wave(-1.0); NCS_Card(false); NCS_Glass(31, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); if IsDefined(this.m_video) { this.m_video.SetMargin(this.m_gap); } if IsDefined(this.m_page) { this.m_page.Stop(); if IsDefined(this.m_in) { this.m_in.RemoveChild(this.m_page); } this.m_page = null; } if IsDefined(this.m_in) { this.m_in.RemoveChild(this.m_root); } }
  public func Show(on: Bool) -> Void { this.m_root.SetVisible(on); if on { this.m_state = -1; this.Update(); } }

  private func AimFit(eye: Vector4, look: Vector4, clear: Bool) -> Void {
    this.Cover(); this.Said(); let f = this.m_fit; if !IsDefined(f) { this.m_touch.Point(false, 0.0, 0.0); return; }
    let to = eye - f.at; let away = Vector4.Dot(to, f.out) - f.deep; let fall = Vector4.Dot(look, f.out); let g = f.glass;
    if !clear || away < 0.2 || away > 14.0 || fall > -0.05 { this.m_touch.Point(false, 0.0, 0.0); return; }
    let hit = to + look * (away / -fall);
    let x = (Vector4.Dot(hit, f.side) - g.X) / (g.Y - g.X); let y = (g.W - Vector4.Dot(hit, f.up)) / (g.W - g.Z);
    this.m_touch.Point(x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0, x, y);
  }
  // where V looks on the glass
  public func Aim(eye: Vector4, look: Vector4, clear: Bool) -> Void {
    if !CyberTubeHome.Named(this.m_tv.GetEntityID()) { this.AimFit(eye, look, clear); return; }
    this.Cover(); this.Said(); let to = eye - this.m_tv.GetWorldPosition(); let shelf = this.m_facing == 1; let turn = this.m_facing == 0 ? 1.0 : -1.0;
    let n = shelf ? this.m_tv.GetWorldForward() : this.m_tv.GetWorldRight() * turn; let side = shelf ? this.m_tv.GetWorldRight() * -1.0 : this.m_tv.GetWorldForward() * turn; let up = this.m_tv.GetWorldUp();
    let away = Vector4.Dot(to, n) + (shelf ? 0.045 : 0.0); let fall = Vector4.Dot(look, n); let g = this.m_glass;
    if !clear || g.X == g.Y || away < 0.2 || away > 14.0 || fall > -0.05 { this.m_touch.Point(false, 0.0, 0.0); return; }
    let hit = to + look * (away / -fall);
    let x = (Vector4.Dot(hit, side) - g.X) / (g.Y - g.X); let y = (g.W - Vector4.Dot(hit, up)) / (g.W - g.Z);
    this.m_touch.Point(x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0, x, y);
  }

  // captions: on a small pane of their own, above the controls while those are up
  private func Said() -> Void {
    let t = this.m_sys.Words() && !this.m_blank && !this.m_touch.IsSearch() ? NCS_Caption() : ""; let on = StrLen(t) > 0;
    if !on { if this.m_plate { this.m_plate = false; this.m_said.SetText(""); NCS_Glass(31, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0); } return; }
    NCSInk.Say(this.m_said, t, n"Medium");
    this.m_plate = true; let low = this.m_h - (this.m_touch.IsUp() ? 132.0 : 48.0); this.m_said.SetMargin(new inkMargin(this.S(this.m_w / 2.0), this.S(low), 0.0, 0.0));
    let z = this.m_said.GetDesiredSize(); let w = z.X / this.m_k + 52.0; let h = z.Y / this.m_k + 20.0;
    NCS_Glass(31, 0.5 - w / this.m_w / 2.0, (low + 10.0 - h) / this.m_h, w / this.m_w, h / this.m_h, 22.0 / this.m_h, 0.0);
  }
  // the card with the word mark; at the end of a video it makes room while the controls are up, their buttons would lie on it
  private func Cover() -> Void {
    NCS_Card(this.m_blank); let on = this.m_blank && !this.m_touch.IsPage() && !(NCS_State() == 4 && this.m_touch.IsUp()); if Equals(this.m_card.IsVisible(), on) { return; }
    this.m_card.SetVisible(on); if on { NCSInk.Fade(this.m_card, 0.0, 1.0, 0.3); }
  }
  // the loading bars: under the word mark, in the middle of a video that ran dry, or where the search results will be
  private func Wave() -> Void {
    let st = NCS_State(); let y = -1.0;
    if this.m_touch.IsSearch() { if NCS_Finding() == 1 { y = 0.5; } }
    else { if this.m_blank && (st == 1 || st == 6) { y = 0.64; } else { if st == 6 && !this.m_touch.IsUp() { y = 0.5; } } }
    NCS_Wave(y);
  }
  public func Update() -> Void {
    let st = NCS_State(); let pos = NCS_Position();
    let fresh = st != this.m_state;
    if fresh {
      this.m_state = st;
      let picture = st == 2 || st == 3 || (st == 6 && pos > 0.5);
      this.m_blank = !picture; this.m_touch.m_wait = !picture && (st == 2 || st == 6); this.Cover();
      this.m_hint.SetText(st == 0 || st >= 4 && st != 6 ? "Click the screen to search" : "");
    }
    if this.m_web || !IsDefined(this.m_sys.Web()) { this.Wave(); }
    if this.m_card.IsVisible() {
      switch st {
        case 1: case 6: this.m_line.SetText(""); NCSInk.Say(this.m_hint, NCS_Cut(NCS_Title(), 60), n"Regular"); break;      // the bars say it; the title once it is known
        case 4: this.m_line.SetText("That was the end"); break;
        case 5: this.m_line.SetText(NCS_Got(4) > 0 ? this.m_sys.SignLine() : NCS_Detail()); if NCS_Got(4) > 0 { NCSInk.Say(this.m_hint, this.m_sys.SignHint(), n"Regular"); }
          else { if StrFindFirst(NCS_Detail(), ".exe is missing") >= 0 { NCSInk.Say(this.m_hint, "Put it in red4ext/plugins/CyberTube/tools, then pick a video again.", n"Regular"); } } break;
        default: this.m_line.SetText("Nothing on right now");
      }
    }
  }
}

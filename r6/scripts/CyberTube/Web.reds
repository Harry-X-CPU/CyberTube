module CyberTube
@if(ModuleExists("BrowserExtension.Classes"))
import BrowserExtension.Classes.*
@if(ModuleExists("BrowserExtension.DataStructures"))
import BrowserExtension.DataStructures.*

// CyberTube as a NET site, for players who have Browser Extension. It is the TV's player on a page: only the page area is ours, the
// browser's own bar, back and home stay as they are. Without Browser Extension none of this is compiled and only the TVs have CyberTube.
@if(ModuleExists("BrowserExtension.Classes"))
public class CyberTubeSiteTick extends DelayCallback {
  public let site: wref<CyberTubeSite>; public let serial: Int32;
  public func Call() -> Void { if IsDefined(this.site) { this.site.Look(this.serial); } }
}

@if(ModuleExists("BrowserExtension.Classes"))
public class CyberTubeSite extends BrowserEventsListener {
  private let m_root: ref<inkCanvas>; private let m_probe: ref<inkScrollArea>; private let m_hit: ref<inkRectangle>;
  private let m_screen: ref<CyberTubeScreen>; private let m_have: Vector2; private let m_serial: Int32; private let m_heard: Bool; private let m_lost: Bool; private let m_used: Bool;

  public func Init(logic: ref<BrowserGameController>) {
    super.Init(logic);
    this.m_siteData.address = "NETdir://cybertube.nc"; this.m_siteData.shortName = "CyberTube";
    this.m_siteData.iconAtlasPath = r"base\\gameplay\\gui\\cybertube\\site.inkatlas"; this.m_siteData.iconTexturePart = n"icon";
  }
  public func Uninit() { this.Shut(); this.m_serial += 1; this.m_root = null; super.Uninit(); }
  public func Is(logic: wref<BrowserGameController>) -> Bool = this.m_deviceLogicController == logic

  private func Sys() -> ref<CyberTubeSystem> = CyberTubeSystem.Get(GetGameInstance())
  private func Again() -> Void {
    let t = new CyberTubeSiteTick(); t.site = this; t.serial = this.m_serial;
    GameInstance.GetDelaySystem(GetGameInstance()).DelayCallback(t, 0.1, false);
  }
  public func GetWebPage(address: String) -> ref<inkCompoundWidget> {
    this.Shut(); this.m_serial += 1; this.m_lost = false; this.m_used = false;
    let root = new inkCanvas(); root.SetName(n"cybertube"); root.SetAnchor(inkEAnchor.Fill); this.m_root = root; this.m_hit = null;
    let black = new inkRectangle(); black.SetAnchor(inkEAnchor.Fill); black.SetTintColor(NCSInk.Dark()); black.Reparent(root);
    // tells how much room this computer gives the page
    let probe = new inkScrollArea(); probe.SetAnchor(inkEAnchor.Fill); let speck = new inkRectangle(); speck.SetSize(new Vector2(1.0, 1.0)); speck.SetOpacity(0.001); speck.Reparent(probe); probe.Reparent(root); this.m_probe = probe;
    this.Again(); return root;
  }
  // V got up from the computer. Computer Anywhere and the like have no computer to get up from.
  private func Left() -> Bool {
    let d = this.m_deviceObject as InteractiveDevice; if !IsDefined(d) { return false; }
    let now = d.GetDevicePS().IsAdvancedInteractionModeOn(); if now { this.m_used = true; } return this.m_used && !now;
  }
  public func Chain() -> String { let t = IsDefined(this.m_screen) ? "OPEN " : "shut "; let w: wref<inkWidget> = this.m_root; while IsDefined(w) { t += NameToString(w.GetClassName()) + ":" + NameToString(w.GetName()) + (w.IsVisible() ? "" : "(hidden)") + " < "; w = w.GetParentWidget(); } return t; }
  public func Look(serial: Int32) -> Void {
    if serial != this.m_serial || !IsDefined(this.m_root) { return; }
    if !IsDefined(this.m_root.GetParentWidget()) { this.Shut(); this.m_root = null; return; }      // V went on to another page
    this.Again(); let z = this.m_probe.GetViewportSize();
    let left = CyberTubeSiteRules.Locks() && this.Left();
    if left || !CyberTubeScreen.Seen(this.m_root) || z.X < 100.0 || z.Y < 100.0 { this.Shut(); return; }
    if IsDefined(this.m_screen) && (AbsF(z.X - this.m_have.X) > 2.0 || AbsF(z.Y - this.m_have.Y) > 2.0) { this.Shut(); }
    if IsDefined(this.m_screen) && this.Sys().Web() != this.m_screen { this.Shut(); this.m_lost = true; }
    if !IsDefined(this.m_hit) {
      let hit = new inkRectangle(); hit.SetName(n"hit"); hit.SetOpacity(0.001); hit.SetInteractive(true); hit.Reparent(this.m_root); this.m_hit = hit;
      hit.RegisterToCallback(n"OnPress", this, n"OnDown"); hit.RegisterToCallback(n"OnRelease", this, n"OnUp"); hit.RegisterToCallback(n"OnHoverOver", this, n"OnIn"); hit.RegisterToCallback(n"OnHoverOut", this, n"OnOut");
    }
    if IsDefined(this.m_screen) || !NCS_Ready() { return; }
    if this.m_lost && IsDefined(this.Sys().Web()) { return; }      // a page on another computer took over; touching this one takes it back
    this.m_lost = false; this.m_have = z; this.m_screen = this.Sys().WebOpen(this.m_deviceObject, this.m_root, z);
    this.m_hit.SetSize(z); this.m_root.ReorderChild(this.m_hit, this.m_root.GetNumChildren() - 1);
    if IsDefined(this.m_deviceLogicController) { this.m_heard = true; this.m_deviceLogicController.RegisterToGlobalInputCallback(n"OnPostOnRelative", this, n"OnMove"); }
  }
  private func Shut() -> Void {
    if !IsDefined(this.m_screen) { return; }
    let s = this.m_screen; this.m_screen = null; let sys = this.Sys(); if IsDefined(sys) { sys.WebShut(s); }
    if this.m_heard && IsDefined(this.m_deviceLogicController) { this.m_deviceLogicController.UnregisterFromGlobalInputCallback(n"OnPostOnRelative", this, n"OnMove"); } this.m_heard = false;
  }

  // ---- the computer's pointer
  private func At(e: ref<inkPointerEvent>, on: Bool) -> Void {
    if !IsDefined(this.m_screen) || !IsDefined(this.m_hit) { return; }
    let p = WidgetUtils.GlobalToLocal(this.m_hit, e.GetWindowSpacePosition());      // the computer has a window of its own: screen positions are off
    this.m_screen.Pointer(on, p.X / this.m_have.X, p.Y / this.m_have.Y);
  }
  protected cb func OnMove(e: ref<inkPointerEvent>) -> Bool { this.At(e, true); return false; }
  protected cb func OnIn(e: ref<inkPointerEvent>) -> Bool { this.m_lost = false; this.At(e, true); return false; }
  protected cb func OnOut(e: ref<inkPointerEvent>) -> Bool { if IsDefined(this.m_screen) { this.m_screen.Pointer(false, 0.0, 0.0); } return false; }
  protected cb func OnDown(e: ref<inkPointerEvent>) -> Bool {
    if !IsDefined(this.m_screen) || !e.IsAction(n"click") { return false; }
    this.At(e, true); this.m_screen.AimWeb(); this.m_screen.m_touch.Press(); return false;
  }
  protected cb func OnUp(e: ref<inkPointerEvent>) -> Bool { if IsDefined(this.m_screen) && e.IsAction(n"click") { this.m_screen.m_touch.Release(); } return false; }
}

@if(ModuleExists("BrowserExtension.Classes"))
@wrapMethod(BrowserGameController)
protected cb func OnInitialize() -> Bool {
  let r = wrappedMethod(); let sys = CyberTubeSystem.Get(GetGameInstance());
  if IsDefined(sys) && NCS_Ready() && IsDefined(this.GetOwnerEntity() as GameObject) { let s = new CyberTubeSite(); s.Init(this); sys.Keep(s); }
  return r;
}
@if(ModuleExists("BrowserExtension.Classes"))
@wrapMethod(BrowserGameController)
protected cb func OnUninitialize() -> Bool {
  let sys = CyberTubeSystem.Get(GetGameInstance());
  if IsDefined(sys) { for x in sys.Sites() { let s = x as CyberTubeSite; if IsDefined(s) && s.Is(this) { s.Uninit(); sys.Drop(s); } } }
  return wrappedMethod();
}

// Keystone (the personal PC system) lays its lock screen over the page when V gets up: a video would go on unseen underneath, so it stops.
// Without it the page stays in sight on the desk and goes on like a TV.
public abstract class CyberTubeSiteRules {
  @if(ModuleExists("Keystone"))
  public static func Locks() -> Bool = true
  @if(!ModuleExists("Keystone"))
  public static func Locks() -> Bool = false
}

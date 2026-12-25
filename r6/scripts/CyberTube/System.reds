module CyberTube

public abstract class CyberTubeInfo {
  public static func Channel() -> String = "CyberTube"
  public static func Clip() -> ResRef = r"base\\movies\\cybertube\\carrier.bk2"
  public static func IsOurs(const ch: script_ref<STvChannel>) -> Bool = Equals(Deref(ch).videoPath, CyberTubeInfo.Clip())
  public static func Clock(s: Float) -> String {
    let t = Max(RoundMath(s), 0); let h = t / 3600; let m = (t % 3600) / 60; let r = t % 60;
    let tail = (r < 10 ? "0" : "") + IntToString(r);
    return h > 0 ? IntToString(h) + ":" + (m < 10 ? "0" : "") + IntToString(m) + ":" + tail : IntToString(m) + ":" + tail;
  }
}

public class CyberTubeTick extends DelayCallback {
  public let sys: wref<CyberTubeSystem>;
  public func Call() -> Void { if IsDefined(this.sys) { this.sys.OnTick(); } }
}

// Knows which TVs are on the channel, places the sound in the room and keeps the history.
public class CyberTubeSystem extends ScriptableSystem {
  public let m_all: Bool;             // count every apartment as bought; only ever set by tests, never saved
  private persistent let m_volume: Int32 = 70;
  private persistent let m_quiet: Bool = false;      // the controls stay hidden over a video until the screen is clicked
  private persistent let m_quality: Int32 = 0;       // 0 = automatic
  private persistent let m_words: Bool = false;      // captions
  private persistent let m_colour: Int32 = 0;        // V's own colour: 0 = CyberTube's red on clear glass, else 1 + hue * 101 + strength in percent
  private let m_last: String;
  private let m_none: Int32; private let m_far: Int32; private let m_went: Bool; private let m_at: Vector4;      // m_went: stopped by another channel, not by V leaving; m_at: where the TV stands
  private let m_waits: Bool;         // sent to the browser to sign in, not tried again yet
  private let m_nofox: Bool;         // Firefox was asked for and is not on this PC
  private persistent let m_signed: Int32 = 0;        // the browser V's player signs in to YouTube with, 0 = none
  private persistent let m_asked: Int32 = 0;         // the browser Mod Settings named at that moment
  private let m_screens: array<ref<CyberTubeScreen>>;
  private let m_ticking: Bool;
  private let m_n: Int32;
  private let m_away: Bool;          // no TV in reach: paused by us, not by V
  private let m_main: wref<CyberTubeScreen>; private let m_since: Int32;   // the screen the picture is shaped for, and for how long
  private let m_live: Bool;           // some screen shows CyberTube
  private let m_open: Float = 1.0;   // 1 = nothing between V and the TV
  private let m_mix: Float = 1.0;    // the game's own volume settings
  private let m_settings: ref<CyberTubeSettings>;
  private let m_before: Int32;       // volume before mute
  private let m_framing: Bool;
  private let m_keyed: Bool;

  private let m_sets: array<wref<TV>>;   // every TV that has shown a channel
  private let m_couch: ref<CyberTubeCouch>;
  private let m_lastCopied: String;

  public static func Get(gi: GameInstance) -> ref<CyberTubeSystem> =
    GameInstance.GetScriptableSystemsContainer(gi).Get(n"CyberTube.CyberTubeSystem") as CyberTubeSystem

  private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if this.m_volume < 0 || this.m_volume > 100 { this.m_volume = 70; }
    NCS_SetQuality(this.m_quality); NCS_SetCaptions(this.m_words); this.SetColour(this.m_colour);
    if IsDefined(this.m_couch) { this.m_couch.Forget(); }
    if !IsDefined(this.m_settings) { this.m_settings = new CyberTubeSettings(); this.m_settings.Listen(); }
    if !this.m_keyed { this.m_keyed = true; GameInstance.GetCallbackSystem().RegisterCallback(n"Input/Key", this, n"OnKey"); }
  }

  public func Couch() -> ref<CyberTubeCouch> {
    if !IsDefined(this.m_couch) { this.m_couch = new CyberTubeCouch(); this.m_couch.Init(this); }
    return this.m_couch;
  }
  // The game loads TVs and stashes on several threads at once. Every list they can reach is only touched while this is held: two of them
  // writing to one list damages the game's memory, and it crashes a few seconds later somewhere else.
  private let m_lock: RWLock;
  // the browser extension only remembers its sites weakly: they live here, not in a field on the game's own browser
  private let m_sites: array<ref<IScriptable>>;
  public func Keep(site: ref<IScriptable>) -> Void { RWLock.Acquire(this.m_lock); ArrayPush(this.m_sites, site); RWLock.Release(this.m_lock); }
  public func Sites() -> array<ref<IScriptable>> { RWLock.AcquireShared(this.m_lock); let all = this.m_sites; RWLock.ReleaseShared(this.m_lock); return all; }
  public func Drop(site: ref<IScriptable>) -> Void { RWLock.Acquire(this.m_lock); ArrayRemove(this.m_sites, site); RWLock.Release(this.m_lock); }
  public func Seen(tv: ref<TV>) -> Void {
    RWLock.Acquire(this.m_lock);
    let i = ArraySize(this.m_sets) - 1; let have = false;
    while i >= 0 {
      if !IsDefined(this.m_sets[i]) { ArrayErase(this.m_sets, i); } else { if this.m_sets[i] == tv { have = true; } }
      i -= 1;
    }
    if !have { ArrayPush(this.m_sets, tv); }
    RWLock.Release(this.m_lock);
  }
  public func Sets() -> array<wref<TV>> { RWLock.AcquireShared(this.m_lock); let all = this.m_sets; RWLock.ReleaseShared(this.m_lock); return all; }

  // ---- homes that came with a mod: a TV the game itself does not have, in the same place as one of V's stashes
  private let m_new: array<wref<TV>>; private let m_stashes: array<wref<Stash>>; private let m_mine: array<EntityID>; private let m_looking: Bool;
  public func Modded(id: EntityID) -> Bool { RWLock.AcquireShared(this.m_lock); let yes = ArrayContains(this.m_mine, id); RWLock.ReleaseShared(this.m_lock); return yes; }
  public func Placed(tv: ref<TV>) -> Void {
    let id = tv.GetEntityID(); if CyberTubeHome.Named(id) || this.Modded(id) || !NCS_Ready() { return; }
    RWLock.Acquire(this.m_lock); ArrayPush(this.m_new, tv); let ask = !this.m_looking; this.m_looking = true; RWLock.Release(this.m_lock);
    if ask { this.Later(); }
  }
  public func Placed(stash: ref<Stash>) -> Void {
    RWLock.Acquire(this.m_lock); ArrayPush(this.m_stashes, stash); let ask = !this.m_looking; this.m_looking = true; RWLock.Release(this.m_lock);
    if ask { this.Later(); }
  }
  private func Later() -> Void { let c = new CyberTubeLook(); c.sys = this; GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(c, 1.0, false); }
  public func Look() -> Void {
    RWLock.Acquire(this.m_lock); this.m_looking = false;
    let i = ArraySize(this.m_stashes) - 1; while i >= 0 { if !IsDefined(this.m_stashes[i]) { ArrayErase(this.m_stashes, i); } i -= 1; }
    i = ArraySize(this.m_new) - 1; while i >= 0 { if !IsDefined(this.m_new[i]) { ArrayErase(this.m_new, i); } i -= 1; }
    let wait = this.m_new; let near = this.m_stashes; RWLock.Release(this.m_lock);
    for tv in wait {
      if IsDefined(tv) {
        let city = NCS_City(tv.GetEntityID());
        if tv.GetDevicePS().NCS_Left() || (!city && this.Home(tv, near)) { this.Adopt(tv); } else { if city { RWLock.Acquire(this.m_lock); ArrayRemove(this.m_new, tv); RWLock.Release(this.m_lock); } }
      }
    }
  }
  // V can control this TV, so CyberTube is on it. Called as well the moment the game offers V a channel menu for any TV, wherever it is.
  public func Adopt(tv: ref<TV>) -> Void {
    if !IsDefined(tv) || !NCS_Ready() || CyberTubeHome.IsTV(tv.GetEntityID()) { return; }
    RWLock.Acquire(this.m_lock); ArrayPush(this.m_mine, tv.GetEntityID()); ArrayRemove(this.m_new, tv); RWLock.Release(this.m_lock);
    let ps = tv.GetDevicePS(); ps.NCS_Give(); this.Seen(tv); FTLog("[CyberTube] a TV V can control: " + EntityID.ToDebugString(tv.GetEntityID()));
    if ps.IsON() && ps.NCS_Tuned() { tv.NCS_Tune(); }      // left on CyberTube last time: the game could not know that channel yet
  }
  private func Home(tv: ref<TV>, near: array<wref<Stash>>) -> Bool {
    let p = tv.GetWorldPosition();
    for s in near {
      if IsDefined(s) { let q = s.GetWorldPosition();
        // next to one of the game's own stashes the TV must have a menu of its own: the screens in the hallways there have none
        if Vector4.Distance2D(p, q) < 45.0 && AbsF(p.Z - q.Z) < 15.0 && (tv.GetDevicePS().IsInteractive() || !CyberTubeHome.Near(q)) { return true; }
      }
    }
    return false;
  }
  // the TV the couch menu is about: switched on, close by, the one V faces most
  public func CouchTV() -> wref<TV> {
    let gi = this.GetGameInstance(); let xf: Transform; GameInstance.GetCameraSystem(gi).GetActiveCameraWorldTransform(xf);
    let eye = Transform.GetPosition(xf); let look = GameInstance.GetCameraSystem(gi).GetActiveCameraForward();
    let best: wref<TV>; let top = -2.0; let any: wref<TV>; let near = 14.0;
    for tv in this.Sets() {
      if IsDefined(tv) && tv.IsAttached() && tv.GetDevicePS().IsON() {
        let far = Vector4.Distance(eye, tv.GetWorldPosition());
        if far < 14.0 && CyberTubeHome.Owned(gi, tv.GetEntityID()) {
          let f = Vector4.Dot(Vector4.Normalize(tv.GetWorldPosition() - eye), look);
          if f > top { top = f; best = tv; }
        }
        if far < near && !CyberTubeHome.Named(tv.GetEntityID()) { near = far; any = tv; }
      }
    }
    if !IsDefined(best) && IsDefined(any) { this.Adopt(any); best = any; }      // the menu itself proves that V controls a TV here
    return best;
  }
  // YouTube picked in a TV's menu. A link that was just copied plays at once; otherwise the TV's controls come up, ready to search when nothing is on.
  public func Choose(tv: ref<TV>) -> Void {
    let was = tv.GetDevicePS().NCS_Tuned(); let link = this.Fresh();
    if !was { tv.NCS_Tune(); }
    if StrLen(link) > 0 { this.m_lastCopied = link; this.Play(link); return; }
    if (was || NCS_State() == 0) && IsDefined(this.Touch(tv)) { this.Touch(tv).Call(); }
  }
  // a copied link that has not been played from the clipboard yet
  public func Fresh() -> String { let l = NCS_Copied(); return Equals(l, this.m_lastCopied) ? "" : l; }
  public func Line(tv: ref<TV>) -> String = StrLen(this.Fresh()) > 0 ? "Play copied link" : tv.GetDevicePS().NCS_Tuned() ? "CyberTube controls" : "CyberTube"
  public func OnDetach() -> Void { NCS_Stop(); if this.m_keyed { this.m_keyed = false; GameInstance.GetCallbackSystem().UnregisterCallback(n"Input/Key", this); } }

  public func Screen(tv: ref<TV>, root: wref<inkCompoundWidget>) -> ref<CyberTubeScreen> {
    for s in this.m_screens { if s.m_tv == tv && s.IsIn(root) { return s; } }
    this.Remove(tv); this.SwitchedOn();
    let s = new CyberTubeScreen(); s.Build(this, tv, root); ArrayPush(this.m_screens, s);
    if this.m_went && Vector4.Distance(GetPlayer(this.GetGameInstance()).GetWorldPosition(), tv.GetWorldPosition()) < 14.0 { NCS_Pause(false); }      // back from another channel: goes on. Coming home it waits for V.
    this.m_went = false; if !this.m_ticking { this.m_ticking = true; this.Again(); }
    if !this.m_framing { this.m_framing = true; this.NextFrame(); }
    return s;
  }
  public func Remove(tv: wref<TV>) -> Void {
    this.Couch().Aside(false);
    let i = ArraySize(this.m_screens) - 1;
    while i >= 0 { if this.m_screens[i].m_tv == tv { this.m_screens[i].Clear(); ArrayErase(this.m_screens, i); } i -= 1; }
  }

  // One picture is shared by every screen, so only one of them may paint controls into it: the page, else the TV V points at, else the first
  public func Leads(t: ref<CyberTubeTouch>) -> Bool {
    let w = this.Web(); if IsDefined(w) { return w.m_touch == t; }
    for s in this.m_screens { if s.m_touch.IsAimed() { return s.m_touch == t; } }
    return ArraySize(this.m_screens) > 0 && this.m_screens[0].m_touch == t;
  }
  // ---- the player as a page on a computer
  public func Web() -> ref<CyberTubeScreen> { for s in this.m_screens { if s.m_web { return s; } } return null; }
  public func WebOpen(dev: wref<GameObject>, to: wref<inkCompoundWidget>, have: Vector2) -> ref<CyberTubeScreen> {
    if IsDefined(this.Web()) { this.WebShut(this.Web()); }      // one page at a time: there is one picture
    this.SwitchedOn(); let s = new CyberTubeScreen(); s.Build(this, dev, to, have); ArrayPush(this.m_screens, s); s.Show(true);
    this.m_went = false; if !this.m_ticking { this.m_ticking = true; this.Again(); }
    if !this.m_framing { this.m_framing = true; this.NextFrame(); }
    return s;
  }
  // the page was closed or is out of sight: nothing is downloaded any more, unless a TV in the room shows the same video. The place is kept.
  public func WebShut(s: ref<CyberTubeScreen>) -> Void {
    if !ArrayContains(this.m_screens, s) { return; }
    s.Clear(); ArrayRemove(this.m_screens, s); if ArraySize(this.m_screens) > 0 { this.m_screens[0].Shape(); return; }
    let st = NCS_State(); if st == 1 || st == 2 || st == 3 || st == 6 { NCS_Rest(); } else { NCS_FindEnd(); }
    this.m_away = true; this.m_went = false;
  }

  // a TV was switched off: the video ends with it, unless another TV in the room is still showing it
  public func Off(tv: wref<TV>) -> Void {
    let was = IsDefined(this.Touch(tv)); this.Remove(tv);
    if was && ArraySize(this.m_screens) == 0 { NCS_Stop(); }
  }

  private func Again() -> Void {
    let t = new CyberTubeTick(); t.sys = this;
    GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(t, 0.05, false);
  }

  public func OnTick() -> Void {
    let gi = this.GetGameInstance();
    let xf: Transform; GameInstance.GetCameraSystem(gi).GetActiveCameraWorldTransform(xf);
    let ear = Transform.GetPosition(xf);
    let right = GameInstance.GetCameraSystem(gi).GetActiveCameraRight();
    let at: Vector4; let any = false; let main: ref<CyberTubeScreen>; let near = 9999.0; let i = ArraySize(this.m_screens) - 1;
    while i >= 0 {
      let s = this.m_screens[i];
      if !s.Alive() { if s.m_web { this.WebShut(s); } else { s.Clear(); ArrayErase(this.m_screens, i); } }
      else { let p = s.Place(ear); let d = Vector4.Distance(ear, p); if d < near { near = d; at = p; any = true; main = s; } }
      i -= 1;
    }
    // the picture takes the shape of the screen V uses: the page, the TV pointed at, else the nearest. A second of patience, since it is drawn again
    if IsDefined(this.Web()) { main = this.Web(); } else { for s in this.m_screens { if s.m_touch.IsAimed() { main = s; } } }
    if main != this.m_main { this.m_main = main; this.m_since = 0; } else { this.m_since += 1; if this.m_since % 20 == 0 && IsDefined(main) && near < 18.0 { main.Shape(); } }
    // V left the room or went to another channel: everything stops, so that nothing is downloaded that nobody watches
    if near < 18.0 { this.m_far = 0; } else { this.m_far += 1; }
    if any { this.m_at = at; }
    if ArraySize(this.m_screens) > 0 { this.m_none = 0; } else { this.m_none += 1; }
    let away = near > 30.0 && (this.m_none == 0 || this.m_none > 6) || this.m_far > 300;      // a third of a second without any screen: the TV changes over
    if away && !this.m_away { let st = NCS_State(); if st == 1 || st == 2 || st == 3 || st == 6 { this.m_went = st != 3 && Vector4.Distance(ear, this.m_at) < 14.0; NCS_Rest(); } else { NCS_FindEnd(); } this.m_away = true; }      // a running search and its pictures end too
    if near < 18.0 { this.m_away = false; }
    if this.m_none > 6 { this.m_live = false; }
    if this.m_n % 20 == 0 && IsDefined(this.m_settings) { this.m_settings.Prefs(); }
    if this.m_n % 20 == 0 { this.m_mix = this.Setting(n"MasterVolume") * this.Setting(n"SfxVolume"); }
    if any {
      if this.m_n % 5 == 0 { this.m_open = this.Blocked(gi, ear, at, near) ? 0.0 : 1.0; }
      let gain = near < 2.0 ? 1.0 : 2.0 / near;
      gain *= ClampF((30.0 - near) / 12.0, 0.0, 1.0) * this.m_mix * Cast<Float>(this.m_volume) / 100.0 * (this.m_open > 0.5 ? 1.0 : 0.35);
      let dir = Vector4.Normalize2D(at - ear);
      let pan = Vector4.Dot(dir, right) * ClampF((near - 0.5) / 2.0, 0.0, 0.7);   // close to the TV the sound fills both ears
      NCS_Spatial(gain * SqrtF(ClampF(1.0 - pan, 0.0, 1.0)), gain * SqrtF(ClampF(1.0 + pan, 0.0, 1.0)), this.m_open > 0.5 ? 1.0 : 0.09);
    } else { NCS_Spatial(0.0, 0.0, 1.0); }
    if this.m_n % 5 == 0 {
      for s in this.m_screens { s.Update(); }
    }
    this.m_n += 1;
    if ArraySize(this.m_screens) == 0 && this.m_away && this.m_none > 6 { this.m_ticking = false; return; }
    this.Again();
  }

  private func Setting(name: CName) -> Float {
    let v = GameInstance.GetSettingsSystem(this.GetGameInstance()).GetVar(n"/audio/volume", name) as ConfigVarInt;
    return IsDefined(v) ? Cast<Float>(v.GetValue()) / 100.0 : 1.0;
  }
  private func Blocked(gi: GameInstance, a: Vector4, b: Vector4, dist: Float) -> Bool {
    if dist < 2.0 { return false; }
    let hit: TraceResult;
    if !GameInstance.GetSpatialQueriesSystem(gi).SyncRaycastByCollisionGroup(a, b, n"Static", hit, true, false) { return false; }
    return Vector4.Distance(a, Cast<Vector4>(hit.position)) < dist - 1.0;            // the TV and the wall it hangs on do not count
  }

  public func Play(q: String) -> Void {
    if StrLen(q) == 0 { return; }
    this.m_last = q; this.m_away = false; this.m_waits = false; this.Follow(); if IsDefined(this.m_settings) { this.m_settings.Prefs(); }
    NCS_SignIn(this.Signed());
    let v = GetPlayer(this.GetGameInstance()); if IsDefined(v) { NCS_Pad(v.PlayerLastUsedPad()); }
    NCS_Open(q);
    this.m_none = 0; if !this.m_ticking { this.m_ticking = true; this.Again(); }      // no video ever runs without somebody looking after it
  }
  public func Retry() -> Void { this.Play(this.m_last); }
  // YouTube wants to know V's player is an adult: signing in happens in their own browser, which the TV sends them to
  public func Signed() -> Int32 { this.Follow(); return this.m_signed == 0 && IsDefined(this.m_settings) && this.m_settings.restricted ? this.m_settings.Browser() : this.m_signed; }
  // another browser chosen in Mod Settings after signing in counts at once
  private func Follow() -> Void {
    if this.m_signed == 0 || !IsDefined(this.m_settings) { return; }
    let b = this.m_settings.Browser(); if this.m_asked == 0 { this.m_asked = b; }
    if b != this.m_asked { this.m_asked = b; this.m_signed = b; }
  }
  public func CanSign() -> Bool = !(IsDefined(this.m_settings) && this.m_settings.restricted)       // switched on in Mod Settings: only that can switch it off
  // Edge and Chrome keep their sign-ins locked on Windows: the TV then offers Firefox, instead of opening the same browser again
  public func Refused() -> Bool = !this.m_waits && this.Signed() > 1 && Equals(NCS_Detail(), "Could not use the sign-in from this browser")
  public func UseFirefox() -> Void {
    if NCS_SignInPage(-1) != 1 { this.m_nofox = true; return; }
    this.m_nofox = false; this.m_asked = IsDefined(this.m_settings) ? this.m_settings.Browser() : 0; this.m_signed = 1; this.m_waits = true;
  }
  public func Waits() -> Bool = this.m_waits
  public func SignIn() -> Void { this.m_asked = IsDefined(this.m_settings) ? this.m_settings.Browser() : 0; this.m_signed = NCS_SignInPage(IsDefined(this.m_settings) ? this.m_settings.Browser() : 1); this.m_waits = this.m_signed > 0; }
  public func SignOut() -> Void { this.m_signed = 0; this.m_waits = false; }
  public static func Browser(i: Int32) -> String { switch i { case 1: return "Firefox"; case 2: return "Edge"; case 3: return "Chrome"; case 4: return "Brave"; case 5: return "Opera"; } return "Off"; }
  // what the TV says when YouTube refused: a line, and what to do about it
  public func SignLine() -> String {
    if this.m_waits { return "Sign in to YouTube in " + CyberTubeSystem.Browser(this.m_signed); }
    if this.Refused() { return CyberTubeSystem.Browser(this.Signed()) + " did not share its sign-in"; }
    return NCS_Got(4) == 2 && this.Signed() == 0 ? "Sign in to play this video" : NCS_Detail();
  }
  public func SignHint() -> String {
    if this.m_waits { return this.m_signed == 1 ? "It just opened. When you are signed in, come back and click Try again." : "Then come back and click Try again. If that fails, use Firefox: it shares its sign-in best."; }
    if this.Refused() { return this.m_nofox ? "Firefox is not installed on this PC. Install it, then click again." : "Windows keeps it locked inside that browser. Sign in with Firefox once and it plays."; }
    if NCS_Got(4) == 1 { return "It usually passes after a while. Signing in to YouTube often helps sooner."; }
    if this.Signed() == 0 { return "YouTube only shows it to adults. Sign in opens YouTube in your own browser."; }
    return this.Signed() == 1 ? "Check that Firefox is signed in to YouTube with an adult's account." : "This browser may keep its sign-in to itself. Firefox works best.";
  }
  public func Words() -> Bool = this.m_words
  public func SetWords(on: Bool) -> Void { this.m_words = on; NCS_SetCaptions(on); }
  public func SetQuality(h: Int32) -> Void { this.m_quality = h; NCS_SetQuality(h); }
  public func Quiet() -> Bool = this.m_quiet
  public func SetQuiet(on: Bool) -> Void { this.m_quiet = on; }
  private func SwitchedOn() -> Void { if !this.m_live { this.m_live = true; if IsDefined(this.m_settings) && this.m_settings.fixed { this.SetVolume(this.m_settings.volume); } } }      // CyberTube was just switched on
  public func Volume() -> Int32 = this.m_volume
  public func SetVolume(v: Int32) -> Void { this.m_volume = Clamp(v, 0, 100); }
  public func Toggle() -> Void {
    let st = NCS_State();
    if st == 4 { NCS_Seek(0.0); } else { this.m_away = false; NCS_Pause(st != 3); }
  }
  public func Skip(by: Float) -> Void { if !NCS_Live() && NCS_Duration() > 0.0 { NCS_Seek(MaxF(NCS_Position() + by, 0.0)); } }
  public func Screens() -> Int32 = ArraySize(this.m_screens)

  // ---- the touchscreen
  public func Colour() -> Int32 = this.m_colour
  public func SetColour(c: Int32) -> Void { if c < 0 || c > 36461 { c = 0; } this.m_colour = c; NCS_Tint(this.Hue(), this.Strength(), c > 0); }
  public func Hue() -> Float = this.m_colour > 0 ? Cast<Float>((this.m_colour - 1) / 101) : 0.0
  public func Strength() -> Float = this.m_colour > 0 ? Cast<Float>((this.m_colour - 1) % 101) / 100.0 : 0.0
  public func Mute() -> Void { if this.m_volume > 0 { this.m_before = this.m_volume; this.m_volume = 0; } else { this.m_volume = this.m_before > 0 ? this.m_before : 70; } }
  public func Touch(opt tv: wref<TV>) -> ref<CyberTubeTouch> { for s in this.m_screens { if !IsDefined(tv) || s.m_tv == tv { return s.m_touch; } } return null; }
  // the controls are up and V points at them: a click belongs to the TV, not to V's weapon
  public func Touching() -> Bool { for s in this.m_screens { if !s.m_web && s.m_touch.IsAimed() { return true; } } return false; }
  // V looks at the TV; with the controls hidden a click only brings them back
  public func Facing() -> Bool { for s in this.m_screens { if !s.m_web && s.m_touch.IsFaced() { return true; } } return false; }
  private func NextFrame() -> Void { let f = new CyberTubeFrame(); f.sys = this; GameInstance.GetDelaySystem(this.GetGameInstance()).DelayCallback(f, 0.01, false); }   // the "next frame" callback does not run again when asked for from inside itself
  public func OnFrame() -> Void {
    if ArraySize(this.m_screens) == 0 { this.m_framing = false; return; }
    let gi = this.GetGameInstance(); let xf: Transform; GameInstance.GetCameraSystem(gi).GetActiveCameraWorldTransform(xf);
    let eye = Transform.GetPosition(xf); let look = GameInstance.GetCameraSystem(gi).GetActiveCameraForward();
    let page = false; let web = IsDefined(this.Web());
    for s in this.m_screens { if s.m_web { s.AimWeb(); } else { if web { s.Mirror(); } } if !web && IsDefined(s.m_tv) { s.Aim(eye, look, this.m_open > 0.5); if s.m_touch.IsPage() { page = true; } } }
    this.Couch().Aside(page);
    this.NextFrame();
  }
  private cb func OnKey(evt: ref<KeyInputEvent>) -> Void {
    let k = evt.GetKey(); if NotEquals(k, EInputKey.IK_LeftMouse) && NotEquals(k, EInputKey.IK_Pad_RightTrigger) { return; }
    let gi = this.GetGameInstance(); let d = GetAllBlackboardDefs().UI_System;
    if GameInstance.GetBlackboardSystem(gi).Get(d).GetBool(d.IsInMenu) { return; }
    let down = Equals(evt.GetAction(), EInputAction.IACT_Press); if !down && NotEquals(evt.GetAction(), EInputAction.IACT_Release) { return; }
    let w = this.Web(); if down && IsDefined(w) && w.m_touch.Typing() { w.m_touch.Typed(true); return; }      // the computer's pointer rests while the keyboard is ours: a click ends typing
    for s in this.m_screens { if down { if !s.m_web && s.m_touch.Press() { return; } } else { s.m_touch.Release(); } }
  }
}
public class CyberTubeLook extends DelayCallback {
  public let sys: wref<CyberTubeSystem>;
  public func Call() -> Void { if IsDefined(this.sys) { this.sys.Look(); } }
}
public class CyberTubeFrame extends DelayCallback {
  public let sys: wref<CyberTubeSystem>;
  public func Call() -> Void { if IsDefined(this.sys) { this.sys.OnFrame(); } }
}

// Pointing at the TV's controls counts as pointing at one of the game's own terminals: V keeps the weapon down and does not punch.
@wrapMethod(DefaultTransition)
public final static func IsInteractingWithTerminal(const scriptInterface: ref<StateGameScriptInterface>) -> Bool {
  if wrappedMethod(scriptInterface) { return true; }
  let sys = CyberTubeSystem.Get(GetGameInstance()); return IsDefined(sys) && (sys.Touching() || (sys.Facing() && !DefaultTransition.HasRightWeaponEquipped(scriptInterface)));      // a weapon already in hand stays usable
}
// ... and the click is no blocked attack, so the game has nothing to report either
@wrapMethod(UpperBodyEventsTransition)
protected final func QueueActionBlocked(scriptInterface: ref<StateGameScriptInterface>) -> Void { let sys = CyberTubeSystem.Get(GetGameInstance()); if IsDefined(sys) && sys.Facing() { return; } wrappedMethod(scriptInterface); }
@wrapMethod(SceneTierIIEvents)
private final func QueueActionBlocked(si: ref<StateGameScriptInterface>) -> Void { let sys = CyberTubeSystem.Get(GetGameInstance()); if IsDefined(sys) && sys.Facing() { return; } wrappedMethod(si); }

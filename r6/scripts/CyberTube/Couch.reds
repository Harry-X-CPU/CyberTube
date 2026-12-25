module CyberTube

// ---- V's apartments: sitting down shows a menu that belongs to the game's own scene, not to the TV.
// Its last TV line, "previous channel", becomes the YouTube line. It stays a real line of the game's menu, so mouse, keys and
// gamepad work as always; when it is chosen, the scene's order to change the channel is answered with YouTube instead.
// "Next channel" still goes round all of the TV's own channels.
public class CyberTubeCouch extends IScriptable {
  private let m_sys: wref<CyberTubeSystem>;
  private let m_hub: Int32 = 0;      // id of the TV block
  private let m_line: Int32 = 0;     // our line in it
  private let m_on: Bool = false;
  private let m_gone: Float = 0.0;   // when the menu was last on screen

  private let m_box: wref<inkWidget>;   // the menu on screen
  private let m_aside: Bool = false;
  public final func Box(w: wref<inkWidget>) -> Void { this.m_box = w; if this.m_aside && IsDefined(w) { w.SetOpacity(0.0); } }
  // the menu would lie over the search results and settings on the TV: out of sight while one of them is open
  public final func Aside(on: Bool) -> Void { if Equals(on, this.m_aside) { return; } this.m_aside = on; if IsDefined(this.m_box) { this.m_box.SetOpacity(on ? 0.0 : 1.0); } }

  public final func Init(sys: ref<CyberTubeSystem>) -> Void { this.m_sys = sys; }

  // called with every new list before it is drawn
  public final func Add(out data: DialogChoiceHubs) -> Void {
    let k = this.Find(data); let tv: wref<TV>;
    if k >= 0 && NCS_Ready() { tv = this.m_sys.CouchTV(); }
    if !IsDefined(tv) { this.Listen(false); return; }
    let hub = data.choiceHubs[k];
    this.m_line = ArraySize(hub.choices) - 1; this.m_hub = hub.id;
    let line = hub.choices[this.m_line];
    line.localizedName = this.m_sys.Line(tv); line.captionParts = hub.choices[this.m_line - 1].captionParts;      // the same icon as the line above, so the words line up
    ChoiceTypeWrapper.SetType(line.type, gameinteractionsChoiceType.Blueline);   // never greyed out as "already used"
    hub.choices[this.m_line] = line;
    data.choiceHubs[k] = hub;
    this.Listen(true);
  }
  // the block with "turn off", "next" and "previous"; a TV that is off has a single line and is left as it is
  private final func Find(const data: script_ref<DialogChoiceHubs>) -> Int32 {
    let i = 0; let title = GetLocalizedText("LocKey#46421");
    while i < ArraySize(Deref(data).choiceHubs) {
      let h = Deref(data).choiceHubs[i];
      if ArraySize(h.choices) == 3 && (Equals(h.title, title) || Equals(h.title, "LocKey#46421")) { return i; }
      i += 1;
    }
    return -1;
  }
  private final func Listen(on: Bool) -> Void {
    if this.m_on && !on { this.m_gone = this.Now(); }
    this.m_on = on;
  }
  public final func Forget() -> Void { this.m_on = false; this.m_gone = 0.0; }

  private final func BB() -> ref<IBlackboard> = GameInstance.GetBlackboardSystem(this.m_sys.GetGameInstance()).Get(GetAllBlackboardDefs().UIInteractions)
  public final func Mine() -> Bool {
    let d = GetAllBlackboardDefs().UIInteractions; let bb = this.BB();
    return this.m_on && bb.GetInt(d.ActiveChoiceHubID) == this.m_hub && bb.GetInt(d.SelectedIndex) == this.m_line;
  }
  public final func Redraw() -> Void {
    let d = GetAllBlackboardDefs().UIInteractions; let bb = this.BB();
    bb.SetVariant(d.DialogChoiceHubs, bb.GetVariant(d.DialogChoiceHubs), true);
  }
  private final func Now() -> Float = EngineTime.ToFloat(GameInstance.GetEngineTime(this.m_sys.GetGameInstance()))

  // The scene never says which line was chosen, but its order gives it away: "previous" always goes exactly one channel back,
  // and with YouTube on, "next" always goes to the first one.
  public final func Ours(tv: ref<TV>, to: Int32) -> Bool {
    if !this.m_on && this.Now() - this.m_gone > 2.0 { return false; }
    let ps = tv.GetDevicePS(); let n = ps.GetAmmountOfGlobalTVChannels();
    if ps.NCS_Tuned() { return to != 0; }
    return n > 2 && to == (ps.GetActiveStationIndex() + n - 1) % n;
  }
}

@wrapMethod(InteractionUIBase)
protected cb func OnDialogsData(value: Variant) -> Bool {
  if !IsDefined(this as dialogWidgetGameController) { return wrappedMethod(value); }
  let sys = CyberTubeSystem.Get(GetGameInstance());
  if !IsDefined(sys) { return wrappedMethod(value); }
  let data = FromVariant<DialogChoiceHubs>(value);
  sys.Couch().Add(data); sys.Couch().Box(this.GetRootWidget());
  return wrappedMethod(ToVariant(data));
}
@wrapMethod(TV)
protected cb func OnQuestSetGlobalChannel(evt: ref<SetGlobalTvChannel>) -> Bool {
  let sys = CyberTubeSystem.Get(this.GetGame());
  if IsDefined(sys) && CyberTubeHome.Owned(this.GetGame(), this.GetEntityID()) && sys.Couch().Ours(this, this.GetDevicePS().GetGlobalTVChannelIDX(evt.m_channel)) { sys.Choose(this); return true; }
  return wrappedMethod(evt);
}

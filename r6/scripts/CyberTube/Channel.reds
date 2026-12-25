module CyberTube

// ---- one more channel on the TVs in V's apartments. The TV's own channels are left as they are.
@wrapMethod(TVControllerPS)
private final func InitializeTv() -> Void {
  this.NCS_Take();
  // a TV that streams in again has its list emptied but still counts as filled: let the game fill it once more
  let home = CyberTubeHome.IsTV(this.GetMyEntityID());
  if home && this.m_globalTVInitialized && (this.IsGlobalTvOnly() || !this.NCS_Filled()) { this.m_globalTVInitialized = false; }
  wrappedMethod();
  if !home || !NCS_Ready() || !CyberTubeHome.Owned(this.GetGameInstance(), this.GetMyEntityID()) { return; }   // not V's place yet: the TV stays as it is
  this.NCS_Give();
}
// the game copies and counts "custom" channels in a few places; ours must not look like one of the TV's own
@addMethod(TVControllerPS)
public final func NCS_Give() -> Void {
  if this.NCS_Index() >= 0 { return; }
  let ch: STvChannel;
  ch.channelName = CyberTubeInfo.Channel(); ch.videoPath = CyberTubeInfo.Clip(); ch.looped = true;
  ArrayPush(this.m_tvSetup.m_channels, ch);
  this.m_amountOfStations = ArraySize(this.m_tvSetup.m_channels);
  this.m_activeChannelName = this.GetChannelName(this.GetActiveStationIndex());
}
@addMethod(TVControllerPS)
private final func NCS_Filled() -> Bool {
  for ch in this.m_tvSetup.m_channels { if TDBID.IsValid(ch.channelTweakID) { return true; } }
  return false;
}
@addMethod(TVControllerPS)
private final func NCS_Take() -> Void {
  let i = ArraySize(this.m_tvSetup.m_channels) - 1;
  while i >= 0 { if CyberTubeInfo.IsOurs(this.m_tvSetup.m_channels[i]) { ArrayErase(this.m_tvSetup.m_channels, i); } i -= 1; }
}
@wrapMethod(TVControllerPS)
public const final func HasCustomChannels() -> Bool {
  if this.NCS_Index() < 0 { return wrappedMethod(); }
  for ch in this.m_tvSetup.m_channels { if !TDBID.IsValid(ch.channelTweakID) && !CyberTubeInfo.IsOurs(ch) { return true; } }
  return false;
}
@addMethod(TVControllerPS)
public const final func NCS_Index() -> Int32 {
  let i = 0;
  while i < ArraySize(this.m_tvSetup.m_channels) { if CyberTubeInfo.IsOurs(this.m_tvSetup.m_channels[i]) { return i; } i += 1; }
  return -1;
}
// switched to CyberTube before the game was saved, and not given the channel yet
@addMethod(TVControllerPS)
public final func NCS_Left() -> Bool = this.IsInteractive() && this.NCS_Index() < 0 && ArraySize(this.m_tvSetup.m_channels) > 0 && this.m_activeStation >= ArraySize(this.m_tvSetup.m_channels)
@addMethod(TVControllerPS)
public final func NCS_Tuned() -> Bool = this.NCS_Index() >= 0 && this.GetActiveStationIndex() == this.NCS_Index()

// ---- the prompt in the TV's own menu: "CyberTube" on other channels, "CyberTube controls" on ours
public class CyberTubeAction extends ActionBool {
  public let m_tuned: Bool;
  public final func SetProperties() -> Void {
    this.actionName = n"CyberTubeAction";
    this.prop = DeviceActionPropertyFunctions.SetUpProperty_Bool(n"CyberTubeAction", true, n"CyberTube", n"CyberTube");
  }
  public final func Name() -> Void { this.interactionChoice.caption = this.m_tuned ? "CyberTube controls" : "CyberTube"; }      // the prompt writes this as it is; a tweak caption is only a key it would look up and not find
  public func GetTweakDBChoiceRecord() -> String = this.m_tuned ? "CyberTubeChoose" : "CyberTubeTune"
}
@wrapMethod(MediaDeviceControllerPS)
public func GetActions(out actions: array<ref<DeviceAction>>, context: GetActionsContext) -> Bool {
  let ok = wrappedMethod(actions, context);
  let tv = this as TVControllerPS;
  if !ok || !IsDefined(tv) || !tv.IsON() || NotEquals(context.requestType, gamedeviceRequestType.Direct) || !NextStation.IsDefaultConditionMet(this, context) { return ok; }
  let gi = this.GetGameInstance(); let id = this.GetMyEntityID(); if !NCS_Ready() { return ok; }
  if !CyberTubeHome.IsTV(id) {      // the game is offering V this TV's channels: wherever it stands, V can control it
    let set = this.GetOwnerEntityWeak() as TV; let v = GetPlayer(gi); let sys = CyberTubeSystem.Get(gi);
    if IsDefined(set) && IsDefined(v) && IsDefined(sys) && this.IsInteractive() && Vector4.Distance(set.GetWorldPosition(), v.GetWorldPosition()) < 8.0 { sys.Adopt(set); }
  }
  if !CyberTubeHome.Owned(gi, id) { return ok; }
  tv.NCS_Give();                                              // bought while the TV was already there
  let a = new CyberTubeAction();
  a.m_tuned = tv.NCS_Tuned(); a.clearanceLevel = 2; a.SetUp(this); a.SetProperties(); a.AddDeviceName(this.m_deviceName); a.CreateInteraction(); a.Name();
  ArrayPush(actions, a);
  return ok;
}
@addMethod(TVControllerPS)
public final func OnCyberTubeAction(evt: ref<CyberTubeAction>) -> EntityNotificationType {
  if !this.IsON() || this.NCS_Index() < 0 { return EntityNotificationType.DoNotNotifyEntity; }
  this.UseNotifier(evt);
  return EntityNotificationType.SendThisEventToEntity;
}
@addMethod(TV)
protected cb func OnCyberTubeAction(evt: ref<CyberTubeAction>) -> Bool {
  CyberTubeSystem.Get(this.GetGame()).Choose(this);
}

@addMethod(TV)
public final func NCS_Tune() -> Void {
  let ps = this.GetDevicePS(); ps.NCS_Give();
  if !ps.NCS_Tuned() { ps.SetActiveStationIndex(ps.NCS_Index()); }
  let i = ps.GetActiveStationIndex();
  this.SelectChannel(i);
  ps.PassChannelName(this.GetChannelName(i));
}

// ---- the picture on the set. The graphics are kept by the system, not in a field here: extra fields on game UI classes can crash big script setups.
@addMethod(TvInkGameController)
private final func NCS_Show(on: Bool) -> Void {
  let tv = this.GetOwner();
  if !IsDefined(tv) { return; }
  let sys = CyberTubeSystem.Get(tv.GetGame());
  if !IsDefined(sys) { return; }
  if on { sys.Screen(tv, this.m_rootWidget).Show(true); } else { sys.Remove(tv); }
}
@wrapMethod(TvInkGameController)
private final func SelectChannel(value: Int32, opt force: Bool) -> Void {
  wrappedMethod(value, force);
  let tv = this.GetOwner();
  if !this.m_isInitialized || !IsDefined(tv) { return; }
  let sys = CyberTubeSystem.Get(tv.GetGame()); if IsDefined(sys) { sys.Seen(tv); }
  let ours = this.m_activeChannelIDX >= 0 && CyberTubeInfo.IsOurs(tv.GetChannelData(this.m_activeChannelIDX));
  // the game keeps an empty message box on top of every channel, seen as a faint rectangle
  if CyberTubeHome.IsTV(tv.GetEntityID()) && IsDefined(this.m_messegeWidget) { this.m_messegeWidget.SetVisible(IsDefined(this.m_activeMessage)); }
  if ours { this.SetChannellText(""); }                       // our own graphics carry the name
  this.NCS_Show(ours);
}
@wrapMethod(TvInkGameController)
private func StartGlitchingScreen(glitchData: GlitchData) -> Void { this.NCS_Show(false); wrappedMethod(glitchData); }
@wrapMethod(TvInkGameController)
public final func TurnOff() -> Void {
  let tv = this.GetOwner(); let sys = IsDefined(tv) ? CyberTubeSystem.Get(tv.GetGame()) : null;
  if IsDefined(sys) { sys.Off(tv); }
  wrappedMethod();
}
@wrapMethod(TvInkGameController)
protected cb func OnUninitialize() -> Bool { this.NCS_Show(false); return wrappedMethod(); }

@wrapMethod(TV)
protected cb func OnTakeControl(ri: EntityResolveComponentsInterface) -> Bool { wrappedMethod(ri); let sys = CyberTubeSystem.Get(this.GetGame()); if IsDefined(sys) { sys.Placed(this); } }
@wrapMethod(Stash)
protected cb func OnTakeControl(ri: EntityResolveComponentsInterface) -> Bool { wrappedMethod(ri); let sys = CyberTubeSystem.Get(this.GetGame()); if IsDefined(sys) { sys.Placed(this); } }

module CyberTube
@if(ModuleExists("ModSettingsModule"))
import ModSettingsModule.*

// What the player itself does not show. Without Mod Settings installed everything keeps the values below.
enum NCSCap { P1080 = 0, P720 = 1, P480 = 2 }
enum NCSTongue { English = 0, Spanish = 1, French = 2, German = 3, Italian = 4, Portuguese = 5, Polish = 6, Dutch = 7, Turkish = 8, Russian = 9 }
enum NCSBrowser { Firefox = 0, Edge = 1, Chrome = 2, Brave = 3, Opera = 4 }

public class CyberTubeSettings extends IScriptable {
  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Playback")
  @runtimeProperty("ModSettings.displayName", "Always start at the same volume")
  @runtimeProperty("ModSettings.description", "On: CyberTube starts at the volume below every time you switch it on. Off: it remembers the last volume you used.")
  public let fixed: Bool = false;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Playback")
  @runtimeProperty("ModSettings.displayName", "Starting volume")
  @runtimeProperty("ModSettings.description", "Only used when the option above is on.")
  @runtimeProperty("ModSettings.step", "5")
  @runtimeProperty("ModSettings.min", "0")
  @runtimeProperty("ModSettings.max", "100")
  public let volume: Int32 = 70;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Playback")
  @runtimeProperty("ModSettings.displayName", "Highest automatic quality")
  @runtimeProperty("ModSettings.description", "The most that Auto picks by itself. Lower it for a slower PC or connection. A quality you choose on the player is always kept.")
  @runtimeProperty("ModSettings.displayValues.P1080", "1080p")
  @runtimeProperty("ModSettings.displayValues.P720", "720p")
  @runtimeProperty("ModSettings.displayValues.P480", "480p")
  public let cap: NCSCap = NCSCap.P1080;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Playback")
  @runtimeProperty("ModSettings.displayName", "Play the next video by itself")
  @runtimeProperty("ModSettings.description", "In a playlist, go on to the next video when one ends. Off: the player stops there and waits for you.")
  public let next: Bool = true;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Playback")
  @runtimeProperty("ModSettings.displayName", "Caption language")
  @runtimeProperty("ModSettings.description", "For the next video you open, when captions are switched on in the player. If a video does not have this language, you get English.")
  public let tongue: NCSTongue = NCSTongue.English;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Age restricted videos")
  @runtimeProperty("ModSettings.displayName", "Play age restricted videos")
  @runtimeProperty("ModSettings.description", "You must be signed in to YouTube to use this. First sign in at youtube.com in the browser chosen below, with an adult's account, then switch this on. All other videos play without signing in.")
  public let restricted: Bool = false;

  @runtimeProperty("ModSettings.mod", "CyberTube")
  @runtimeProperty("ModSettings.category", "Age restricted videos")
  @runtimeProperty("ModSettings.displayName", "Browser you are signed in to YouTube with")
  @runtimeProperty("ModSettings.description", "Firefox is tested and works. Edge refused to share its sign-in when tested. Chrome, Brave and Opera are untested. If yours refuses, the TV offers Firefox.")
  @runtimeProperty("ModSettings.displayValues.Firefox", "Firefox")
  @runtimeProperty("ModSettings.displayValues.Edge", "Edge")
  @runtimeProperty("ModSettings.displayValues.Chrome", "Chrome")
  @runtimeProperty("ModSettings.displayValues.Brave", "Brave")
  @runtimeProperty("ModSettings.displayValues.Opera", "Opera")
  public let browser: NCSBrowser = NCSBrowser.Firefox;

  @if(ModuleExists("ModSettingsModule"))
  public final func Listen() -> Void { ModSettings.RegisterListenerToClass(this); }
  @if(!ModuleExists("ModSettingsModule"))
  public final func Listen() -> Void {}
  public final func Prefs() -> Void { let h: Int32; switch this.cap { case NCSCap.P720: h = 720; break; case NCSCap.P480: h = 480; break; default: h = 1080; } NCS_Prefs(h, this.next, EnumInt(this.tongue)); }
  public final func Browser() -> Int32 = EnumInt(this.browser) + 1
}

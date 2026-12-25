module CyberTube

// Only the TVs in V's own apartments, by their names in the game world. Every other screen in the city is left alone. (The Northside apartment has no TV.)
public abstract class CyberTubeHome {
  private static func Same(id: EntityID, name: String) -> Bool = Cast<EntityID>(ResolveNodeRef(CreateNodeRef(name), Cast<GlobalNodeRef>(GlobalNodeID.GetRoot()))) == id
  public static func IsTV(id: EntityID) -> Bool { if CyberTubeHome.Which(id) >= 0 { return true; } let sys = CyberTubeSystem.Get(GetGameInstance()); return IsDefined(sys) && sys.Modded(id); }
  public static func Named(id: EntityID) -> Bool = CyberTubeHome.Which(id) >= 0
  private static func Which(id: EntityID) -> Int32 {
    if CyberTubeHome.Same(id, "#q001_v_room_tv") || CyberTubeHome.Same(id, "#q001_v_room_tv_02") { return 0; }   // Megabuilding H10
    if CyberTubeHome.Same(id, "#dlc6_apart_wbr_jpn_dvc_tv_main") { return 2; }                                   // Japantown
    if CyberTubeHome.Same(id, "#dlc6_apart_hey_gle_dvc_tv_main") { return 3; }                                   // The Glen
    if CyberTubeHome.Same(id, "#dlc6_apart_cct_dtn_dvc_tv_main") { return 4; }                                   // Corpo Plaza
    return -1;
  }
  // the visible picture of each set: left, right, bottom, top edge, in metres from the set's own middle (all zero: not measured, no touch)
  public static func Glass(id: EntityID) -> Vector4 {
    switch CyberTubeHome.Which(id) {
      case 3: case 4: return new Vector4(-1.732, 1.732, 0.212, 2.147);      // the big wall screen
    }
    // the shelf set, in Japantown and by the couch in H10. The second H10 set is walled in, nobody can get to it.
    if CyberTubeHome.Facing(id) == 1 && !CyberTubeHome.Same(id, "#q001_v_room_tv_02") { return new Vector4(-0.824, 0.339, -0.313, 0.342); }
    return new Vector4(0.0, 0.0, 0.0, 0.0);
  }
  // one of V's own apartments in the game: H10, Northside, Japantown, the Glen, Corpo Plaza
  public static func Near(p: Vector4) -> Bool = CyberTubeHome.By(p, -1379.0, 1269.0) || CyberTubeHome.By(p, -1507.0, 2224.0) || CyberTubeHome.By(p, -786.0, 976.0) || CyberTubeHome.By(p, -1516.0, -976.0) || CyberTubeHome.By(p, -1602.0, 360.0)
  private static func By(p: Vector4, x: Float, y: Float) -> Bool = AbsF(p.X - x) < 40.0 && AbsF(p.Y - y) < 40.0
  // which way the picture looks: 0 along the set's right, 1 along its forward, 2 along its left
  public static func Facing(id: EntityID) -> Int32 { let w = CyberTubeHome.Which(id); return w == 3 ? 0 : (w == 4 ? 2 : 1); }
  public static func Owned(gi: GameInstance, id: EntityID) -> Bool {
    let sys = CyberTubeSystem.Get(gi); if IsDefined(sys) && sys.m_all { return CyberTubeHome.IsTV(id); }
    if IsDefined(sys) && sys.Modded(id) { return true; }
    let q = GameInstance.GetQuestsSystem(gi);
    switch CyberTubeHome.Which(id) {
      case 0: return true;
      case 2: return q.GetFact(n"dlc6_apart_wbr_jpn_purchased") > 0;
      case 3: return q.GetFact(n"dlc6_apart_hey_gle_purchased") > 0;
      case 4: return q.GetFact(n"dlc6_apart_cct_dtn_purchased") > 0;
    }
    return false;
  }
}

// Where the picture of any other TV is: read from the model of its screen, so every kind of set in the game can be touched in a modded home.
public class CyberTubeFit extends IScriptable {
  public let at: Vector4; public let out: Vector4; public let side: Vector4; public let up: Vector4;   // origin, towards V, to the right as V sees it, up
  public let glass: Vector4; public let deep: Float;                                                    // left, right, bottom, top; how far the glass is in front of the origin

  // the model's own numbers: which way it looks (0 +x, 1 +y, 2 -x, 3 -y), left, right, bottom, top, depth
  private final static func Model(m: ResRef, out way: Int32, out g: Vector4, out d: Float) -> Bool {
    if Equals(m, r"base\\environment\\decoration\\electronics\\entertainment\\large_wall_screen\\large_wall_screen_a_screen_aa.mesh") { way = 1; g = new Vector4(-3.77, 3.77, 0.35, 3.57); d = 0.003; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\entertainment\\television\\television_a_16x9_screen_a.mesh") { way = 1; g = new Vector4(-0.58, 0.58, 0.09, 0.75); d = 0.115; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\entertainment\\television\\television_a_21x9_screen_a.mesh") { way = 1; g = new Vector4(-0.79, 0.79, 0.09, 0.75); d = 0.115; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\entertainment\\television\\television_neokitsch_16x9_screen_a.mesh") { way = 1; g = new Vector4(-0.671, 0.671, 0.182, 0.953); d = 0.0; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\entertainment\\television\\television_neokitsch_21x9_screen_a.mesh") { way = 1; g = new Vector4(-0.521, 0.521, 0.182, 0.616); d = 0.0; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_a_screen_a.mesh") { way = 2; g = new Vector4(-0.263, 0.264, -0.195, 0.195); d = 0.07; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_b_screen_a.mesh") { way = 2; g = new Vector4(-0.396, 0.397, -0.293, 0.292); d = 0.105; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_c_screen_a.mesh") { way = 2; g = new Vector4(-0.697, 0.699, -0.293, 0.292); d = 0.098; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_d_screen_a.mesh") { way = 2; g = new Vector4(-0.489, 0.491, -0.205, 0.207); d = 0.07; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_d_screen_a_bink.mesh") { way = 2; g = new Vector4(-0.489, 0.491, -0.205, 0.207); d = 0.07; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\monitor_device\\monitor_device_e_screen_a.mesh") { way = 2; g = new Vector4(-0.698, 0.698, -0.389, 0.382); d = 0.1; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\screen_device\\monitor_device_e_screen_b.mesh") { way = 2; g = new Vector4(-0.385, 0.385, -0.702, 0.695); d = 0.1; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\screen_device\\monitor_a_screen_vertical.mesh") { way = 2; g = new Vector4(-0.197, 0.197, -0.263, 0.264); d = 0.07; return true; }
    if Equals(m, r"base\\environment\\decoration\\electronics\\devices\\screen_device\\monitor_c_screen_vertical.mesh") { way = 2; g = new Vector4(-0.3, 0.297, -0.702, 0.702); d = 0.1; return true; }
    if Equals(m, r"base\\environment\\architecture\\megabuilding\\megabuilding_interior\\apartments\\vs_apartment\\vs_livingroom_wardrobe_b_screen.mesh") { way = 3; g = new Vector4(3.075, 4.241, 0.727, 1.384); d = 0.153; return true; }
    if Equals(m, r"base\\environment\\architecture\\megabuilding\\megabuilding_interior\\apartments\\vs_apartment\\vs_livingroom_wardrobe_c_screen.mesh") { way = 0; g = new Vector4(0.137, 1.304, 1.127, 1.784); d = -0.048; return true; }
    if Equals(m, r"base\\fx\\devices\\tv\\ui_screen_01.mesh") { way = 0; g = new Vector4(-0.4, 0.4, -0.2, 0.2); d = 0.0; return true; }
    return false;
  }
  // null: a screen we do not know, it can still be used from the couch and the TV's menu
  public final static func Of(tv: ref<TV>) -> ref<CyberTubeFit> {
    for c in tv.GetComponents() {
      let m = c as MeshComponent; let way: Int32; let g: Vector4; let d: Float;
      if IsDefined(m) && CyberTubeFit.Model(ResourceAsyncRef.GetPath(m.mesh), way, g, d) {
        let w = m.GetLocalToWorld(); let f = new CyberTubeFit(); let z = m.visualScale; if z.X <= 0.0 || z.Y <= 0.0 || z.Z <= 0.0 { z = new Vector3(1.0, 1.0, 1.0); }
        let x = Vector4.Normalize(w.X); let y = Vector4.Normalize(w.Y); f.at = w.W; f.up = Vector4.Normalize(w.Z);
        switch way {
          case 0: f.out = x; f.side = y; break; case 1: f.out = y; f.side = x * -1.0; break;
          case 2: f.out = x * -1.0; f.side = y * -1.0; break; default: f.out = y * -1.0; f.side = x;
        }
        let across = way % 2 == 0 ? z.Y : z.X; let through = way % 2 == 0 ? z.X : z.Y;
        f.glass = new Vector4(g.X * across, g.Y * across, g.Z * z.Z, g.W * z.Z); f.deep = d * through; return f;
      }
    }
    return null;
  }
}

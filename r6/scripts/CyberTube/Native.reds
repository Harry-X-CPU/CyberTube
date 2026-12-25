// Provided by red4ext/plugins/CyberTube/CyberTube.dll. States: 0 idle, 1 loading, 2 playing, 3 paused, 4 ended, 5 error, 6 buffering.
public static native func NCS_Ready() -> Bool
public static native func NCS_Open(q: String) -> Void
public static native func NCS_Pad(pad: Bool) -> Void             // controller or mouse, only for the log
public static native func NCS_Stop() -> Void
public static native func NCS_Rest() -> Void                     // nobody watches: nothing is downloaded any more, the place is kept
public static native func NCS_Pause(on: Bool) -> Void
public static native func NCS_Seek(s: Float) -> Void
public static native func NCS_Spatial(l: Float, r: Float, clarity: Float) -> Void
public static native func NCS_State() -> Int32
public static native func NCS_Title() -> String
public static native func NCS_Detail() -> String
public static native func NCS_Position() -> Float
public static native func NCS_Duration() -> Float
public static native func NCS_Live() -> Bool
public static native func NCS_Frames() -> Int32
public static native func NCS_Copied() -> String             // a copied YouTube link, "" = none
public static native func NCS_Skip(by: Int32) -> Void           // next (1) or previous (-1) video of a playlist
public static native func NCS_SetLoop(mode: Int32) -> Void      // 0 off, 1 this video, 2 the playlist
public static native func NCS_LoopMode() -> Int32
public static native func NCS_SetMarks(a: Float, b: Float) -> Void   // the part that repeats, below 0 = not set
public static native func NCS_MarkA() -> Float
public static native func NCS_MarkB() -> Float
public static native func NCS_ListAt() -> Int32                 // place in the playlist, from 1
public static native func NCS_ListCount() -> Int32              // 0 = no playlist
public static native func NCS_Find(words: String) -> Bool      // search; false = that was a link
public static native func NCS_Finding() -> Int32               // 0 nothing, 1 searching, 2 done
public static native func NCS_Browse(on: Bool, x: Float, y: Float, w: Float, h: Float, pitch: Float) -> Void      // dims the picture and paints the results' thumbnails there (0..1)
public static native func NCS_Shape(wide: Float) -> Void        // width of the TV's picture divided by its height
public static native func NCS_City(id: EntityID) -> Bool        // one of the game's own TVs, not added by a mod
public static native func NCS_Glass(i: Int32, x: Float, y: Float, w: Float, h: Float, r: Float, light: Float) -> Void   // a pane of frosted glass in the picture (0..1, r as part of the height), w = 0 takes it away
public static native func NCS_GlassShow(on: Bool, shade: Bool) -> Void                            // fades the panes, with darker edges behind them
public static native func NCS_Card(on: Bool) -> Void                                              // the standby background in place of the picture
public static native func NCS_Wave(y: Float) -> Void                                              // the loading bars at this height, below 0 = none
public static native func NCS_SetSpeed(x: Float) -> Void           // 0.25 to 3
public static native func NCS_Speed() -> Float
public static native func NCS_SetQuality(height: Int32) -> Void     // most lines of the picture, 0 = automatic
public static native func NCS_Quality() -> Int32
public static native func NCS_SetCaptions(on: Bool) -> Void
public static native func NCS_Caption() -> String                   // what is being said now, "" = nothing
public static native func NCS_Got(what: Int32) -> Int32             // 0 lines, 1 pictures a second, 3 captions (0 none, 1 coming, 2 there), 4 refused (1 connection check, 2 age), 10 and up the sizes there are, best first
public static native func NCS_Prefs(cap: Int32, next: Bool, tongue: Int32) -> Void   // most lines automatic quality picks, a playlist goes on by itself, caption language
public static native func NCS_SignIn(browser: Int32) -> Void   // 0 off, 1 Firefox, 2 Edge, 3 Chrome, 4 Brave, 5 Opera
public static native func NCS_SignInPage(prefer: Int32) -> Int32   // opens YouTube in the player's own browser, answers which one, 0 = none
public static native func NCS_Hover(row: Int32) -> Void        // the highlighted result, -1 none
public static native func NCS_FindEnd() -> Void
public static native func NCS_Font(text: String) -> Int32              // which of the game's fonts draws this text best, see NCSInk.Say
public static native func NCS_Cut(text: String, most: Int32) -> String  // no wider than this many letters
public static native func NCS_Found(i: Int32, part: Int32) -> String   // 0 title, 1 channel, 2 length, 3 link, "" = no more
public static native func NCS_Tint(hue: Float, strength: Float, on: Bool) -> Void                 // V's own colour in the glass
public static native func NCS_Wheel(on: Bool, x: Float, y: Float, r: Float) -> Void                // the colour wheel, painted into the picture

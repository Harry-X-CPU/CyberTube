#pragma once
// CyberTube: resolves a link with yt-dlp, decodes it with ffmpeg, plays the sound, hands out the current picture.
#include <cstdint>
#include <string>

namespace ncs
{
constexpr int kW = 1920, kH = 1080;
enum State : int { Idle = 0, Loading = 1, Playing = 2, Paused = 3, Ended = 4, Error = 5, Buffering = 6 };

struct Status { int state = Idle; std::string title, detail; double pos = 0, dur = 0; bool live = false; int at = 0, count = 0; };   // at/count: place in a playlist, count 0 = no playlist

void Start(const std::wstring& pluginDir);            // once, starts the control thread
void Shutdown();
void Open(const std::string& linkOrWords);
void Stop();
void Rest();          // nobody watches: closes every helper, keeps the place; Pause(false) goes on from there
void Pause(bool on);
void Seek(double seconds);
void Skip(int by);                                    // next (1) or previous (-1) video of a playlist
void Loop(int mode);                                  // 0 off, 1 this video, 2 the whole playlist
int LoopMode();
void Marks(double a, double b);                       // repeats from a to b; below 0 = not set
double MarkA(); double MarkB();
void Spatial(float left, float right, float clarity); // the game calls this ~20x a second; silence = game paused
Status Get();
void SetWatchdog(bool on);                            // tests only
struct Planes { uint8_t *y, *cr, *cb; uint32_t yp, crp, cbp; };
bool CopyFrame(const Planes& to, uint32_t rows);      // false = nothing to show (black was written)
struct Browse { bool on = false; float x = 0, y = 0, w = 0, h = 0, pitch = 0; };      // where the thumbnails go, as parts of the picture
void Hover(int row);                                  // the highlighted result, -1 none
void SetBrowse(const Browse& b);
struct Glass { float x = 0, y = 0, w = 0, h = 0, r = 0, light = 0; };                      // a pane of frosted glass over the picture, as parts of it (r of its height)
void SetGlass(int i, const Glass& g);                 // w = 0 takes it away
void Hue(float h, float s, bool on);                 // V's own colour: hue 0..360, strength 0..1; tints the glass
void SetWheel(bool on, float x, float y, float r);   // the colour wheel: middle and radius, in parts of the picture (radius of its height)
void ShowGlass(bool on, bool shade);                  // fades all panes; shade = darker top and bottom edge
void SetWave(float y);                                // the loading bars, at this height of the picture; below 0 = none
void SetCard(bool on);                                // the standby background in place of the picture
bool Find(const std::string& words);                  // up to 5 results to choose from; false = that was a link
int SignInPage(int prefer, bool open);                // opens youtube.com in the player's own browser; answers which one (as below), 0 = none found
void Prefs(int cap, bool next, int tongue);           // Mod Settings: most lines automatic quality picks, playlists go on by themselves, caption language
void SignIn(int browser);                             // 0 off, 1 Firefox, 2 Edge, 3 Chrome, 4 Brave, 5 Opera
std::string Tidy(const std::string& s, bool ends = true);               // a title without what the game's font cannot draw
int Finding();                                        // 0 nothing, 1 searching, 2 done
void FindEnd();
std::string Found(int i, int part);                   // 0 title, 1 channel, 2 length, 3 link; "" = no more
void Speed(float x); void Shape(float a);                                  // 0.25 to 3, the voice keeps its pitch
float SpeedNow();
void Quality(int height);                             // highest picture height to ask for, 0 = automatic
int QualityNow();
void Captions(bool on);
int Font(const std::string& s);                       // which of the game's fonts draws this text best
std::string Cut(const std::string& s, int most);
std::string Caption();                                // the words being said now, in lines; "" = none
int Got(int what);                                    // of the open video: 0 picture height, 1 pictures a second, 2 best height there is, 3 captions: 0 none, 1 coming, 2 there; 4 why it was refused: 1 connection check, 2 age
void Log(const char* fmt, ...);
}

#include <algorithm>
#include <iterator>
#include "bink_hook.hpp"
#include "player.hpp"
#include <RED4ext/RED4ext.hpp>
#include <windows.h>
using namespace RED4ext;

static HMODULE g_self; static bool g_ready = false;
BOOL WINAPI DllMain(HMODULE h, DWORD why, LPVOID) { if (why == DLL_PROCESS_ATTACH) g_self = h; return TRUE; }

#define ARGS IScriptable*, CStackFrame* f
template<class T> static void Give(T* out, T v) { if (out) *out = v; }
static void NOpen(ARGS, void*, int64_t) { CString s; GetParameter(f, &s); f->code++; if (g_ready) ncs::Open(s.c_str()); }
static void NStop(ARGS, void*, int64_t) { f->code++; ncs::Stop(); }
static void NPause(ARGS, void*, int64_t) { bool b = false; GetParameter(f, &b); f->code++; ncs::Pause(b); }
static void NSeek(ARGS, void*, int64_t) { float s = 0; GetParameter(f, &s); f->code++; ncs::Seek(s); }
static void NSpatial(ARGS, void*, int64_t) { float l = 0, r = 0, c = 1; GetParameter(f, &l); GetParameter(f, &r); GetParameter(f, &c); f->code++; ncs::Spatial(l, r, c); }
static void NSkip(ARGS, void*, int64_t) { int32_t i = 0; GetParameter(f, &i); f->code++; ncs::Skip(i); }
static void NSetLoop(ARGS, void*, int64_t) { int32_t i = 0; GetParameter(f, &i); f->code++; ncs::Loop(i); }
static void NMarks(ARGS, void*, int64_t) { float a = -1, b = -1; GetParameter(f, &a); GetParameter(f, &b); f->code++; ncs::Marks(a, b); }
static void NLoop(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::LoopMode()); }
static void NMarkA(ARGS, float* o, int64_t) { f->code++; Give(o, (float)ncs::MarkA()); }
static void NMarkB(ARGS, float* o, int64_t) { f->code++; Give(o, (float)ncs::MarkB()); }
static void NListAt(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::Get().at); }
static void NListCount(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::Get().count); }
static void NReady(ARGS, bool* o, int64_t) { f->code++; Give(o, g_ready); }
static void NState(ARGS, int32_t* o, int64_t) { static bool once = (ncs::Log("scripts connected"), true); (void)once; f->code++; Give(o, (int32_t)ncs::Get().state); }
static void NTitle(ARGS, CString* o, int64_t) { f->code++; if (o) *o = CString(ncs::Tidy(ncs::Get().title).c_str()); }
static void NDetail(ARGS, CString* o, int64_t) { f->code++; if (o) *o = CString(ncs::Get().detail.c_str()); }
static void NPos(ARGS, float* o, int64_t) { f->code++; Give(o, (float)ncs::Get().pos); }
static void NDur(ARGS, float* o, int64_t) { f->code++; Give(o, (float)ncs::Get().dur); }
static void NLive(ARGS, bool* o, int64_t) { f->code++; Give(o, ncs::Get().live); }
static void NFrames(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::g_frames); }


// a YouTube link V's player has copied, or nothing. Anything else on the clipboard is not looked at any further and never leaves this function.
static std::string Copied()
{
    std::string r; if (!IsClipboardFormatAvailable(CF_UNICODETEXT) || !OpenClipboard(nullptr)) return r;
    if (HANDLE h = GetClipboardData(CF_UNICODETEXT)) if (auto* w = (const wchar_t*)GlobalLock(h)) {
        size_t n = GlobalSize(h) / 2, a = 0; while (a < n && a < 16 && w[a] && w[a] <= L' ') a++;
        for (size_t i = a; i < n && w[i] > L' ' && w[i] < 127 && r.size() <= 300; i++) r += (char)w[i];
        GlobalUnlock(h);
    }
    CloseClipboard();
    if (r.size() > 300) return {};
    std::string s = r; for (auto& c : s) c = (char)tolower(c);
    if (s.starts_with("https://")) s.erase(0, 8); else if (s.starts_with("http://")) s.erase(0, 7);
    for (auto p : {"www.", "m.", "music."}) if (s.starts_with(p)) { s.erase(0, strlen(p)); break; }
    for (auto p : {"youtu.be/", "youtube.com/watch", "youtube.com/shorts/", "youtube.com/live/", "youtube.com/@"}) if (s.starts_with(p)) return r;
    return {};
}
static void NCopied(ARGS, CString* o, int64_t) { f->code++; if (o) *o = CString(Copied().c_str()); }

// what V plays with, for the log
static void NPad(ARGS, void*, int64_t) { bool p = false; GetParameter(f, &p); f->code++; static int was = -1; if (was != (int)p) { was = p; ncs::Log("played with %s", p ? "a controller" : "mouse and keyboard"); } }
static void NFind(ARGS, bool* o, int64_t) { CString q; GetParameter(f, &q); f->code++; Give(o, ncs::Find(q.c_str())); }
static void NFinding(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::Finding()); }
static void NGlass(ARGS, void*, int64_t) { int32_t i = 0; ncs::Glass g; GetParameter(f, &i); GetParameter(f, &g.x); GetParameter(f, &g.y); GetParameter(f, &g.w); GetParameter(f, &g.h); GetParameter(f, &g.r); GetParameter(f, &g.light); f->code++; ncs::SetGlass(i, g); }
static void NGlassShow(ARGS, void*, int64_t) { bool on = false, shade = false; GetParameter(f, &on); GetParameter(f, &shade); f->code++; ncs::ShowGlass(on, shade); }
static void NTint(ARGS, void*, int64_t) { float h = 0, s = 0; bool on = false; GetParameter(f, &h); GetParameter(f, &s); GetParameter(f, &on); f->code++; ncs::Hue(h, s, on); }
static void NWheel(ARGS, void*, int64_t) { bool on = false; float x = 0, y = 0, r = 0; GetParameter(f, &on); GetParameter(f, &x); GetParameter(f, &y); GetParameter(f, &r); f->code++; ncs::SetWheel(on, x, y, r); }
static void NRest(ARGS, void*, int64_t) { f->code++; ncs::Rest(); }
static void NWave(ARGS, void*, int64_t) { float y = -1; GetParameter(f, &y); f->code++; ncs::SetWave(y); }
static void NCard(ARGS, void*, int64_t) { bool on = false; GetParameter(f, &on); f->code++; ncs::SetCard(on); }
static void NBrowse(ARGS, void*, int64_t) { ncs::Browse b; GetParameter(f, &b.on); GetParameter(f, &b.x); GetParameter(f, &b.y); GetParameter(f, &b.w); GetParameter(f, &b.h); GetParameter(f, &b.pitch); f->code++; ncs::SetBrowse(b); }
static void NPrefs(ARGS, void*, int64_t) { int32_t c = 1080, t = 0; bool n = true; GetParameter(f, &c); GetParameter(f, &n); GetParameter(f, &t); f->code++; ncs::Prefs(c, n, t); }
static void NSignIn(ARGS, void*, int64_t) { int32_t b = 0; GetParameter(f, &b); f->code++; ncs::SignIn(b); }
static void NSignInPage(ARGS, int32_t* o, int64_t) { int32_t b = 0; GetParameter(f, &b); f->code++; Give(o, (int32_t)ncs::SignInPage(b, true)); }
static void NHover(ARGS, void*, int64_t) { int32_t i = -1; GetParameter(f, &i); f->code++; ncs::Hover(i); }
static void NFindEnd(ARGS, void*, int64_t) { f->code++; ncs::FindEnd(); }
static void NFont(ARGS, int32_t* o, int64_t) { CString s; GetParameter(f, &s); f->code++; Give(o, (int32_t)ncs::Font(s.c_str())); }
static void NCut(ARGS, CString* o, int64_t) { CString s; int32_t n = 0; GetParameter(f, &s); GetParameter(f, &n); f->code++; if (o) *o = CString(ncs::Cut(s.c_str(), n).c_str()); }
static void NFound(ARGS, CString* o, int64_t) { int32_t i = 0, p = 0; GetParameter(f, &i); GetParameter(f, &p); f->code++; if (o) *o = CString(ncs::Found(i, p).c_str()); }

static void NSetSpeed(ARGS, void*, int64_t) { float x = 1; GetParameter(f, &x); f->code++; ncs::Speed(x); }
static void NSpeed(ARGS, float* o, int64_t) { f->code++; Give(o, ncs::SpeedNow()); }
static void NShape(ARGS, void*, int64_t) { float a = 0; GetParameter(f, &a); f->code++; ncs::Shape(a); }
static void NSetQuality(ARGS, void*, int64_t) { int32_t h = 0; GetParameter(f, &h); f->code++; ncs::Quality(h); }
static void NQuality(ARGS, int32_t* o, int64_t) { f->code++; Give(o, (int32_t)ncs::QualityNow()); }
static void NSetCaptions(ARGS, void*, int64_t) { bool on = false; GetParameter(f, &on); f->code++; ncs::Captions(on); }
static void NCaption(ARGS, CString* o, int64_t) { f->code++; if (o) *o = CString(ncs::Caption().c_str()); }
static const uint64_t kCity[] = {
#include "city.inc"
};
static void NCity(ARGS, bool* o, int64_t) { uint64_t id = 0; GetParameter(f, &id); f->code++; Give(o, std::binary_search(std::begin(kCity), std::end(kCity), id)); }
static void NGot(ARGS, int32_t* o, int64_t) { int32_t k = 0; GetParameter(f, &k); f->code++; Give(o, (int32_t)ncs::Got(k)); }

static int g_functions = 0;
template<class F> static void Reg(const char* name, F fn, const char* ret, std::initializer_list<std::pair<const char*, const char*>> ps = {})
{
    auto x = CGlobalFunction::Create(name, name, fn);
    x->flags = {.isNative = true, .isStatic = true};
    for (auto& p : ps) x->AddParam(p.first, p.second);
    if (ret) x->SetReturnType(ret);
    auto* rtti = CRTTISystem::Get(); rtti->RegisterFunction(x);
    if (rtti->GetFunction(name) != x) ncs::Log("%s could not be registered", name); else g_functions++;
}
static void Types()
{
    Reg("NCS_Open", &NOpen, nullptr, {{"String", "q"}});
    Reg("NCS_Stop", &NStop, nullptr);
    Reg("NCS_Pause", &NPause, nullptr, {{"Bool", "on"}});
    Reg("NCS_Seek", &NSeek, nullptr, {{"Float", "s"}});
    Reg("NCS_Spatial", &NSpatial, nullptr, {{"Float", "l"}, {"Float", "r"}, {"Float", "clarity"}});
    Reg("NCS_Skip", &NSkip, nullptr, {{"Int32", "by"}});
    Reg("NCS_SetLoop", &NSetLoop, nullptr, {{"Int32", "mode"}});
    Reg("NCS_SetMarks", &NMarks, nullptr, {{"Float", "a"}, {"Float", "b"}});
    Reg("NCS_LoopMode", &NLoop, "Int32");
    Reg("NCS_MarkA", &NMarkA, "Float");
    Reg("NCS_MarkB", &NMarkB, "Float");
    Reg("NCS_ListAt", &NListAt, "Int32");
    Reg("NCS_ListCount", &NListCount, "Int32");
    Reg("NCS_Ready", &NReady, "Bool");
    Reg("NCS_State", &NState, "Int32");
    Reg("NCS_Title", &NTitle, "String");
    Reg("NCS_Detail", &NDetail, "String");
    Reg("NCS_Position", &NPos, "Float");
    Reg("NCS_Duration", &NDur, "Float");
    Reg("NCS_Live", &NLive, "Bool");
    Reg("NCS_Copied", &NCopied, "String");
    Reg("NCS_Find", &NFind, "Bool", {{"String", "words"}});
    Reg("NCS_Finding", &NFinding, "Int32");
    Reg("NCS_Glass", &NGlass, nullptr, {{"Int32", "i"}, {"Float", "x"}, {"Float", "y"}, {"Float", "w"}, {"Float", "h"}, {"Float", "r"}, {"Float", "light"}});
    Reg("NCS_GlassShow", &NGlassShow, nullptr, {{"Bool", "on"}, {"Bool", "shade"}});
    Reg("NCS_Tint", &NTint, nullptr, {{"Float", "hue"}, {"Float", "strength"}, {"Bool", "on"}});
    Reg("NCS_Wheel", &NWheel, nullptr, {{"Bool", "on"}, {"Float", "x"}, {"Float", "y"}, {"Float", "r"}});
    Reg("NCS_Rest", &NRest, nullptr, {});
    Reg("NCS_Wave", &NWave, nullptr, {{"Float", "y"}});
    Reg("NCS_Card", &NCard, nullptr, {{"Bool", "on"}});
    Reg("NCS_Browse", &NBrowse, nullptr, {{"Bool", "on"}, {"Float", "x"}, {"Float", "y"}, {"Float", "w"}, {"Float", "h"}, {"Float", "pitch"}});
    Reg("NCS_Prefs", &NPrefs, nullptr, {{"Int32", "cap"}, {"Bool", "next"}, {"Int32", "tongue"}});
    Reg("NCS_SignIn", &NSignIn, nullptr, {{"Int32", "browser"}});
    Reg("NCS_SignInPage", &NSignInPage, "Int32", {{"Int32", "prefer"}});
    Reg("NCS_Pad", &NPad, nullptr, {{"Bool", "pad"}});
    Reg("NCS_Hover", &NHover, nullptr, {{"Int32", "row"}});
    Reg("NCS_FindEnd", &NFindEnd, nullptr);
    Reg("NCS_Font", &NFont, "Int32", {{"String", "text"}});
    Reg("NCS_Cut", &NCut, "String", {{"String", "text"}, {"Int32", "most"}});
    Reg("NCS_Found", &NFound, "String", {{"Int32", "i"}, {"Int32", "part"}});
    Reg("NCS_SetSpeed", &NSetSpeed, nullptr, {{"Float", "x"}});
    Reg("NCS_Speed", &NSpeed, "Float");
    Reg("NCS_Shape", &NShape, nullptr, {{"Float", "wide"}});
    Reg("NCS_SetQuality", &NSetQuality, nullptr, {{"Int32", "height"}});
    Reg("NCS_Quality", &NQuality, "Int32");
    Reg("NCS_SetCaptions", &NSetCaptions, nullptr, {{"Bool", "on"}});
    Reg("NCS_Caption", &NCaption, "String");
    Reg("NCS_Got", &NGot, "Int32", {{"Int32", "what"}});
    Reg("NCS_City", &NCity, "Bool", {{"entEntityID", "id"}});
    Reg("NCS_Frames", &NFrames, "Int32");
    ncs::Log("%d functions registered", g_functions);
}

// RED4ext.SDK must match the game's structures: revision f9ad5334 is the last one before the patch 2.5 layouts, so it fits 2.31.
static_assert(sizeof(Callback<void (*)()>) == 0x28 && offsetof(CGlobalFunction, regIndex) == 0xB0, "this SDK revision is not for game 2.31");

RED4EXT_C_EXPORT bool RED4EXT_CALL Main(v1::PluginHandle, v1::EMainReason why, const v1::Sdk*)
{
    if (why == v1::EMainReason::Load)
    {
        wchar_t p[1024]; GetModuleFileNameW(g_self, p, 1024); *wcsrchr(p, L'\\') = 0;
        ncs::Start(p); g_ready = ncs::HookBink(GetModuleHandleW(nullptr));
        CRTTISystem::Get()->AddPostRegisterCallback(Types);
    }
    else ncs::Shutdown();
    return true;
}
RED4EXT_C_EXPORT void RED4EXT_CALL Query(v1::PluginInfo* i)
{
    i->name = L"CyberTube"; i->author = L"CyberTube"; i->version = RED4EXT_V1_SEMVER(0, 3, 3);
    i->runtime = RED4EXT_V1_RUNTIME_VERSION_LATEST; i->sdk = RED4EXT_V1_SDK_VERSION_CURRENT;
}
RED4EXT_C_EXPORT uint32_t RED4EXT_CALL Supports() { return RED4EXT_API_VERSION_1; }

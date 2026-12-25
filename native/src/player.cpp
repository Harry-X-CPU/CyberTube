#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "player.hpp"
#include "fonts.hpp"
#include "bink_hook.hpp"
#include <windows.h>
#include <shellapi.h>
#include <xaudio2.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdarg>
#include <climits>
#include <cstdio>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

namespace ncs
{
using Clock = std::chrono::steady_clock;
static double Now() { return std::chrono::duration<double>(Clock::now().time_since_epoch()).count(); }
constexpr int kRate = 48000, kChunk = 4800, kFrameBytes = kW * kH * 3 / 2, kRing = 18, kMaxQueued = 12;

static std::wstring g_dir;
static HANDLE g_job = nullptr;
// Nothing that goes wrong in here may take the game down with it: built with /EHa, this catches everything, damaged memory included.
template <class F> static bool Safe(const char* what, F f) { try { f(); return true; } catch (...) { static std::atomic<int> n; if (n++ < 20) try { Log("caught a failure in: %s", what); } catch (...) {} return false; } }
static std::mutex g_logLock;

// players post this file in public: no link, no video name (yt-dlp writes "[youtube] <id>:") and no folder ever goes into it
static std::string Clean(std::string s)
{
    for (size_t i = 0; (i = s.find("://", i)) != std::string::npos;) {
        size_t a = i, e = i; while (a > 0 && isalnum((unsigned char)s[a - 1])) a--;
        while (e < s.size() && !strchr(" \t\r\n\"'<>", s[e])) e++;
        s.replace(a, e - a, "(link)"); i = a + 6;
    }
    for (size_t i = 0; (i = s.find("] ", i)) != std::string::npos; i += 2) {
        size_t e = i + 2; while (e < s.size() && (isalnum((unsigned char)s[e]) || s[e] == '-' || s[e] == '_')) e++;
        if (e > i + 2 && e < s.size() && s[e] == ':') s.replace(i + 2, e - i - 2, "(video)");
    }
    for (size_t i = 1; i + 1 < s.size(); i++) {          // a folder can hold the player's Windows name: gone up to the closing quote or the end of the line
        if (s[i] != ':' || (s[i + 1] != '\\' && s[i + 1] != '/') || !isalpha((unsigned char)s[i - 1]) || (i > 1 && isalnum((unsigned char)s[i - 2]))) continue;
        size_t e = i; while (e < s.size() && !strchr("\r\n\"<>|", s[e])) e++;
        s.replace(i - 1, e - i + 1, "(folder)"); i += 6;
    }
    return s;
}

void Log(const char* fmt, ...)
{
    std::lock_guard l(g_logLock);
    static bool fresh = true;
    FILE* f = _wfopen((g_dir + L"\\CyberTube.log").c_str(), fresh ? L"w" : L"a");
    if (!f) return;
    fresh = false;
    SYSTEMTIME t; GetLocalTime(&t);
    fprintf(f, "%02d:%02d:%02d.%03d ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    char b[2048]; va_list a; va_start(a, fmt); vsnprintf(b, sizeof b, fmt, a); va_end(a);
    fputs(Clean(b).c_str(), f); fputc('\n', f); fclose(f);
}

static std::wstring Wide(const std::string& s)
{
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, 0); MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), n); return w;
}

// tools\ next to the plugin first, then PATH
static std::wstring FindTool(const wchar_t* exe)
{
    std::wstring own = g_dir + L"\\tools\\" + exe;
    if (GetFileAttributesW(own.c_str()) != INVALID_FILE_ATTRIBUTES) return own;
    wchar_t b[2048]; return SearchPathW(nullptr, exe, nullptr, 2048, b, nullptr) ? b : L"";
}

struct Proc
{
    HANDLE h = nullptr, out = nullptr, err = nullptr, job = nullptr;      // job: this helper and everything it starts itself (yt-dlp.exe runs a second copy)
    bool Run(std::wstring cmd, bool wantErr, const wchar_t* errFile = nullptr)
    {
        SECURITY_ATTRIBUTES sa{sizeof sa, nullptr, TRUE};
        HANDLE outW = nullptr, errW = nullptr;
        HANDLE nul = CreateFileW(L"NUL", GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_EXISTING, 0, nullptr);
        CreatePipe(&out, &outW, &sa, 1 << 20); SetHandleInformation(out, HANDLE_FLAG_INHERIT, 0);
        if (wantErr) { CreatePipe(&err, &errW, &sa, 1 << 16); SetHandleInformation(err, HANDLE_FLAG_INHERIT, 0); }
        else if (errFile) { errW = CreateFileW((g_dir + L"\\" + errFile).c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, CREATE_ALWAYS, 0, nullptr); if (errW == INVALID_HANDLE_VALUE) errW = nullptr; }
        // only these handles go to the child, never the game's own
        HANDLE list[3] = {nul, outW, errW}; SIZE_T sz = 0;
        InitializeProcThreadAttributeList(nullptr, 1, 0, &sz); std::vector<char> mem(sz);
        STARTUPINFOEXW si{}; si.StartupInfo.cb = sizeof si; si.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)mem.data();
        InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &sz);
        UpdateProcThreadAttribute(si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, list, (errW ? 3 : 2) * sizeof(HANDLE), nullptr, nullptr);
        si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
        si.StartupInfo.hStdInput = nul; si.StartupInfo.hStdOutput = outW; si.StartupInfo.hStdError = errW ? errW : nul;
        PROCESS_INFORMATION pi{};
        BOOL ok = CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, TRUE,
            CREATE_NO_WINDOW | CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT | BELOW_NORMAL_PRIORITY_CLASS, nullptr, nullptr, &si.StartupInfo, &pi);
        if (ok) { AssignProcessToJobObject(g_job, pi.hProcess); job = CreateJobObjectW(nullptr, nullptr); if (job && !AssignProcessToJobObject(job, pi.hProcess)) { CloseHandle(job); job = nullptr; } ResumeThread(pi.hThread); CloseHandle(pi.hThread); h = pi.hProcess; }
        else Log("could not start process, error %lu", GetLastError());
        DeleteProcThreadAttributeList(si.lpAttributeList);
        CloseHandle(outW); if (errW) CloseHandle(errW); CloseHandle(nul);
        return ok;
    }
    void Kill() { if (job) TerminateJobObject(job, 1); if (h) TerminateProcess(h, 1); }
    ~Proc() { Kill(); for (HANDLE x : {h, out, err, job}) if (x) CloseHandle(x); }
};

static bool ReadAll(HANDLE h, uint8_t* p, size_t n, size_t* got = nullptr)
{
    size_t d = 0; DWORD r = 0;
    while (d < n && ReadFile(h, p + d, (DWORD)std::min<size_t>(n - d, 1 << 20), &r, nullptr) && r) d += r;
    if (got) *got = d;
    return d == n;
}

struct Pic { int h = 0, fps = 0; std::string url; };
struct Source { std::string title, by, video, audio, agent, referer, page, query, words; bool hls = false; double dur = 0, fps = 30; bool live = false; int height = 0, asked = 0, sign = 0; std::vector<Pic> pics; std::vector<int> sizes; };   // height and sizes are names like 1080 for 1080p, sizes the best first   // words = link to the captions

struct Session
{
    float shape = 16 / 9.f;
    Source src; double start = 0, fps = 30, speed = 1;
    Proc pv, pa; std::thread tv, ta;
    std::atomic<bool> quit{false}, vEnd{false}, aEnd{false}, gotAudio{false};
    // pictures
    std::mutex m; std::condition_variable cv;
    std::vector<std::vector<uint8_t>> ring; int64_t made = 0, shown = -1; // frame numbers; `shown` stays readable until passed
    // sound
    IXAudio2SourceVoice* voice = nullptr; std::vector<std::vector<float>> pcm;
    bool running = false; double wall = 0, wallBase = 0;                    // clock without a sound track
    std::atomic<double> clock{0};
    ~Session()
    {
        quit = true; pv.Kill(); pa.Kill(); cv.notify_all();
        if (tv.joinable()) tv.join();
        if (ta.joinable()) ta.join();
        if (voice) voice->DestroyVoice();
    }
    // drops pictures that are over; call with m held
    void Advance()
    {
        int64_t want = (int64_t)((clock - start) * fps + 0.25);
        int64_t to = std::min(want, made - 1);
        if (to > shown) { shown = to; cv.notify_all(); }
        if (shown < 0 && made > 0) shown = 0;
    }
};

struct Cmd { enum K { kOpen, kStop, kSeek, kSkip, kRest } k; std::string text; double at = 0; };
static std::mutex g_m; static std::condition_variable g_cv; static std::deque<Cmd> g_cmds;
static Status g_status;
static std::mutex g_sm; static std::shared_ptr<Session> g_s;
static std::atomic<bool> g_quit{false}, g_paused{false}, g_watchdog{true};
static std::atomic<float> g_l{0}, g_r{0}, g_clear{1};
static std::atomic<double> g_beat{0};
static std::thread g_thread;
static std::atomic<float> g_speed{1}; static std::atomic<double> g_speedAt{0}; static std::atomic<int> g_quality{0}, g_auto{1080}; static std::atomic<bool> g_words{false};
struct Cue { double a, b; std::string text; }; static std::vector<Cue> g_cues; static int g_no = 0, g_capt = 0, g_height = 0, g_fps = 0; static std::vector<int> g_sizes;      // all under g_m
static std::vector<uint8_t> g_hold;                                       // under g_sm: the last picture, shown while a seek or a new setting opens the video again
static std::atomic<int> g_loop{0}; static std::atomic<double> g_a{-1}, g_b{-1};
static IXAudio2* g_xa = nullptr; static IXAudio2MasteringVoice* g_master = nullptr;

static bool Pending() { std::lock_guard l(g_m); return !g_cmds.empty() || g_quit; }
static void Set(int st, const char* detail = nullptr) { std::lock_guard l(g_m); g_status.state = st; if (detail) g_status.detail = detail; }

static bool EnsureAudio()
{
    if (g_master) return true;
    HMODULE x = LoadLibraryExW(L"xaudio2_9.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    auto create = x ? (HRESULT(__stdcall*)(IXAudio2**, UINT32, XAUDIO2_PROCESSOR))GetProcAddress(x, "XAudio2Create") : nullptr;
    if (!g_xa && (!create || FAILED(create(&g_xa, 0, XAUDIO2_DEFAULT_PROCESSOR)))) return false;
    return SUCCEEDED(g_xa->CreateMasteringVoice(&g_master, 2, kRate, 0, nullptr, nullptr, AudioCategory_GameMedia));
}

// A link must be plain http(s) without anything that could end the quoted argument; words become a YouTube search.
static bool CleanQuery(std::string s, std::string& out)
{
    while (!s.empty() && (unsigned char)s.front() <= ' ') s.erase(0, 1);
    while (!s.empty() && (unsigned char)s.back() <= ' ') s.pop_back();
    if (s.empty() || s.size() > 1500) return false;
    for (char& c : s) if (c == '"' || c == '\\' || (unsigned char)c < ' ') c = ' ';
    std::string low = s; std::transform(low.begin(), low.end(), low.begin(), [](unsigned char c) { return (char)tolower(c); });
    bool http = low.rfind("https://", 0) == 0 || low.rfind("http://", 0) == 0;
    if (http) { if (s.find(' ') != std::string::npos) return false; out = s; return true; }
    if (low.find("://") != std::string::npos) return false;
    for (const char* host : {"www.", "youtube.com/", "m.youtube.com/", "youtu.be/", "twitch.tv/", "vimeo.com/"})
        if (low.rfind(host, 0) == 0 && s.find(' ') == std::string::npos) { out = "https://" + s; return true; }
    out = "ytsearch1:" + s; return true;
}

static const char* const kAge = "This video is age restricted"; static const char* const kBot = "YouTube is not letting this connection play videos right now";
static std::string Friendly(const std::string& e)
{
    auto has = [&](const char* k) { return e.find(k) != std::string::npos; };
    if (has("cookies database") || has("cookie database") || has("decrypt") || has("DPAPI") || has("Failed to load cookies")) return "Could not use the sign-in from this browser";
    if (has("Private video")) return "This video is private";
    if (has("playlist does not exist")) return "This playlist does not exist or is private";
    if (has("members-only") || has("channel's members") || has("Join this channel")) return "Only for members of this channel";
    if (has("confirm your age")) return kAge;
    if (has("not a bot")) return kBot;
    if (has("available in your country") || has("blocked it")) return "Not available in this region";
    if (has("unavailable") || has("not available")) return "Video unavailable";
    if (has("Unsupported URL")) return "This site is not supported";
    if (has("getaddrinfo") || has("resolve") || has("timed out")) return "No connection";
    if (has("begin in") || has("Premieres")) return "This stream has not started yet";
    return "Could not open this link";
}

static std::string Json(const std::string& l, const char* key) // one plain string value; anything odd is dropped
{
    std::string k = std::string("\"") + key + "\": \""; size_t a = l.find(k); if (a == std::string::npos) return "";
    a += k.size(); size_t e = l.find('"', a); std::string v = e == std::string::npos ? "" : l.substr(a, e - a);
    return v.find_first_of("\\\r\n") == std::string::npos ? v : "";
}

// The player's own YouTube sign-in, only when they chose to on the TV or in the mod's settings, and only for a video that is refused without one.
// yt-dlp reads it from the browser itself and sends it to the video's site alone; it is never stored or logged here.
static std::atomic<int> g_sign{0};
void SignIn(int browser) { g_sign = browser >= 0 && browser <= 5 ? browser : 0; }
// V's player signs in there, by hand; nothing of it passes through here. prefer -1: Firefox or nothing
int SignInPage(int prefer, bool open)
{
    static const wchar_t* const kExe[] = {L"", L"firefox.exe", L"msedge.exe", L"chrome.exe", L"brave.exe", L"opera.exe"};
    auto where = [&](int i) {
        std::wstring k = std::wstring(L"SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\App Paths\\") + kExe[i]; wchar_t b[1024];
        for (HKEY r : {HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE}) { DWORD n = sizeof b; if (RegGetValueW(r, k.c_str(), nullptr, RRF_RT_REG_SZ, nullptr, b, &n) == ERROR_SUCCESS && GetFileAttributesW(b) != INVALID_FILE_ATTRIBUTES) return std::wstring(b); }
        return std::wstring(); };
    for (int i : {prefer, 1, 4, 3, 5, 2})
    {
        if (prefer == -1 && i != 1) continue;
        if (i < 1 || i > 5) continue; std::wstring p = where(i); if (p.empty()) continue;
        if (open) { ShellExecuteW(nullptr, L"open", p.c_str(), L"https://www.youtube.com/", nullptr, SW_SHOWNORMAL); Log("sign-in page opened in browser %d", i); }
        return i;
    }
    return 0;
}
static std::atomic<float> g_shape{16 / 9.f};                                                 // width to height of the TV the picture is on: a wide set stretches it, so it is drawn narrower
static float Pull() { return g_shape * kH / kW; }                                               // how much wider than high one pixel ends up
void Shape(float a) { if (a > .3f && a < 5) g_shape = std::fabs(a * kH / kW - 1) < .04f ? kW / (float)kH : a; }
static std::atomic<int> g_cap{1080}, g_tongue{0}; static std::atomic<bool> g_next{true};      // from Mod Settings
static const char* const kTongues[] = {"en", "es", "fr", "de", "it", "pt", "pl", "nl", "tr", "ru"};
void Prefs(int cap, bool next, int tongue) { g_cap = std::clamp(cap, 480, 1080); g_next = next; g_tongue = tongue >= 0 && tongue < 10 ? tongue : 0; }
static int Target() { int q = g_quality; return q > 0 ? q : std::min(g_auto.load(), g_cap.load()); }
static std::string CaptionLink(const std::string& l)      // the chosen language, else English; written captions come before automatic ones
{
    std::string best; int least = 999, i = 0;
    const std::string t = std::string("\"") + kTongues[g_tongue];
    for (const std::string& k : {t + "\": {", t + "-", std::string("\"en\": {"), std::string("\"en-US\": {"), std::string("\"en-GB\": {"), std::string("\"en-orig\": {")})
    {
        i++; for (size_t a = l.find(k); a != std::string::npos; a = l.find(k, a + 1))
        {
        std::string u = Json(l.substr(a, l.find('}', a) - a), "url"); if (u.rfind("https://", 0) != 0 || u.find('"') != std::string::npos || u.find("tlang=") != std::string::npos) continue;       // YouTube refuses to hand out its translations
        int rank = i + (i > 2 ? 50 : 0) + (u.find("kind=asr") != std::string::npos ? 10 : 0); if (rank < least) { least = rank; best = u; }
        }
    }
    return best;
}
// what people call a picture this big: a wide film of 1920 x 804 is 1080p, and so is an upright one of 1080 x 1920
static int Named(int w, int h)
{
    int n = w > 0 && w < h ? w : std::max(h, (w * 9 + 8) / 16);
    for (int k : {144, 240, 360, 480, 720, 1080, 1440, 2160}) if (std::abs(n - k) * 100 <= k * 3) return k;
    return n;
}
// every size of the picture comes with the first answer, so choosing another one asks the site nothing
static void Sizes(const std::string& l, Source& s)
{
    std::vector<int> any, ours; auto& v = s.pics;
    for (size_t i = 0; (i = l.find('{', i)) != std::string::npos;)
    {
        size_t e = l.find('}', i); if (e == std::string::npos) break; std::string o = l.substr(i, e - i); i = e;
        auto num = [&](const char* k) { size_t a = o.find(k); return a == std::string::npos ? 0 : (int)(atof(o.c_str() + a + strlen(k)) + .5); };
        int h = num("\"height\": "); std::string codec = Json(o, "vcodec"); if (h <= 0 || codec == "none") continue;
        Pic p{Named(num("\"width\": "), h), num("\"fps\": "), Json(o, "url")}; if (p.h > kH) continue; any.push_back(p.h);
        if (p.url.rfind("http", 0) == 0 && codec.rfind("avc1", 0) == 0 && (Json(o, "protocol").rfind("m3u8", 0) == 0) == s.hls) { v.push_back(p); ours.push_back(p.h); }
    }
    s.sizes = ours.empty() ? any : ours; if (s.sizes.empty() && s.height > 0) s.sizes.push_back(s.height);
    std::sort(s.sizes.rbegin(), s.sizes.rend()); s.sizes.erase(std::unique(s.sizes.begin(), s.sizes.end()), s.sizes.end());
}
static bool Size(Source& s, int need)
{
    const Pic* b = nullptr; for (auto& p : s.pics) if (p.h <= need && (!b || p.h > b->h || (p.h == b->h && p.fps >= b->fps))) b = &p;      // the site lists the better one of two alike last
    if (!b) return false; s.video = b->url; s.height = b->h; if (b->fps >= 5) s.fps = std::min(b->fps, 60); return true;
}
// links stay good for hours: a video that was opened before starts again without asking. Never kept on disk.
struct Kept { Source s; double at; }; static std::vector<Kept> g_kept;     // control thread only
static void Forget(const std::string& q) { std::erase_if(g_kept, [&](auto& k) { return k.s.query == q; }); }
static bool Resolve(const std::string& query, Source& s, std::string& why, int sign = 0)
{
    if (query.starts_with("https://refused.invalid/"))          // lets the TV's message be tried without asking YouTube (.invalid never exists); ".../once" is let through the second time
    {
        static int asked = 0; for (int i = 0; i < 15 && !Pending(); i++) Sleep(100);
        if (query.ends_with("/once") && ++asked % 2 == 0) return Resolve("https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8", s, why);
        if (query.ends_with("/tool")) { why = "yt-dlp.exe is missing"; return false; }
        why = kBot; return false;
    }
    static const wchar_t* const kBrowsers[] = {L"", L"firefox", L"edge", L"chrome", L"brave", L"opera"};
    std::wstring yt = FindTool(L"yt-dlp.exe"), js = FindTool(L"qjs.exe");
    if (yt.empty()) { why = "yt-dlp.exe is missing"; return false; }
    if (FindTool(L"ffmpeg.exe").empty()) { why = "ffmpeg.exe is missing"; return false; }
    Proc p; s.query = query; s.sign = sign; s.asked = Target(); const std::wstring h = L"[height<=" + std::to_wstring(s.asked) + L"]";
    std::wstring cmd = L"\"" + yt + L"\" --ignore-config --no-playlist --playlist-items 1 --no-warnings --encoding utf-8 --socket-timeout 15"
        L" --write-subs --write-auto-subs --sub-langs " + (g_tongue ? Wide(std::string(kTongues[g_tongue]) + "," + kTongues[g_tongue] + "-(orig|[A-Z0-9]+),") : L"") + L"en,en-US,en-GB,en-orig --sub-format srv1/vtt/best"                       // only their links: nothing is written while printing
        L" -f \"bv*[protocol^=m3u8]" + h + L"[vcodec^=avc1]+ba[protocol^=m3u8]/b[protocol^=m3u8]" + h + L"/bv*" + h + L"[vcodec^=avc1]+ba/bv*" + h + L"+ba/b" + h + L"/bv*+ba/b\"" // HLS first: plain files are slowed down
        L" --print \"Q:%(height|0)s %(width|0)s\" --print \"C:%(requested_subtitles|)j\" --print \"V:%(formats.:.{height,width,fps,vcodec,protocol,url})j\""
        L" --print \"P:%(requested_formats.0.protocol,protocol|)s\" --print \"H:%(requested_formats.0.http_headers,http_headers|)j\""
        L" --print \"T:%(title)s\" --print \"W:%(webpage_url|)s\" --print \"B:%(uploader,channel|)s\" --print \"D:%(duration|0)s\" --print \"L:%(is_live|False)s\" --print \"F:%(fps|30)s\" --print urls"
        + (!sign || js.empty() ? L"" : L" --no-js-runtimes --js-runtimes \"quickjs:" + js + L"\"")          // YouTube hands signed-in players a riddle in JavaScript; everybody else starts faster without
        + (sign ? std::wstring(L" --cookies-from-browser ") + kBrowsers[sign] : L"")
        + L" -- \"" + Wide(query) + L"\"";
    if (!p.Run(cmd, true)) { why = "yt-dlp could not start"; return false; }
    std::string text, err, all; double t0 = Now();
    auto drain = [](HANDLE h, std::string& to) { DWORD n = 0; char b[4096]; while (PeekNamedPipe(h, nullptr, 0, nullptr, &n, nullptr) && n) { DWORD r = 0; if (!ReadFile(h, b, std::min<DWORD>(n, sizeof b), &r, nullptr) || !r) break; to.append(b, r); } };
    for (;;)
    {
        bool over = WaitForSingleObject(p.h, 30) == WAIT_OBJECT_0;
        drain(p.out, text); drain(p.err, err);
        if (over) break;
        if (Pending()) return false;
        if (Now() - t0 > 60) { why = "The link took too long to answer"; return false; }
    }
    for (size_t i = 0; i < text.size();)
    {
        size_t e = text.find('\n', i); if (e == std::string::npos) e = text.size();
        std::string l = text.substr(i, e - i); i = e + 1;
        while (!l.empty() && l.back() == '\r') l.pop_back();
        if (l.rfind("T:", 0) == 0) s.title = l.substr(2);
        else if (l.rfind("B:", 0) == 0) s.by = l.substr(2);
        else if (l.rfind("D:", 0) == 0) s.dur = atof(l.c_str() + 2);
        else if (l.rfind("L:", 0) == 0) s.live = l == "L:True";
        else if (l.rfind("F:", 0) == 0) { double f = atof(l.c_str() + 2); if (f >= 5) s.fps = std::min(f, 60.0); }
        else if (l.rfind("W:", 0) == 0) s.page = l.rfind("W:https://", 0) == 0 ? l.substr(2) : "";
        else if (l.rfind("Q:", 0) == 0) { int h = 0, w = 0; sscanf_s(l.c_str() + 2, "%d %d", &h, &w); s.height = std::min(Named(w, h), kH); }
        else if (l.rfind("C:", 0) == 0) s.words = CaptionLink(l);
        else if (l.rfind("V:", 0) == 0) all = l;
        else if (l.rfind("P:", 0) == 0) s.hls = l.find("m3u8") != std::string::npos;
        else if (l.rfind("H:", 0) == 0) { s.agent = Json(l, "User-Agent"); s.referer = Json(l, "Referer"); }
        else if (l.rfind("http", 0) == 0 && l.find('"') == std::string::npos) (s.video.empty() ? s.video : s.audio) = l;
    }
    if (s.video.empty()) { Log("yt-dlp: %.600s", err.c_str()); why = Friendly(err); return false; }
    if (s.audio.empty()) s.audio = s.video;
    if (s.live) s.dur = 0;
    Sizes(all, s);
    int best = 0; for (auto& p : s.pics) if (p.h <= s.asked) best = std::max(best, p.h);
    if (best && best != s.height) Size(s, s.asked);          // yt-dlp goes by the height alone: wrong for wide and upright pictures
    if (!s.live) { Forget(query); if (g_kept.size() > 30) g_kept.erase(g_kept.begin()); g_kept.push_back({s, Now()}); }
    return true;
}

// a YouTube playlist: every video in it, without opening them. `first` is the one the link points at.
struct Item { std::string id, title; };
static bool IsList(const std::string& q)
{
    size_t h = q.find("://"); if (h == std::string::npos) return false; h += 3;
    std::string host = q.substr(h, q.find('/', h) - h); std::transform(host.begin(), host.end(), host.begin(), [](unsigned char c) { return (char)tolower(c); });
    return (host == "youtu.be" || host == "youtube.com" || host.ends_with(".youtube.com")) && (q.find("?list=") != std::string::npos || q.find("&list=") != std::string::npos);
}
static bool GoodId(const std::string& s) { return s.size() == 11 && s.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-") == std::string::npos; }
static std::vector<Item> ReadList(const std::string& q, std::string& name, int& first)
{
    std::vector<Item> v; first = 0; Proc p;
    std::wstring cmd = L"\"" + FindTool(L"yt-dlp.exe") + L"\" --ignore-config --yes-playlist --flat-playlist --playlist-end 300 --no-warnings --encoding utf-8 --socket-timeout 15"
        L" --print \"I:%(id)s %(title)s\" --print \"N:%(playlist_title|)s\" -- \"" + Wide(q) + L"\"";
    if (!p.Run(cmd, false)) return v;
    std::string text; double t0 = Now();
    for (;;)
    {
        bool over = WaitForSingleObject(p.h, 30) == WAIT_OBJECT_0; DWORD n = 0, r = 0; char b[4096];
        while (PeekNamedPipe(p.out, nullptr, 0, nullptr, &n, nullptr) && n && ReadFile(p.out, b, std::min<DWORD>(n, sizeof b), &r, nullptr) && r) text.append(b, r);
        if (over || Pending() || Now() - t0 > 40) break;
    }
    for (size_t i = 0; i < text.size();)
    {
        size_t e = text.find('\n', i); if (e == std::string::npos) e = text.size();
        std::string l = text.substr(i, e - i); i = e + 1; while (!l.empty() && l.back() == '\r') l.pop_back();
        if (l.rfind("N:", 0) == 0) name = l.substr(2);
        else if (l.size() > 14 && l.rfind("I:", 0) == 0 && l[13] == ' ' && GoodId(l.substr(2, 11)) && l.find("[Private video]") == std::string::npos && l.find("[Deleted video]") == std::string::npos) v.push_back({l.substr(2, 11), l.substr(14)});
    }
    size_t at = q.find("v="); if (at == std::string::npos || (q[at - 1] != '?' && q[at - 1] != '&')) { at = q.find("youtu.be/"); if (at != std::string::npos) at += 7; }
    if (at != std::string::npos) for (size_t i = 0; i < v.size(); i++) if (q.compare(at + 2, 11, v[i].id) == 0) { first = (int)i; break; }
    return v;
}

// what the game's font can draw: emoji and symbols go, and so do characters of other scripts when enough of the title is left without them
// The game has no font that knows every script, so each text gets the one that draws most of it: 0 the player's own, 1 Latin, Greek, Cyrillic, Arabic and Hebrew, 2 Korean, 3 and 4 Chinese, 5 Thai
template <size_t N> static bool Has(const uint16_t (&k)[N], unsigned u)
{
    size_t lo = 0, hi = N / 2; while (lo < hi) { size_t m = (lo + hi) / 2; if (u > k[m * 2 + 1]) lo = m + 1; else hi = m; } return lo < N / 2 && u >= k[lo * 2];
}
static bool Draws(int font, unsigned u)
{
    if (u <= 32) return true;
    switch (font) { case 0: return Has(kMgen, u); case 1: return Has(kArial, u); case 2: return Has(kKbiz, u); case 3: return Has(kJing, u); case 4: return Has(kJingB5, u); default: return Has(kThai, u); }
}
static unsigned Letter(const std::string& s, size_t& i)          // the character at i, and on to the next
{
    unsigned char c = s[i++]; int n = c < 0xC0 ? 0 : c < 0xE0 ? 1 : c < 0xF0 ? 2 : 3; unsigned u = n == 0 ? c : c & (0x3F >> n);
    for (; n > 0 && i < s.size() && ((unsigned char)s[i] & 0xC0) == 0x80; n--) u = u << 6 | (s[i++] & 63);
    return u;
}
int Font(const std::string& s)
{
    int best = 0, least = INT_MAX;
    for (int f = 0; f < 6 && least > 0; f++) { int no = 0; for (size_t i = 0; i < s.size();) no += !Draws(f, Letter(s, i)); if (no < least) { least = no; best = f; } }
    return best;
}
std::string Cut(const std::string& s, int most)                  // no wider than this many Latin letters; the letters of East Asia count for two
{
    double w = 0; size_t end = 0; bool fits = true;
    for (size_t i = 0; i < s.size();) { unsigned u = Letter(s, i); w += u >= 0x1100 && u < 0xFFE0 && (u < 0x1200 || u >= 0x2E80) ? 1.9 : 1; if (w <= most - 2) end = i; if (w > most) { fits = false; break; } }
    return fits ? s : s.substr(0, end) + "...";
}
std::string Tidy(const std::string& s, bool ends)
{
    std::string t;
    for (size_t i = 0; i < s.size();)
    {
        unsigned char c = s[i]; size_t n = c < 0x80 ? 1 : c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4; if (i + n > s.size()) break;
        unsigned u = n == 1 ? c : n == 2 ? (c & 31) << 6 | (s[i + 1] & 63) : n == 3 ? (c & 15) << 12 | (s[i + 1] & 63) << 6 | (s[i + 2] & 63) : 0x10000;
        if (n == 4) u = (c & 7) << 18 | (s[i + 1] & 63) << 12 | (s[i + 2] & 63) << 6 | (s[i + 3] & 63);
        std::string g = s.substr(i, n); i += n;
        // letters in disguise, as many titles use them: bold, script and small-capital forms become plain ones; dashes and quotes too
        static const std::pair<unsigned, char> kForms[] = {{0x1D00,'A'},{0x299,'B'},{0x1D04,'C'},{0x1D05,'D'},{0x1D07,'E'},{0xA730,'F'},{0x262,'G'},{0x29C,'H'},{0x26A,'I'},{0x1D0A,'J'},{0x1D0B,'K'},{0x29F,'L'},{0x1D0D,'M'},{0x274,'N'},
            {0x1D0F,'O'},{0x1D18,'P'},{0x280,'R'},{0xA731,'S'},{0x1D1B,'T'},{0x1D1C,'U'},{0x1D20,'V'},{0x1D21,'W'},{0x28F,'Y'},{0x1D22,'Z'},{0x269,'i'},{0x2018,'\''},{0x2019,'\''},{0x201C,'"'},{0x201D,'"'},{0x2022,'-'},{0x2502,'|'},{0xFF5C,'|'}};
        if (u >= 0x1D400 && u < 0x1D6A4) { unsigned k = (u - 0x1D400) % 52; g = (char)(k < 26 ? 'A' + k : 'a' + k - 26); u = 'a'; }
        else if (u >= 0x1D7CE && u < 0x1D800) { g = (char)('0' + (u - 0x1D7CE) % 10); u = '0'; }
        else if (u >= 0xFF01 && u < 0xFF5C) { g = (char)(u - 0xFEE0); u = (unsigned char)g[0]; }
        else if (u >= 0x2010 && u <= 0x2015) { g = "-"; u = '-'; }
        else for (auto& f : kForms) if (f.first == u) { g = f.second; u = (unsigned char)f.second; break; }
        bool any = false; for (int f = 0; f < 6; f++) any = any || Draws(f, u);
        if (u >= 0x300 && u < 0x370 || u >= 0x200B && u <= 0x200F || u >= 0xFE00 && u < 0xFE10) g = "";      // loose accents and invisible marks
        else if (!any || u >= 0x10000) g = " ";
        t += g;
    }
    std::string r;
    for (char c : t) if (c != ' ' || (!r.empty() && r.back() != ' ')) r += c;
    if (!ends) return r;
    while (!r.empty() && strchr(" -|:/", r.front())) r.erase(0, 1); while (!r.empty() && strchr(" -|:/", r.back())) r.pop_back();
    return r.empty() ? s : r;
}
// ---- searching by words: a short list to choose from. Runs on its own thread, a newer search replaces an older one.
struct Hit { std::string id, name, by, len; };
// thumbnails are painted into the picture itself, behind the TV's own text: 320x180, same colour layout as the video
constexpr int kTW = 320, kTH = 180, kHits = 5;
static std::mutex g_tm; static std::vector<uint8_t> g_thumb[kHits]; static int g_thumbs = 0;       // both under g_tm
static Browse g_browse;                                                                          // under g_tm
static int g_hover = -1;                                                                         // under g_tm
void Hover(int row) { std::lock_guard l(g_tm); g_hover = row; }
void SetBrowse(const Browse& b) { std::lock_guard l(g_tm); g_browse = b; }
static std::vector<Hit> g_hits; static std::atomic<int> g_find{0}, g_finding{0};      // g_hits under g_m; g_finding 0 nothing, 1 searching, 2 done
// a shared link can say where to start: t=90, t=90s, t=1m30s, t=1h2m3s, start=90. 0 = at the beginning
static double StartOf(const std::string& q)
{
    if (q.rfind("http", 0) != 0) return 0;
    for (const char* k : {"?t=", "&t=", "#t=", "?start=", "&start="})
    {
        size_t i = q.find(k); if (i == std::string::npos) continue;
        double all = 0, n = 0; bool any = false;
        for (i += strlen(k); i < q.size(); i++)
        {
            char c = q[i];
            if (c >= '0' && c <= '9') { n = n * 10 + (c - '0'); any = true; if (n > 1e6) return 0; }
            else if (c == 'h') { all += n * 3600; n = 0; } else if (c == 'm') { all += n * 60; n = 0; } else if (c == 's') { all += n; n = 0; }
            else break;
        }
        if (any) return all + n;
    }
    return 0;
}
bool Find(const std::string& words)
{
    std::string q; if (!CleanQuery(words, q) || q.rfind("ytsearch1:", 0) != 0) return false;           // a link: nothing to search
    q = "ytsearch12:" + q.substr(10); int me = ++g_find; g_finding = 1; { std::lock_guard l(g_m); g_hits.clear(); }
    return Safe("search", [&] { std::thread([q, me] { if (!Safe("search", [&] {
        Proc p; std::string text; double t0 = Now();
        std::wstring cmd = L"\"" + FindTool(L"yt-dlp.exe") + L"\" --ignore-config --flat-playlist --no-warnings --encoding utf-8 --socket-timeout 15"
            L" --print \"%(id)s\t%(duration_string|)s\t%(channel,uploader|)s\t%(title)s\" -- \"" + Wide(q) + L"\"";
        if (p.Run(cmd, false)) for (;;)
        {
            bool over = WaitForSingleObject(p.h, 30) == WAIT_OBJECT_0; DWORD n = 0, got = 0; char b[4096];
            while (PeekNamedPipe(p.out, nullptr, 0, nullptr, &n, nullptr) && n && ReadFile(p.out, b, std::min<DWORD>(n, sizeof b), &got, nullptr) && got) text.append(b, got);
            if (over || g_find != me || Now() - t0 > 30) break;
        }
        std::vector<Hit> v;
        for (size_t i = 0; i < text.size() && v.size() < kHits;)
        {
            size_t e = text.find('\n', i); if (e == std::string::npos) e = text.size(); std::string l = text.substr(i, e - i); i = e + 1; while (!l.empty() && l.back() == '\r') l.pop_back();
            size_t a = l.find('\t'), c = a == std::string::npos ? a : l.find('\t', a + 1), d = c == std::string::npos ? c : l.find('\t', c + 1);
            if (d != std::string::npos && a == 11 && GoodId(l.substr(0, 11))) v.push_back({l.substr(0, 11), l.substr(d + 1), l.substr(c + 1, d - c - 1), l.substr(a + 1, c - a - 1)});
        }
        std::lock_guard l(g_m); if (g_find != me) return;
        { std::lock_guard t(g_tm); for (auto& x : g_thumb) x.clear(); g_thumbs = (int)v.size(); }
        for (int i = 0; i < (int)v.size(); i++) std::thread([id = v[i].id, i, me] { Safe("thumbnail", [&] {
            Proc p; std::vector<uint8_t> pic(kTW * kTH * 3 / 2);
            std::wstring cmd = L"\"" + FindTool(L"ffmpeg.exe") + L"\" -nostdin -v error -protocol_whitelist http,https,tls,tcp,crypto,httpproxy -rw_timeout 8000000 -i \"https://i.ytimg.com/vi/"
                + Wide(id) + L"/mqdefault.jpg\" -frames:v 1 -vf scale=320:180:out_range=tv -f rawvideo -pix_fmt yuv420p -";
            if (g_find != me || !p.Run(cmd, false)) return;
            for (size_t have = 0; have < pic.size();)          // looks up while it waits: a closed search or a switched off TV ends it at once
            {
                bool over = WaitForSingleObject(p.h, 0) == WAIT_OBJECT_0; DWORD n = 0, got = 0;
                if (PeekNamedPipe(p.out, nullptr, 0, nullptr, &n, nullptr) && n) { if (!ReadFile(p.out, pic.data() + have, (DWORD)std::min<size_t>(n, pic.size() - have), &got, nullptr) || !got) return; have += got; }
                else if (over || g_find != me) return; else Sleep(15);
            }
            std::lock_guard t(g_tm); if (g_find == me) g_thumb[i] = std::move(pic);
        }); }).detach();
        g_hits = std::move(v); g_finding = 2; Log("search: %d results in %.1f s", (int)g_hits.size(), Now() - t0);
    }) && g_find == me) g_finding = 2; }).detach(); });
}
int Finding() { return g_finding; }
void FindEnd() { ++g_find; g_finding = 0; { std::lock_guard t(g_tm); g_thumbs = 0; for (auto& x : g_thumb) x.clear(); } std::lock_guard l(g_m); g_hits.clear(); }
std::string Found(int i, int part)
{
    std::lock_guard l(g_m); if (i < 0 || i >= (int)g_hits.size()) return {}; auto& h = g_hits[i];
    return part == 0 ? Tidy(h.name) : part == 1 ? Tidy(h.by) : part == 2 ? (h.len.empty() || h.len == "NA" ? "LIVE" : h.len) : "https://www.youtube.com/watch?v=" + h.id;
}

// captions: YouTube's plain list (<text start="1.2" dur="3">words</text>) or WebVTT
static std::string Plain(std::string s)
{
    std::string r; bool tag = false; for (char c : s) { if (c == '<') tag = true; else if (c == '>' && tag) tag = false; else if (!tag) r += c; }
    for (int k = 0; k < 2; k++) for (auto& e : {std::pair{"&#39;", "'"}, {"&quot;", "\""}, {"&nbsp;", " "}, {"&lt;", "<"}, {"&gt;", ">"}, {"&amp;", "&"}}) for (size_t a; (a = r.find(e.first)) != std::string::npos;) r.replace(a, strlen(e.first), e.second);
    std::string out; size_t line = 0;                       // at most 48 letters to a line
    for (size_t i = 0; i < r.size();)
    {
        size_t e = r.find_first_of(" \r\n\t", i); if (e == std::string::npos) e = r.size(); std::string w = r.substr(i, e - i); bool talk = w[0] == '-' && i && r[i - 1] == '\n'; i = e + 1; if (w.empty()) continue;
        if (!out.empty()) { if (talk || line + w.size() + 1 > 48) { out += '\n'; line = 0; } else { out += ' '; line++; } } out += w; line += w.size();
    }
    std::string done; for (size_t i = 0; i <= out.size() && !out.empty();) { size_t e = out.find('\n', i); if (e == std::string::npos) e = out.size(); if (i) done += '\n'; done += Tidy(out.substr(i, e - i), false); i = e + 1; }
    return done;
}
static std::vector<Cue> ReadCues(const std::string& t)
{
    std::vector<Cue> v; auto add = [&](double a, double b, const std::string& s) { std::string w = Plain(s); if (!w.empty() && b > a) v.push_back({a, b, w}); };
    for (size_t i = 0; (i = t.find("<text start=\"", i)) != std::string::npos;)
    {
        double a = atof(t.c_str() + i + 13); size_t g = t.find('>', i), d = t.find("dur=\"", i), e = t.find("</text>", i); if (g == std::string::npos || e == std::string::npos) break;
        add(a, a + (d < g ? atof(t.c_str() + d + 5) : 4), t.substr(g + 1, e - g - 1)); i = e;
    }
    auto when = [](const char* s) { double r = 0, p = 0; for (; *s && !strchr(" \r\n\t", *s);) { char* e; p = strtod(s, &e); if (e == s) break; r = r * 60 + p; s = e; if (*s == ':') s++; } return r; };
    if (v.empty()) for (size_t i = 0; (i = t.find(" --> ", i)) != std::string::npos;)
    {
        size_t l = t.rfind('\n', i); l = l == std::string::npos ? 0 : l + 1; size_t n = t.find('\n', i); if (n == std::string::npos) break; size_t e = std::min(t.find("\n\n", n), t.find("\n\r\n", n)); if (e == std::string::npos) e = t.size();
        add(when(t.c_str() + l), when(t.c_str() + i + 5), t.substr(n + 1, e > n ? e - n - 1 : 0)); i = n;
    }
    std::stable_sort(v.begin(), v.end(), [](const Cue& a, const Cue& b) { return a.a < b.a; });
    for (size_t i = 0; i + 1 < v.size(); i++) v[i].b = std::min(v[i].b, std::max(v[i + 1].a, v[i].a));
    return v;
}
static std::wstring Ffmpeg(const Source& s, const std::string& url, double at)
{
    wchar_t ss[40] = L""; if (at > 0.05 && !s.live) swprintf(ss, 40, L" -ss %.3f", at);
    // network only: a playlist from the internet can never make ffmpeg read local files
    return L"\"" + FindTool(L"ffmpeg.exe") + L"\" -nostdin -v error -protocol_whitelist http,https,tls,tcp,crypto,httpproxy"
        + (s.agent.empty() ? L"" : L" -user_agent \"" + Wide(s.agent) + L"\"") + (s.referer.empty() ? L"" : L" -referer \"" + Wide(s.referer) + L"\"")
        + (s.hls || s.live ? L"" : L" -reconnect 1 -reconnect_streamed 1 -reconnect_on_network_error 1 -reconnect_delay_max 5") + L" -threads 2" + ss + L" -i \"" + Wide(url) + L"\"";
}

static void VideoLoop(Session* s)
{
    while (!s->quit)
    {
        int64_t n;
        {
            std::unique_lock l(s->m);
            s->cv.wait(l, [&] { return s->quit || s->made - std::max<int64_t>(s->shown, 0) < kRing - 1; });
            if (s->quit) return;
            n = s->made;
        }
        if (!ReadAll(s->pv.out, s->ring[n % kRing].data(), kFrameBytes)) break;
        std::lock_guard l(s->m); s->made++;
    }
    s->vEnd = true;
}

static void AudioLoop(Session* s)
{
    size_t slot = 0;
    while (!s->quit)
    {
        XAUDIO2_VOICE_STATE st; s->voice->GetState(&st, XAUDIO2_VOICE_NOSAMPLESPLAYED);
        if (st.BuffersQueued >= kMaxQueued) { Sleep(10); continue; }
        auto& b = s->pcm[slot++ % s->pcm.size()]; size_t got = 0;
        bool full = ReadAll(s->pa.out, (uint8_t*)b.data(), b.size() * 4, &got);
        got -= got % 8;
        if (got) { XAUDIO2_BUFFER x{}; x.AudioBytes = (UINT32)got; x.pAudioData = (BYTE*)b.data(); s->voice->SubmitSourceBuffer(&x); s->gotAudio = true; }
        if (!full) break;
    }
    s->aEnd = true;
}

static std::shared_ptr<Session> Begin(const Source& src, double at)
{
    auto s = std::make_shared<Session>();
    s->src = src; s->start = src.live ? 0 : at; s->clock = s->start; s->speed = src.live ? 1 : g_speed.load(); s->fps = std::min(src.fps, 60 / s->speed); s->shape = g_shape;
    s->ring.assign(kRing, std::vector<uint8_t>(kFrameBytes)); s->pcm.assign(kMaxQueued + 2, std::vector<float>(kChunk * 2));
    wchar_t vf[560];
    swprintf(vf, 560, L" -an -sn -dn -map 0:v:0 -vf \"scale=w=2*trunc(min(%d\\,%d*dar/%.4f)/2):h=2*trunc(min(%d\\,%d*%.4f/dar)/2):out_color_matrix=bt709:out_range=tv,"
        L"setsar=1,pad=%d:%d:(ow-iw)/2:(oh-ih)/2:black,fps=%.5f\" -pix_fmt yuv420p -f rawvideo pipe:1", kW, kW, s->shape, kH, kH, s->shape, kW, kH, s->fps);
    if (!s->pv.Run(Ffmpeg(src, src.video, at) + vf, false, L"ffmpeg-video.log")) return nullptr;
    wchar_t pace[60] = L""; if (s->speed < .5) swprintf(pace, 60, L" -af atempo=0.5,atempo=%.4f", s->speed * 2); else if (s->speed != 1) swprintf(pace, 60, L" -af atempo=%.4f", s->speed);
    WAVEFORMATEX w{WAVE_FORMAT_IEEE_FLOAT, 2, kRate, kRate * 8, 8, 32, 0};
    if (EnsureAudio() && SUCCEEDED(g_xa->CreateSourceVoice(&s->voice, &w, XAUDIO2_VOICE_USEFILTER, 1.0f)))
    {
        s->voice->SetVolume(0);
        if (s->pa.Run(Ffmpeg(src, src.audio, at) + L" -vn -sn -dn -map 0:a:0" + pace + L" -ac 2 -ar 48000 -f f32le pipe:1", false, L"ffmpeg-sound.log")) s->ta = std::thread([q = s.get()] { if (!Safe("sound", [&] { AudioLoop(q); })) q->aEnd = true; });
        else s->aEnd = true;
    }
    else { Log("no sound device"); s->aEnd = true; }
    s->tv = std::thread([q = s.get()] { if (!Safe("picture", [&] { VideoLoop(q); })) q->vEnd = true; });
    return s;
}

static void Run()
{
    CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    Source src; std::shared_ptr<Session> s; int retries = 0; double lastGood = 0; float vl = 0, vr = 0, vc = 1;
    auto swap = [&](std::shared_ptr<Session> n) { s.reset(); { std::lock_guard l(g_sm); g_s.swap(n); } n.reset(); s = g_s; }; // the old one ends here
    std::shared_ptr<Session> nx; double nxAt = -1;                        // the start of a loop, opened ahead so that it repeats without a gap
    std::vector<Item> list; int at = 0;
    bool bot = false;                                                   // YouTube refused this connection: asking for the next video would only make it worse
    std::unique_ptr<Proc> words; std::string said; size_t saidAt = 0; double saidNow = 0; int stalls = 0; double stall = 0;
    auto unhold = [&] { std::lock_guard l(g_sm); g_hold.clear(); };
    auto begin = [&](double at) {
        nx.reset(); if (s) { std::lock_guard l(g_sm); std::lock_guard k(s->m); if (s->shown >= 0) g_hold = s->ring[s->shown % kRing]; }
        swap(nullptr); swap(Begin(src, at)); lastGood = Now();
        if (!s) Set(Error, "ffmpeg could not start");
    };
    // nobody is watching: every helper is closed and nothing is downloaded any more. The place is kept; going on opens it there again.
    bool rested = false, gone = false; double hushAt = 0, restAt = 0; float restShape = 0;
    auto rest = [&] {
        restAt = s->clock; restShape = s->shape; { std::lock_guard l(g_sm); std::lock_guard k(s->m); if (s->shown >= 0) g_hold = s->ring[s->shown % kRing]; }
        nx.reset(); swap(nullptr); words.reset(); said.clear(); saidAt = 0; rested = true; { std::lock_guard l(g_m); if (!src.words.empty()) g_capt = 1; } Log("resting at %.1f s", restAt);
    };
    auto quiet = [&] { return g_paused || (g_watchdog && Now() - g_beat > 0.6); };
    // opens one link; q is already clean
    double from = 0;       // where the link itself wants to start, for its first video only
    auto play = [&](const std::string& q) {
        double first = from; from = 0;
        nx.reset(); swap(nullptr); unhold(); words.reset(); said.clear(); saidAt = 0; src = {}; retries = stalls = 0; g_a = g_b = -1; std::string why; { std::lock_guard l(g_m); g_cues.clear(); g_capt = g_height = g_fps = g_no = 0; g_sizes.clear(); }
        { std::lock_guard l(g_m); g_status = {}; g_status.state = Loading; if (!list.empty()) { g_status.title = list[at].title; g_status.at = at + 1; g_status.count = (int)list.size(); } }
        rested = false; hushAt = Now(); Log("open %s", q.rfind("http", 0) == 0 ? "a link" : "a video");
        bool ok = false; bot = false;
        for (auto& k : g_kept) if (k.s.query == q && Now() - k.at < 4 * 3600) { src = k.s; ok = true; if (src.asked != Target() && Size(src, Target())) src.asked = Target(); Log("opened before, not asking again"); break; }
        if (!ok) ok = Resolve(q, src, why);
        bool refused = !ok && (why == kAge || why == kBot), old = !ok && why == kAge;
        if (refused && g_sign && !Pending()) { src = {}; why.clear(); ok = Resolve(q, src, why, g_sign); Log("with the player's sign-in: %s", ok ? "plays" : why.c_str()); }
        if (!ok) { src = {}; if (why.empty()) return true; bot = why == kBot; Set(Error, why.c_str()); { std::lock_guard l(g_m); g_no = old ? 2 : refused ? 1 : 0; } Log("failed: %s", why.c_str()); return false; }
        { std::lock_guard l(g_m); g_status.title = src.title; g_status.detail = src.by; g_status.dur = src.dur; g_status.live = src.live; g_height = src.height; g_sizes = src.sizes; g_fps = (int)(src.fps + .5); g_capt = src.words.empty() ? 0 : 1; }
        std::string has; for (int n : src.sizes) has += (has.empty() ? "" : "/") + std::to_string(n);
        Log("playing, %.0f s, %dp of %s, %.2f fps, captions %s%s", src.dur, src.height, has.c_str(), src.fps, src.words.empty() ? "no" : "yes", src.live ? ", live" : "");
        begin(!src.live && first > 0 && first < src.dur - 2 ? first : 0); return true;
    };
    // moves through the playlist; videos that cannot be opened are passed over
    auto step = [&](int by, bool wrap) {
        for (int tries = 0; tries < 5; tries++)
        {
            int n = (int)list.size(), to = at + by; if (n == 0) return false;
            if (to < 0 || to >= n) { if (!wrap) return false; to = (to + n) % n; }
            at = to; if (play("https://www.youtube.com/watch?v=" + list[at].id) || Pending() || bot) return true;
        }
        return true;
    };
    while (!g_quit)
    {
        Cmd c; bool have = false;
        {
            std::unique_lock l(g_m);
            g_cv.wait_for(l, std::chrono::milliseconds(s ? 8 : 200), [] { return !g_cmds.empty() || g_quit.load(); });
            if (!g_cmds.empty()) { c = g_cmds.front(); g_cmds.pop_front(); have = true; }
        }
        if (have && c.k == Cmd::kStop) { nx.reset(); swap(nullptr); unhold(); words.reset(); said.clear(); saidAt = 0; src = {}; list.clear(); g_a = g_b = -1; rested = false; std::lock_guard l(g_m); g_status = {}; continue; }
        if (have && c.k == Cmd::kSkip) { g_paused = false; step((int)c.at, true); continue; }
        if (have && c.k == Cmd::kOpen)
        {
            nx.reset(); swap(nullptr); unhold(); words.reset(); said.clear(); saidAt = 0; src = {}; retries = 0; g_paused = false; list.clear(); at = 0; g_a = g_b = -1;
            if (g_loop == 2) g_loop = 0;
            { std::lock_guard l(g_m); g_status = {}; g_status.state = Loading; }
            std::string q, why;
            if (!CleanQuery(c.text, q)) { Set(Error, "That is not a link or a search"); continue; }
            from = StartOf(q); std::string name;
            if (IsList(q))
            {
                list = ReadList(q, name, at); if (Pending()) continue;
                Log("playlist: %d videos, starting at %d", (int)list.size(), at + 1); if (list.size() < 2) { list.clear(); at = 0; }
            }
            bool many = !list.empty();
            if (!play(many ? "https://www.youtube.com/watch?v=" + list[at].id : q)) { if (many && !Pending() && !bot) step(1, false); }
            continue;
        }
        if (have && c.k == Cmd::kSeek && !src.video.empty() && !src.live)
        {
            double at = std::max(0.0, src.dur > 1 ? std::min(c.at, src.dur - 1) : c.at);
            retries = 0; Set(Buffering); { std::lock_guard l(g_m); g_status.pos = at; }
            begin(at); continue;
        }
        if (have && c.k == Cmd::kRest)
        {
            if (s) { rest(); Set(Paused); }
            else if (rested) Set(Paused);
            else if (src.video.empty() && Get().state == Loading) { list.clear(); std::lock_guard l(g_m); g_status = {}; }         // had not started yet: forget it
            continue;
        }
        if (s) rested = false;
        if (!rested || g_openCarriers > 0) gone = false;                      // rested while the game was loading: goes on only once a TV shows it again
        if (rested && !gone && !s && !src.video.empty() && !quiet()) { rested = false; Set(Buffering); retries = 0; Log("going on at %.1f s", restAt); begin(src.live ? 0 : restAt); continue; }
        // resting on a paused picture, and now a screen of another shape shows it: drawn again, or everybody on it would be thin or wide
        if (rested && !gone && !s && !src.video.empty() && g_shape != restShape && g_openCarriers > 0 && Now() - g_beat < 0.6) { rested = false; retries = 0; hushAt = Now(); Log("another screen, picture drawn again"); Set(Buffering); begin(src.live ? 0 : restAt); continue; }
        if (!s) continue;
        const bool lost = g_watchdog && g_openCarriers == 0 && Now() - g_beat > 1.5;          // the game is loading (fast travel) and no TV shows this: the scripts stand still, so nobody would say stop
        if (!quiet()) hushAt = Now(); else if (lost || (hushAt > 0 && Now() - hushAt > 60)) { gone = lost; rest(); if (g_paused) Set(Paused); continue; }          // paused, or the game itself, for a minute
        // --- captions: fetched once, when they are switched on
        if (g_words && !src.words.empty() && !words && g_capt == 1)
        {
            words = std::make_unique<Proc>(); bool list = src.words.find(".m3u8") != std::string::npos;
            if (!words->Run(L"\"" + FindTool(L"ffmpeg.exe") + L"\" -nostdin -v error -protocol_whitelist http,https,tls,tcp,crypto,httpproxy -rw_timeout 15000000" + (list ? L"" : L" -f data") + L" -i \"" + Wide(src.words) + L"\"" + (list ? L" -f webvtt pipe:1" : L" -map 0 -c copy -f data pipe:1"), false)) { words.reset(); src.words.clear(); }
        }
        if (words)
        {
            bool over = WaitForSingleObject(words->h, 0) == WAIT_OBJECT_0; DWORD n = 0, r = 0; char b[4096];
            while (said.size() < 4000000 && PeekNamedPipe(words->out, nullptr, 0, nullptr, &n, nullptr) && n && ReadFile(words->out, b, std::min<DWORD>(n, sizeof b), &r, nullptr) && r) said.append(b, r);
            if (!over && said.size() > saidAt && Now() - saidNow > 3) { saidAt = said.size(); saidNow = Now(); auto v = ReadCues(said); if (!v.empty()) { std::lock_guard l(g_m); g_capt = 2; g_cues = std::move(v); } }      // long ones arrive in pieces
            if (over) { saidAt = 0; auto v = ReadCues(said); Log("captions: %d lines", (int)v.size()); said.clear(); words.reset(); src.words.clear(); std::lock_guard l(g_m); g_capt = v.empty() ? 0 : 2; g_cues = std::move(v); }
        }
        // --- another speed or quality was chosen: the same place, opened again
        if (g_shape != s->shape) { double pos = s->clock; Set(Buffering); begin(pos); continue; }
        double sp = g_speed; if (!src.live && std::fabs(sp - s->speed) > .001 && Now() - g_speedAt > .35) { double pos = s->clock; Set(Buffering); begin(pos); continue; }
        int need = Target(); if (need != src.asked && !src.sizes.empty())
        {
            bool same = std::min(need, src.sizes[0]) == std::min(src.asked, src.sizes[0]) || (need < src.asked && src.height <= need); src.asked = need;
            if (!same)
            {
                double pos = s->clock; if (Size(src, need)) { Set(Buffering); { std::lock_guard l(g_m); g_height = src.height; g_fps = (int)(src.fps + .5); } Log("picture now %dp", src.height); begin(src.live ? 0 : pos); continue; }
                if (s->voice) s->voice->Stop(); s->running = false; Set(Buffering); Source n; std::string why;
                if (Resolve(src.query, n, why, src.sign)) { n.words = src.words; src = n; std::lock_guard l(g_m); g_height = src.height; g_fps = (int)(src.fps + .5); } else src.asked = 0;
                if (src.asked == 0) { if (!Pending()) src.asked = need; }        // refused: carry on as before; interrupted: ask again afterwards
                Log("picture now %dp", src.height); begin(src.live ? 0 : pos); continue;
            }
        }

        // --- the running video
        double t = Now(); bool hush = g_paused || (g_watchdog && t - g_beat > 0.6);
        XAUDIO2_VOICE_STATE vs{}; if (s->voice) s->voice->GetState(&vs);
        bool sound = s->gotAudio; int64_t ahead; bool firstPicture;
        {
            std::lock_guard l(s->m);
            if (sound) s->clock = s->start + (double)vs.SamplesPlayed / kRate * s->speed;
            else if (s->running) s->clock = s->wallBase + (t - s->wall) * s->speed;
            s->Advance();
            ahead = s->made - 1 - s->shown; firstPicture = s->made > 0;
        }
        bool dead = s->vEnd && s->made == 0;
        bool videoReady = s->vEnd || (firstPicture && ahead >= (s->running ? 1 : 6));
        bool audioReady = s->aEnd || vs.BuffersQueued >= (s->running ? 1u : 4u);
        double want = s->clock - s->start, have2 = s->made / s->fps;
        bool late = s->running && !s->vEnd && want - have2 > 0.5 * s->speed;           // picture fell behind: hold the sound
        bool run = !hush && !dead && (s->running ? !late : (videoReady && audioReady && (s->vEnd || have2 - want > 0.15)));
        if (run != s->running)
        {
            if (run) { s->wall = t; s->wallBase = s->clock; if (s->voice) s->voice->Start(); }
            else if (s->voice) s->voice->Stop();
            if (!run && !hush && !dead && !s->vEnd && !s->aEnd)            // ran dry: three times within two minutes, and automatic quality takes a step down
            {
                if (t - stall > 120) stalls = 0; stall = t;
                if (++stalls >= 3 && g_quality == 0 && src.height > 480) { stalls = 0; g_auto = src.height > 720 ? 720 : 480; Log("too slow, automatic quality goes to %d", g_auto.load()); }
            }
            s->running = run;
        }
        if (s->voice)
        {   // glide to the levels the game asks for
            float k = 0.12f; vl += (g_l - vl) * k; vr += (g_r - vr) * k; vc += (g_clear - vc) * k;
            float mx[4] = {vl, vl * 0.15f, vr * 0.15f, vr};                  // in L,R -> out L; in L,R -> out R
            s->voice->SetVolume(1.0f); s->voice->SetOutputMatrix(g_master, 2, 2, mx);
            XAUDIO2_FILTER_PARAMETERS f{LowPassFilter, std::clamp(vc, 0.03f, 1.0f), 1.0f}; s->voice->SetFilterParameters(&f);
        }
        // --- repeating: a part of the video, or all of it
        double la = g_a, lb = g_b; bool ab = la >= 0 && lb >= la + 1 && !src.live;
        double from = ab ? la : g_loop == 1 && !src.live ? 0 : -1, till = ab ? lb : src.dur;
        if (nx && nxAt != from) nx.reset();
        if (from >= 0 && !nx && run && till > 0 && till - s->clock < 5 * s->speed) { nx = Begin(src, from); nxAt = from; }
        auto again = [&] { auto n = std::move(nx); nx.reset(); if (n) { swap(n); n.reset(); lastGood = Now(); retries = 0; } else begin(from); };
        if (ab && s->clock >= lb) { again(); continue; }
        double pos = s->clock; bool drained = dead || s->aEnd && vs.BuffersQueued == 0 && s->vEnd && (sound || ahead <= 0);
        if (hush || (run && (vs.BuffersQueued > 0 || !sound))) lastGood = t;
        if (!drained && t - lastGood > 7 && retries < 3)                    // connected, but nothing arrives: ask again
        {
            retries++; Log("no data at %.1f s, retry %d", pos, retries); Set(Buffering); begin(src.live ? 0 : pos); continue;
        }
        { std::lock_guard l(g_m); g_status.pos = pos; if (g_status.state != Ended) g_status.state = g_paused ? Paused : run ? Playing : hush ? g_status.state : Buffering; }
        if (drained)
        {
            bool early = src.live || dead || (src.dur > 0 && pos < src.dur - 4) || s->made == 0;
            if (early && retries < 3)
            {
                retries++; Log("stream broke at %.1f s, retry %d", pos, retries); swap(nullptr);
                Set(Buffering); bool live = src.live;
                if (retries == 2)                                       // the link itself may have run out: one fresh one
                {
                    Source n; std::string why; Forget(src.query);
                    if (Resolve(src.query, n, why, src.sign)) { n.words = src.words; src = n; }
                }
                begin(live ? 0 : pos);
            }
            else if (early) { Log("gave up at %.1f s", pos); swap(nullptr); Set(Error, "The stream was cut off"); }
            else if (from >= 0) again();
            else if (!list.empty() && (g_next || g_loop == 2) && step(1, g_loop == 2)) {}
            else if (g_status.state != Ended) { Log("finished"); Set(Ended); swap(nullptr); }
        }
        else if (retries && sound && pos - s->start > 20) retries = 0;
    }
    nx.reset(); swap(nullptr);
}

void Start(const std::wstring& dir)
{
    g_dir = dir; g_job = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION j{}; j.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(g_job, JobObjectExtendedLimitInformation, &j, sizeof j); // helpers die with the game
    g_thread = std::thread([] {
        while (!g_quit && !Safe("player", Run))      // starts over with an empty screen that says so
        {
            Safe("clean-up", [] { std::shared_ptr<Session> old; std::lock_guard l(g_sm); old.swap(g_s); g_hold.clear(); }); Safe("status", [] { Set(Error, "Something went wrong. Try again"); }); Sleep(200);
        }
    });
}
void Shutdown() { g_quit = true; g_cv.notify_all(); if (g_thread.joinable()) g_thread.join(); }
static void Push(Cmd c, bool clear) { { std::lock_guard l(g_m); if (clear) g_cmds.clear(); g_cmds.push_back(std::move(c)); if (clear && g_cmds.back().k == Cmd::kOpen) { g_status = {}; g_status.state = Loading; } } g_cv.notify_all(); }
void Open(const std::string& q) { Push({Cmd::kOpen, q}, true); }
void Stop() { FindEnd(); Push({Cmd::kStop}, true); }
void Rest() { FindEnd(); g_paused = true; Push({Cmd::kRest}, false); }
void Pause(bool on) { g_paused = on; }
void Seek(double s) { Push({Cmd::kSeek, "", s}, false); }
void Skip(int by) { Push({Cmd::kSkip, "", (double)(by < 0 ? -1 : 1)}, false); }
void Loop(int mode) { g_loop = std::clamp(mode, 0, 2); }
int LoopMode() { return g_loop; }
void Marks(double a, double b) { g_a = a; g_b = b; }
double MarkA() { return g_a; }
double MarkB() { return g_b; }
void Spatial(float l, float r, float c) { auto ok = [](float v) { return v >= 0 && v <= 1 ? v : v > 1 ? 1.0f : 0.0f; }; g_l = ok(l); g_r = ok(r); g_clear = ok(c); g_beat = Now(); }
void SetWatchdog(bool on) { g_watchdog = on; }
void Speed(float x) { x = std::clamp(std::round(x * 20) / 20, .25f, 3.f); if (x != g_speed) { g_speed = x; g_speedAt = Now(); } }
float SpeedNow() { return g_speed; }
void Quality(int h) { g_quality = h <= 0 ? 0 : std::clamp(h, 144, 1080); }
int QualityNow() { return g_quality; }
void Captions(bool on) { g_words = on; }
int Got(int k) { std::lock_guard l(g_m); if (k >= 10) return k - 10 < (int)g_sizes.size() ? g_sizes[k - 10] : 0; return k == 4 ? g_no : k == 0 ? g_height : k == 1 ? g_fps : k == 3 ? g_capt : 0; }
std::string Caption()
{
    std::string t; { std::lock_guard l(g_m); if (!g_words || g_cues.empty()) return t; double p = g_status.pos; auto i = std::upper_bound(g_cues.begin(), g_cues.end(), p, [](double v, const Cue& c) { return v < c.a; }); if (i == g_cues.begin()) return t; --i; if (p < i->b) t = i->text; }
    return t;
}
Status Get() { std::lock_guard l(g_m); return g_status; }

// ---- frosted glass. A small copy of the picture is blurred once per frame; every pane shows that copy, lifted a little, with a lit rim.
constexpr int kPanes = 32, kCaption = 31, kF = 6, kBW = kW / kF, kBH = kH / kF; constexpr float kZ = kH / 720.f;      // pane 31 stays when the controls go: the captions' own
static Glass g_pane[kPanes]; static bool g_glassOn = false, g_shade = false, g_card = false;    // under g_tm
void SetGlass(int i, const Glass& g) { if (i < 0 || i >= kPanes) return; std::lock_guard l(g_tm); g_pane[i] = g; }
void ShowGlass(bool on, bool shade) { std::lock_guard l(g_tm); g_glassOn = on; g_shade = shade; }
void SetCard(bool on) { std::lock_guard l(g_tm); g_card = on; }

struct Yuv { float y, u, v; };
static Yuv FromHue(float h, float s)          // full brightness
{
    auto part = [&](float o) { float q = std::fmod(h / 60 + o, 6.f); return 1 - s + s * std::clamp(std::fabs(q - 3) - 1, 0.f, 1.f); };
    float r = part(0), g = part(4), b = part(2), l = .2126f * r + .7152f * g + .0722f * b; return {16 + 219 * l, 224 * (b - l) / 1.8556f, 224 * (r - l) / 1.5748f};
}
static int g_hueU = 0, g_hueV = 0; static bool g_wheel = false; static float g_wheelX = 0, g_wheelY = 0, g_wheelR = 0;     // under g_tm
void Hue(float h, float s, bool on) { auto c = FromHue(std::clamp(h, 0.f, 360.f), std::clamp(s, 0.f, 1.f)); std::lock_guard l(g_tm); g_hueU = on ? (int)(c.u * .44f) : 0; g_hueV = on ? (int)(c.v * .44f) : 0; }
void SetWheel(bool on, float x, float y, float r) { std::lock_guard l(g_tm); g_wheel = on; g_wheelX = x; g_wheelY = y; g_wheelR = r; }

struct Soft { uint8_t y[kBW * kBH], b[kBW * kBH], r[kBW * kBH]; };
static void Smear(uint8_t* a, uint8_t* tmp, int w, int h, int rad)     // box blur along rows, written turned by 90 degrees: twice gives both ways
{
    int n = 2 * rad + 1, mul = 65536 / n;
    for (int y = 0; y < h; y++)
    {
        const uint8_t* s = a + y * w; int sum = s[0] * rad; for (int x = 0; x < rad; x++) sum += s[std::min(x, w - 1)];
        for (int x = 0; x < w; x++) { sum += s[std::min(x + rad, w - 1)]; tmp[x * h + y] = (uint8_t)((sum * mul + 32768) >> 16); sum -= s[std::max(x - rad, 0)]; }
    }
}
static void Soften(const Planes& p, int rows, Soft& o)
{
    static uint8_t tmp[kBW * kBH];
    for (int y = 0; y < kBH; y++)
    {
        int Y = std::min(y * kF + 1, rows - 4), C = std::min(y * kF / 2 + 1, rows / 2 - 1); const uint8_t *a = p.y + (size_t)Y * p.yp, *b = a + 3 * p.yp, *u = p.cb + (size_t)C * p.cbp, *v = p.cr + (size_t)C * p.crp;
        for (int x = 0; x < kBW; x++) { o.y[y * kBW + x] = (uint8_t)((a[x * kF] + a[x * kF + 3] + b[x * kF + 1] + b[x * kF + 4] + 2) >> 2); o.b[y * kBW + x] = (uint8_t)((u[x * 3] + u[x * 3 + 2] + 1) >> 1); o.r[y * kBW + x] = (uint8_t)((v[x * 3] + v[x * 3 + 2] + 1) >> 1); }
    }
    for (uint8_t* c : {o.y, o.b, o.r}) for (int k = 0; k < 2; k++) { Smear(c, tmp, kBW, kBH, 7); Smear(tmp, c, kBH, kBW, 7); }
}
static int Look(const uint8_t* s, float x, float y)     // smooth reading of the small copy, in its own pixels
{
    x = std::clamp(x, 0.f, kBW - 1.001f); y = std::clamp(y, 0.f, kBH - 1.001f); int a = (int)x, b = (int)y, fx = (int)((x - a) * 64), fy = (int)((y - b) * 64); const uint8_t* q = s + b * kBW + a;
    return ((q[0] * (64 - fx) + q[1] * fx) * (64 - fy) + (q[kBW] * (64 - fx) + q[kBW + 1] * fx) * fy + 2048) >> 12;
}
// one line of the soft copy at full width, made once per frame and only where needed
static uint8_t g_wide[kH][kW]; static uint32_t g_wideAt[kH] = {}, g_wideNow = 1;
static const uint8_t* Wide(const Soft& soft, int y)
{
    uint8_t* o = g_wide[y]; if (g_wideAt[y] == g_wideNow) return o; g_wideAt[y] = g_wideNow;
    int b = std::min(y / kF, kBH - 2), f = std::min(y - b * kF, kF) * 256 / kF; const uint8_t *s = soft.y + b * kBW, *n = s + kBW; uint16_t l[kBW + 1];
    for (int x = 0; x < kBW; x++) l[x] = (uint16_t)((s[x] * (256 - f) + n[x] * f) >> 2); l[kBW] = l[kBW - 1];                // six bits kept
    for (int k = 0; k < kF; k++) { int q = (k * 256 + 3) / kF; for (int x = 0; x < kBW; x++) o[x * kF + k] = (uint8_t)((l[x] * (256 - q) + l[x + 1] * q + 8192) >> 14); }
    return o;
}
static uint8_t g_tint[2][kH / 2][kW / 2]; static uint32_t g_tintAt[2][kH / 2] = {};
static const uint8_t* Tint(const Soft& soft, int c, int y)             // the same for the two colour planes
{
    uint8_t* o = g_tint[c][y]; if (g_tintAt[c][y] == g_wideNow) return o; g_tintAt[c][y] = g_wideNow;
    int b = std::min(y / 3, kBH - 2), f = std::min(y - b * 3, 3); const uint8_t *s = (c ? soft.r : soft.b) + b * kBW, *n = s + kBW; uint16_t l[kBW + 1];
    for (int x = 0; x < kBW; x++) l[x] = (uint16_t)(s[x] * (3 - f) + n[x] * f); l[kBW] = l[kBW - 1];
    for (int k = 0; k < 3; k++) for (int x = 0; x < kBW; x++) o[x * 3 + k] = (uint8_t)(((l[x] * (3 - k) + l[x + 1] * k) * 7282 + 32768) >> 16);
    return o;
}
static const uint8_t* Grain() { static uint8_t g[4096]; static bool made = false; if (!made) { made = true; unsigned s = 2077; for (auto& v : g) { s = s * 1664525u + 1013904223u; v = (uint8_t)((s >> 24) % 3); } } return g; }
static void Pane(const Planes& p, int rows, const Soft& soft, const Glass& g, float show, float extra)
{
    const int hu = extra < -20 ? 0 : g_hueU, hv = extra < -20 ? 0 : g_hueV;        // captions stay neutral
    const uint8_t* grain = Grain();
    float X = g.x * kW, Y = g.y * kH, W = g.w * kW, H = g.h * kH, q = Pull(), R = std::min({g.r * kH, W * q / 2, H / 2}), hx = W / 2, hy = H / 2, cx = X + hx, cy = Y + hy, light = g.light + extra;
    int x0 = std::max((int)X - 1, 0), x1 = std::min((int)(X + W) + 2, kW), y0 = std::max((int)Y - 1, 0), y1 = std::min((int)(Y + H) + 2, rows);
    auto in = [&](float x, float y) {                // how far inside the rounded edge
        float a = (std::fabs(x - cx) - hx) * q + R, b = std::fabs(y - cy) - hy + R; if (a <= 0 || b <= 0) return R - std::max(a, b); return R - std::sqrt(a * a + b * b); };
    for (int y = y0; y < y1; y++)
    {
        uint8_t* d = p.y + (size_t)y * p.yp; float up = (cy - y) / hy;                                  // 1 at the top edge, -1 at the bottom
        int f0 = x1, f1 = x1; const float edge = std::max(R, 14 * kZ) / q;
        if (y > Y + 14 * kZ && y < Y + H - 14 * kZ - 1 && W > 2 * edge + 8)                                           // the plain middle part, many pixels at once
        {
            f0 = (int)(X + edge) + 1; f1 = (int)(X + W - edge) - 1; const uint8_t* s = Wide(soft, y); const uint8_t* n = grain + ((y & 63) << 6); int c = (int)((35 + light + 5 * up - 16 * .34f) * 256), a = (int)(show * 256);
            for (int x = f0; x < f1; x++) { int v = std::min((s[x] * 87 + c) >> 8, 232) + n[x & 63]; d[x] = (uint8_t)(d[x] + (((v - d[x]) * a) >> 8)); }
        }
        for (int x = x0; x < x1; x++)
        {
            if (x == f0) { x = f1; if (x >= x1) break; }
            float k = in(x + .5f, y + .5f); if (k <= 0) continue; float a = std::min(k, 1.f) * show;
            float bend = k < 14 * kZ ? (14 * kZ - k) * .16f : 0, sx = (x - (x > cx ? bend : -bend) / q) / kF, sy = (y - (y > cy ? bend : -bend)) / kF;   // the rim bends the view a little, like real glass
            float v = 16 + (Look(soft.y, sx, sy) - 16) * .34f + 19 + light + 5 * up + grain[((y & 63) << 6) | (x & 63)];
            float rim = k < 2.2f * kZ ? 1 - std::fabs(k - 1.1f * kZ) / (1.1f * kZ) : 0; v += rim * (26 + 22 * std::max(up, 0.f));
            d[x] = (uint8_t)(d[x] + (std::min(v, 235.f) - d[x]) * a + .5f);
        }
    }
    for (int y = y0 / 2; y < y1 / 2; y++)
    {
        uint8_t *b = p.cb + (size_t)y * p.cbp, *r = p.cr + (size_t)y * p.crp; const uint8_t *tb = Tint(soft, 0, y), *tr = Tint(soft, 1, y);
        int f0 = x1, f1 = x1; const float edge = std::max(R, 4.f) / q; if (y * 2 > Y + 4 && y * 2 < Y + H - 5 && W > 2 * edge + 8)
        {
            f0 = (int)((X + edge) / 2) + 1; f1 = (int)((X + W - edge) / 2) - 1; int a = (int)(show * 256);
            for (int x = f0; x < f1; x++) { int u = std::clamp(((tb[x] * 205 + 6528) >> 8) + hu, 16, 240), v = std::clamp(((tr[x] * 205 + 6528) >> 8) + hv, 16, 240); b[x] = (uint8_t)(b[x] + (((u - b[x]) * a) >> 8)); r[x] = (uint8_t)(r[x] + (((v - r[x]) * a) >> 8)); }
        }
        for (int x = x0 / 2; x < x1 / 2; x++)
        {
            if (x == f0) { x = f1; if (x >= x1 / 2) break; }
            float k = in(x * 2 + 1.f, y * 2 + 1.f); if (k <= 0) continue; float a = std::min(k * .5f, 1.f) * show, u = std::clamp(128 + (tb[x] - 128) * .8f + hu, 16.f, 240.f), v = std::clamp(128 + (tr[x] - 128) * .8f + hv, 16.f, 240.f);
            b[x] = (uint8_t)(b[x] + (u - b[x]) * a + .5f); r[x] = (uint8_t)(r[x] + (v - r[x]) * a + .5f);
        }
    }
}
// all colours round, white in the middle, a little darker than full since bright sets glow; made once for each size
static void Wheel(const Planes& p, int rows, float show)
{
    static std::vector<Yuv> made; static int size = 0; int R = (int)(g_wheelR * kH), n = 2 * R + 1; if (R < 8 || R > kH / 2) return; const float q = Pull(), cx = g_wheelX * kW, cy = g_wheelY * kH;
    if (size != n) { size = n; made.resize((size_t)n * n); for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) { float a = (float)(x - R), b = (float)(y - R), h = std::atan2(b, a) * 57.29578f; Yuv c = FromHue(h < 0 ? h + 360 : h, std::min(std::sqrt(a * a + b * b) / R, 1.f)); made[(size_t)y * n + x] = {16 + (c.y - 16) * .68f, c.u * .8f, c.v * .8f}; } }
    for (int y = std::max((int)cy - R - 1, 0); y < std::min((int)cy + R + 2, rows); y++) for (int x = std::max((int)(cx - R / q) - 1, 0); x < std::min((int)(cx + R / q) + 2, kW); x++)
    {
        float a = (x + .5f - cx) * q, b = y + .5f - cy, k = std::clamp(R + .5f - std::sqrt(a * a + b * b), 0.f, 1.f) * show; if (k <= 0) continue;
        const Yuv& c = made[(size_t)std::clamp((int)std::lround(b) + R, 0, n - 1) * n + std::clamp((int)std::lround(a) + R, 0, n - 1)]; uint8_t& d = p.y[(size_t)y * p.yp + x]; d = (uint8_t)(d + (c.y - d) * k); if ((x | y) & 1) continue;
        uint8_t &u = p.cb[(size_t)(y / 2) * p.cbp + x / 2], &v = p.cr[(size_t)(y / 2) * p.crp + x / 2]; u = (uint8_t)(u + (128 + c.u - u) * k); v = (uint8_t)(v + (128 + c.v - v) * k);
    }
}
// the standby background: near black with a wide yellow and a cyan glow, dithered so it shows no steps
static void Backdrop(const Planes& p, int rows)
{
    static std::vector<uint8_t> f;
    if (f.empty())
    {
        f.resize(kW * kH * 3 / 2); uint8_t *Y = f.data(), *U = Y + kW * kH, *V = U + kW * kH / 4; unsigned s = 77;
        for (int y = 0; y < kH; y++) for (int x = 0; x < kW; x++)
        {
            auto glow = [&](float a, float b, float rx, float ry) { float u = (x / (float)kW - a) / rx, v = (y / (float)kH - b) / ry, q = 1 - (u * u + v * v); return q > 0 ? q * q : 0.f; };
            float yel = glow(.16f, .05f, .62f, .85f) * .20f, cy = glow(.9f, 1.f, .62f, .85f) * .24f, r = .030f + yel * .95f + cy * .06f, g = .031f + yel * .78f + cy * .62f, b = .040f + yel * .05f + cy * .85f;
            s = s * 1664525u + 1013904223u; float n = (s >> 24) / 256.f; float l = .2126f * r + .7152f * g + .0722f * b; Y[y * kW + x] = (uint8_t)(16 + 219 * l + n);
            if (!(x & 1) && !(y & 1)) { int i = y / 2 * (kW / 2) + x / 2; U[i] = (uint8_t)(128 + 224 * (b - l) / 1.8556f + n); V[i] = (uint8_t)(128 + 224 * (r - l) / 1.5748f + n); }
        }
    }
    const uint8_t *u = f.data() + kW * kH, *v = u + kW * kH / 4;
    for (int i = 0; i < rows; i++) memcpy(p.y + (size_t)i * p.yp, f.data() + (size_t)i * kW, kW);
    for (int i = 0; i < rows / 2; i++) { memcpy(p.cb + (size_t)i * p.cbp, u + (size_t)i * kW / 2, kW / 2); memcpy(p.cr + (size_t)i * p.crp, v + (size_t)i * kW / 2, kW / 2); }
}

// loading: five bars that breathe one after the other (one second, a tenth apart, down to 60 %)
static float g_wave = -1;                                                                       // under g_tm: height in the picture, below 0 = none
void SetWave(float y) { std::lock_guard l(g_tm); g_wave = y; }
static void Wave(const Planes& p, int rows)
{
    static float show = 0, at = .5f; static double last = 0; double t = Now(); show = std::clamp(show + (float)std::min(t - last, .1) * (g_wave >= 0 ? 5 : -5), 0.f, 1.f); last = t; if (g_wave >= 0) at = g_wave; if (show <= 0) return;
    const float size[5] = {24, 36, 48, 36, 24}, z = 1.7f * kZ, w = 12 * z, q = Pull(), pitch = 14.4f * z / q;
    for (int i = 0; i < 5; i++)
    {
        double u = std::fmod(t - i * .1, 1.0); if (u < 0) u += 1; double v = u < .5 ? u * 2 : 2 - u * 2; v = v * v * (3 - 2 * v);           // eased both ways
        float h = size[i] * z * (float)(1 - .4 * v), cx = kW / 2.f + (i - 2) * pitch, cy = at * kH, r = w / 2, half = h / 2 - r;
        double hue = std::fmod(t * .4 - i * .11, 1.0) * 6; if (hue < 0) hue += 6;                               // a rainbow running through the bars
        auto part = [&](double o) { double q = std::fmod(hue + o, 6.0); return (float)std::clamp(std::fabs(q - 3) - 1, 0.0, 1.0) * .86f + .14f; };
        float R = part(0), G = part(4), B = part(2), l = .2126f * R + .7152f * G + .0722f * B, Y = 16 + 219 * l, U = 128 + 224 * (B - l) / 1.8556f, V = 128 + 224 * (R - l) / 1.5748f;
        for (int y = std::max((int)(cy - h / 2) - 1, 0); y < std::min((int)(cy + h / 2) + 2, rows); y++) for (int x = (int)(cx - r / q) - 1; x < (int)(cx + r / q) + 2; x++)
        {
            float a = (x + .5f - cx) * q, b = std::max(std::fabs(y + .5f - cy) - half, 0.f), k = std::clamp(r + .5f - std::sqrt(a * a + b * b), 0.f, 1.f) * show * .92f; if (k <= 0) continue;
            uint8_t& d = p.y[(size_t)y * p.yp + x]; d = (uint8_t)(d + (Y - d) * k); if ((x | y) & 1) continue;
            uint8_t &c = p.cb[(size_t)(y / 2) * p.cbp + x / 2], &e = p.cr[(size_t)(y / 2) * p.crp + x / 2]; c = (uint8_t)(c + (U - c) * k); e = (uint8_t)(e + (V - e) * k);
        }
    }
}

// everything of the controls that belongs to the picture: background, glass, and on the search page the thumbnails of the results
static void Paint(const Planes& p, int rows)
{
    static float glow[kHits] = {}, page = 0, show = 0, edge = 0; static double last = 0; static Soft soft;       // about 5 ms at most, nothing while only the video shows
    std::lock_guard l(g_tm); double t = Now(); float step = (float)std::min(t - last, 0.1) * 6; last = t;
    auto go = [&](float& v, bool on) { v = std::clamp(v + (on ? step : -step), 0.f, 1.f); };
    go(page, g_browse.on); go(show, g_glassOn); go(edge, g_glassOn && g_shade);
    if (g_card) Backdrop(p, rows);
    static float said = 0; go(said, g_pane[kCaption].w > 0); if (page <= 0 && show <= 0 && said <= 0) return;
    Soften(p, rows, soft); g_wideNow++;
    if (page > 0) for (int y = 0; y < rows; y++)        // the whole picture goes behind frosted glass while V searches
    {
        uint8_t* d = p.y + (size_t)y * p.yp; int f = (int)(page * 256); const uint8_t* w = Wide(soft, y); for (int x = 0; x < kW; x++) { int v = (w[x] * 100 + 2496) >> 8; d[x] = (uint8_t)(d[x] + (((v - d[x]) * f) >> 8)); }
        if (y & 1) continue; uint8_t *b = p.cb + (size_t)(y / 2) * p.cbp, *r = p.cr + (size_t)(y / 2) * p.crp; const uint8_t *tb = Tint(soft, 0, y / 2), *tr = Tint(soft, 1, y / 2);
        for (int x = 0; x < kW / 2; x++) { int u = (tb[x] * 150 + 13696) >> 8, v = (tr[x] * 150 + 13696) >> 8; b[x] = (uint8_t)(b[x] + (((u - b[x]) * f) >> 8)); r[x] = (uint8_t)(r[x] + (((v - r[x]) * f) >> 8)); }
    }
    if (edge > 0) for (int y = 0; y < rows; y++)        // soft dark edges behind the controls
    {
        float q = std::max(1 - y / (kH * .24f), 1 - (rows - 1 - y) / (kH * .24f)); if (q <= 0) continue; int k = (int)(256 * (1 - .62f * edge * q * q)); uint8_t* d = p.y + (size_t)y * p.yp; for (int x = 0; x < kW; x++) d[x] = (uint8_t)(16 + ((std::max<int>(d[x], 16) - 16) * k >> 8));
    }
    if (show > 0) for (int i = 0; i < kCaption; i++) if (auto& g = g_pane[i]; g.w > 0 && g.h > 0) Pane(p, rows, soft, g, show, 0);
    if (g_wheel && show > 0) Wheel(p, rows, show);
    if (auto& g = g_pane[kCaption]; page <= 0 && g.w > 0) Pane(p, rows, soft, g, 1, -30);
    if (!g_browse.on) return;
    int X = (int)(g_browse.x * kW) & ~1, W = (int)(g_browse.w * kW) & ~1, H = (int)(g_browse.h * kH) & ~1; if (X < 0 || W < 8 || H < 8 || X + W > kW) return;
    for (int i = 0; i < g_thumbs; i++)
    {
        int Y = (int)((g_browse.y + g_browse.pitch * i) * kH) & ~1; if (Y < 0 || Y + H > rows) break;
        glow[i] = std::clamp(glow[i] + (g_hover == i ? step : -step) * 1.6f, 0.f, 1.f);
        const float q = Pull(), px = 8 * kZ / q, py = 7 * kZ; Pane(p, rows, soft, {(X - px) / kW, (Y - py) / (float)kH, 1 - 2 * (X - px) / kW, (H + 2 * py) / kH, 20 * kZ / kH, -8}, page, 34 * glow[i]);
        const uint8_t* s = g_thumb[i].empty() ? nullptr : g_thumb[i].data();
        auto in = [q](int x, int y, int w, int h, int r) { float t = r / q, a = std::max({t - x, x - (w - 1 - t), 0.f}) * q, b = (float)std::max({r - y, y - (h - 1 - r), 0}); return a * a + b * b <= r * r; };   // round corners
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (in(x, y, W, H, 18))
        {
            int v = 38; if (s) { int a = x * kTW / W, b = y * kTH / H, a1 = std::min(a + 1, kTW - 1), b1 = std::min(b + 1, kTH - 1); v = (s[b * kTW + a] + s[b * kTW + a1] + s[b1 * kTW + a] + s[b1 * kTW + a1] + 2) / 4; }
            p.y[(size_t)(Y + y) * p.yp + X + x] = (uint8_t)v;
        }
        const uint8_t *u = s ? s + kTW * kTH : nullptr, *v = s ? u + kTW * kTH / 4 : nullptr; int w = W / 2, h = H / 2;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) if (in(x, y, w, h, 9))
        {
            int k = (y * (kTH / 2) / h) * (kTW / 2) + x * (kTW / 2) / w;
            p.cb[(size_t)(Y / 2 + y) * p.cbp + X / 2 + x] = u ? u[k] : 128; p.cr[(size_t)(Y / 2 + y) * p.crp + X / 2 + x] = v ? v[k] : 128;
        }
    }
}

static bool Picture(const Planes& p, uint32_t rows)
{
    std::lock_guard hold(g_sm); Session* s = g_s.get();   // held while copying, so a stream always ends on our own thread

    if (s)
    {
        std::lock_guard l(s->m); s->Advance();
        if (s->shown >= 0)
        {
            const uint8_t* f = s->ring[s->shown % kRing].data(), *u = f + kW * kH, *v = u + kW * kH / 4;
            for (uint32_t i = 0; i < rows; i++) memcpy(p.y + (size_t)i * p.yp, f + (size_t)i * kW, kW);
            for (uint32_t i = 0; i < rows / 2; i++) { memcpy(p.cb + (size_t)i * p.cbp, u + (size_t)i * kW / 2, kW / 2); memcpy(p.cr + (size_t)i * p.crp, v + (size_t)i * kW / 2, kW / 2); }
            return true;
        }
    }
    if (g_hold.size() == kFrameBytes)
    {
        const uint8_t* f = g_hold.data(), *u = f + kW * kH, *v = u + kW * kH / 4; for (uint32_t i = 0; i < rows; i++) memcpy(p.y + (size_t)i * p.yp, f + (size_t)i * kW, kW);
        for (uint32_t i = 0; i < rows / 2; i++) { memcpy(p.cb + (size_t)i * p.cbp, u + (size_t)i * kW / 2, kW / 2); memcpy(p.cr + (size_t)i * p.crp, v + (size_t)i * kW / 2, kW / 2); }
        return true;
    }
    for (uint32_t i = 0; i < rows; i++) memset(p.y + (size_t)i * p.yp, 16, kW);
    for (uint32_t i = 0; i < rows / 2; i++) { memset(p.cb + (size_t)i * p.cbp, 128, kW / 2); memset(p.cr + (size_t)i * p.crp, 128, kW / 2); }
    return false;
}
bool CopyFrame(const Planes& p, uint32_t rows)
{
    rows = std::min<uint32_t>(rows, kH); bool r = false;
    Safe("frame", [&] { r = Picture(p, rows); Paint(p, (int)rows); std::lock_guard l(g_tm); Wave(p, (int)rows); }); return r;
}
}

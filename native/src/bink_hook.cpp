// The game plays every TV clip through bink2w64.dll and gives it plain memory for each picture. For our own carrier clip
// (tools/make_carrier.py: right size, no footage) nothing is decoded; the current stream picture is written there instead.
// Every other video in the game goes straight through to Bink.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include "bink_hook.hpp"
#include "player.hpp"
#include <windows.h>
#include <cstring>
#include <iterator>

namespace ncs
{
struct Plane { uint8_t* buf; int32_t alloc; uint32_t pitch; };
struct Buffers { int32_t total; uint32_t yw, yh, cw, ch, num; struct { Plane y, cr, cb, a, h; } f[3]; };
static_assert(sizeof(Buffers) == 0x18 + 0xF0);
struct Bink { uint32_t w, h, frames, frame, last, rate, div, err, flags; };
constexpr uint32_t kFrames = 1811, kFps = 60; // the carrier's signature

volatile long g_openCarriers = 0, g_frames = 0;
static SRWLOCK g_lock = SRWLOCK_INIT;
static struct Slot { Bink* b; Buffers* fb; } g_slots[32];

static void* (*oOpen)(const char*, const void*, uint32_t);
static void (*oRegister)(Bink*, Buffers*);
static int (*oDo)(Bink*, uint32_t*, int);
static int (*oWait)(Bink*, int);
static int (*oSkip)(Bink*);
static void (*oGoto)(Bink*, uint32_t, int);
static void (*oClose)(Bink*);

static bool Debugging()
{
    static bool on = [] { HMODULE h; wchar_t p[1024]; GetModuleHandleExW(6, (LPCWSTR)&g_lock, &h); GetModuleFileNameW(h, p, 1000); wcscpy(wcsrchr(p, L'\\') + 1, L"debug.txt"); return GetFileAttributesW(p) != INVALID_FILE_ATTRIBUTES; }();
    return on;
}
static bool Find(Bink* b, Buffers** fb = nullptr)
{
    if (!b) return false;
    AcquireSRWLockShared(&g_lock); bool hit = false;
    for (auto& s : g_slots) if (s.b == b) { hit = true; if (fb) *fb = s.fb; break; }
    ReleaseSRWLockShared(&g_lock); return hit;
}
static void* hOpen(const char* name, const void* opt, uint32_t flags)
{
    if (Debugging()) Log("bink opening");   // a line without its answer = Bink is stuck in the game's file reader
    auto b = (Bink*)oOpen(name, opt, flags);
    if (Debugging()) Log("bink open '%s' flags %08x -> %p %ux%u %u frames", name && !IsBadStringPtrA(name, 512) ? name : "?", flags, b, b ? b->w : 0, b ? b->h : 0, b ? b->frames : 0);
    if (b && b->w == kW && b->h == kH && b->frames == kFrames && b->rate == kFps)
    {
        AcquireSRWLockExclusive(&g_lock); bool put = false;
        for (auto& s : g_slots) if (!s.b) { s = {b, nullptr}; put = true; break; }
        ReleaseSRWLockExclusive(&g_lock);
        if (!put) { Log("too many screens at once"); oClose(b); return nullptr; } // never let Bink decode the carrier
        Log("screen on, %ld open", InterlockedIncrement(&g_openCarriers));
    }
    return b;
}
static void hRegister(Bink* b, Buffers* fb)
{
    oRegister(b, fb);
    AcquireSRWLockExclusive(&g_lock); for (auto& s : g_slots) if (b && s.b == b) s.fb = fb; ReleaseSRWLockExclusive(&g_lock);
}
static int hDo(Bink* b, uint32_t* threads, int n)
{
    Buffers* fb = nullptr;
    if (!Find(b, &fb)) return oDo(b, threads, n);
    if (fb && fb->total > 0 && fb->total <= 3)
    {
        uint32_t k = (fb->num + 1) % (uint32_t)fb->total; auto& f = fb->f[k];
        if (f.y.buf && f.cr.buf && f.cb.buf && f.y.pitch >= kW && f.cr.pitch >= kW / 2 && f.cb.pitch >= kW / 2 && fb->yh >= kH)
        {
            CopyFrame({f.y.buf, f.cr.buf, f.cb.buf, f.y.pitch, f.cr.pitch, f.cb.pitch}, kH);
            if (f.a.buf && f.a.pitch >= kW) for (int i = 0; i < kH; i++) memset(f.a.buf + (size_t)i * f.a.pitch, 255, kW);
        }
        fb->num = k; InterlockedIncrement(&g_frames);
    }
    b->last = b->frame;
    return 1;
}
static int hWait(Bink* b, int us) { return Find(b) ? 1 : oWait(b, us); }
static int hSkip(Bink* b) { return Find(b) ? 0 : oSkip(b); }
static void hGoto(Bink* b, uint32_t f, int fl) { if (!Find(b)) oGoto(b, f, fl); else if (f) b->frame = b->last = f; }   // the carrier only loops
static void hClose(Bink* b)
{
    if (Find(b))
    {
        AcquireSRWLockExclusive(&g_lock); for (auto& s : g_slots) if (s.b == b) s = {}; ReleaseSRWLockExclusive(&g_lock);
        Log("screen off, %ld open", InterlockedDecrement(&g_openCarriers));
    }
    oClose(b);
}

bool HookBink(void* module)
{
    struct H { const char* name; void* to; void** old; void** at; } hs[] = {
        {"BinkOpenWithOptions", hOpen, (void**)&oOpen}, {"BinkRegisterFrameBuffers", hRegister, (void**)&oRegister},
        {"BinkDoFrameAsyncMulti", hDo, (void**)&oDo}, {"BinkDoFrameAsyncWait", hWait, (void**)&oWait},
        {"BinkShouldSkip", hSkip, (void**)&oSkip}, {"BinkGoto", hGoto, (void**)&oGoto}, {"BinkClose", hClose, (void**)&oClose}};
    auto base = (uint8_t*)module; auto nt = (IMAGE_NT_HEADERS*)(base + ((IMAGE_DOS_HEADER*)base)->e_lfanew);
    auto dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT]; size_t found = 0;
    for (auto d = (IMAGE_IMPORT_DESCRIPTOR*)(base + dir.VirtualAddress); dir.VirtualAddress && d->Name; d++)
    {
        if (_stricmp((char*)base + d->Name, "bink2w64.dll") || !d->OriginalFirstThunk) continue;
        auto n = (IMAGE_THUNK_DATA*)(base + d->OriginalFirstThunk), a = (IMAGE_THUNK_DATA*)(base + d->FirstThunk);
        for (; n->u1.AddressOfData; n++, a++)
            if (!IMAGE_SNAP_BY_ORDINAL(n->u1.Ordinal))
                for (auto& h : hs) if (!strcmp(((IMAGE_IMPORT_BY_NAME*)(base + n->u1.AddressOfData))->Name, h.name)) { h.at = (void**)&a->u1.Function; found++; }
    }
    if (found != std::size(hs)) { Log("Bink imports not as expected (%zu of %zu), nothing hooked", found, std::size(hs)); return false; }
    for (auto& h : hs) *h.old = *h.at;                    // all originals first, then switch over
    for (auto& h : hs) { DWORD o; VirtualProtect(h.at, 8, PAGE_READWRITE, &o); InterlockedExchangePointer(h.at, h.to); VirtualProtect(h.at, 8, o, &o); }
    Log("video player hooked"); return true;
}
}

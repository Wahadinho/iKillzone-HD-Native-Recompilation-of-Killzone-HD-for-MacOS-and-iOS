/*
 * KZ_CTX_WATCH=1 (diagnostic, off by default): which guest threads write into
 * PSGL's command buffer, and whether a writer finds `current` moved under it.
 *
 * Why: in the four split-screen FIFO incidents (Windows, 2026-11-28) another
 * packet sits inside an invalidate-vertex-cache sequence (0x1710, then 0x1714
 * three times: one straight run of stores that loads `current` again before
 * each packet), and in one of them the park of a hole sits 8 bytes past the
 * line it names. A single thread cannot do either: both need a second writer
 * that moves `current` between two of the first one's loads. The first run
 * with this watch (fz1) saw the label wait below also run on a second guest
 * thread, r13=0x10F07000, through the same call site and into the render
 * thread's context. 0x10F07000 is the TP the runtime gives every callback it
 * runs into guest code (ppu_guest_call), so the name of the thread and the
 * return addresses up its stack are printed now.
 *
 * Wrapped here, each calling its lifted body:
 *   func_003174B0  the SPU-hole reserve (r3 words, r4 the hole's EA out): one
 *                  128-byte line, a park (JUMP to itself) and 31 NOPs.
 *   func_00355228  the fence (a back-end label write, 0x1D6C + 0x1D70).
 *   func_00355334  the label wait that emits the invalidate (0x1710 + 0x1714 x3).
 *   func_003173F0  the reserve when the block is nearly full.
 *   func_00364D20  the block hand-out (it waits for get).
 * A thread is its guest r13 with the runtime's guest thread id (a callback
 * takes the id of the guest thread whose host thread runs it; a host-only
 * thread gets 0x7FFFxxxx). Each (function, thread) is printed the first time,
 * with the thread's name, a host thread number and the callers; on a thread
 * other than the vertex upload's, the first 8 calls of each are. After the
 * hole reserve, the fence and the label wait, what the call wrote is checked
 * where `current` was, and whether `current` moved by more than the call
 * wrote (another writer at the same time). A call of one of these three that
 * starts while another thread is inside one of them is reported. Counts per
 * function and thread, and the checks, every 30 s and at quit. The two
 * callbacks the PSGL device calls from the flip and vblank handlers are
 * printed when first seen and when they change (note_callbacks).
 */
#include "native_ppu.h"
#include "label_wait.h"
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <initializer_list>

/* runtime/syscalls/sys_ppu_thread.c: slot tid-1 of the guest thread table, its name. */
extern "C" int ppu_prof_snapshot(int idx, unsigned* tid, unsigned* cia, const char** name);

namespace {

enum { F_HOLE, F_FENCE, F_WAIT, F_RESERVE, F_HANDOUT, F_VP, F_N };
const char* const kName[F_N] = { "func_003174B0 hole", "func_00355228 fence", "func_00355334 label wait",
                                 "func_003173F0 reserve", "func_00364D20 hand-out", "func_00312218 vp upload" };
/* The TOC slot each one reads its PSGL context from (`current` at +0x1C). */
const uint32_t kQSlot[F_N] = { 0x7CB0u, 0x78F0u, 0x78F0u, 0x7CB0u, 0x77E8u, 0x7CF0u };

/* What a checked call wrote, where `current` was when it started. */
enum { C_OK, C_NONE, C_HANDOUT, C_AFTER, C_BEFORE, C_BROKEN, C_MOVED, C_N };
const char* const kCheck[C_N] = { "as written", "nothing written", "as written in the next block (a hand-out)",
                                  "as written, then `current` moved on past it by another writer",
                                  "as written, after another writer's words", "NOT as written",
                                  "nothing to write (its label reached), `current` moved by another writer" };

bool on()
{
    static const bool v = getenv("KZ_CTX_WATCH") && atoi(getenv("KZ_CTX_WATCH"));
    return v;
}

uint64_t now_us()
{
    return (uint64_t)std::chrono::duration_cast<std::chrono::microseconds>(
               std::chrono::steady_clock::now().time_since_epoch()).count();
}

constexpr int kThreads = 16;
std::atomic<uint64_t> g_key[kThreads];                 /* (guest thread id << 32) | r13, 0 free */
std::atomic<uint64_t> g_calls[F_N][kThreads];
std::atomic<uint64_t> g_check[F_N][C_N];
std::atomic<uint64_t> g_wait_us[kThreads], g_wait_max[kThreads];
std::atomic<uint64_t> g_wcheck[kThreads][C_N];                 /* the label wait's checks per thread */
std::atomic<uint64_t> g_short[kThreads];                       /* label waits entered with the label short: they write */
std::atomic<int> g_said_short{0};
std::atomic<uint64_t> g_pre_us[kThreads], g_pre_max[kThreads], g_pre_n[kThreads], g_pre_late[kThreads];
std::atomic<int> g_render{-1};                         /* the vertex upload's thread */
std::atomic<uint64_t> g_inside{0};                     /* key inside the hole reserve, fence or wait; 0 none */
std::atomic<int> g_inside_fn{-1}, g_inside_host{-1};
std::atomic<int> g_host_of[kThreads];                 /* host thread number + 1, -1 several, 0 none yet */
std::atomic<uint64_t> g_overlap{0}, g_t0{0};
std::atomic<int> g_said{0}, g_said_other{0}, g_said_check{0};
std::atomic<int> g_hosts{0};
thread_local int t_host = -1;
thread_local uint64_t t_handouts = 0, t_notes = 0;

int slot_of(uint64_t key)
{
    for (int i = 0; i < kThreads; i++) {
        uint64_t t = g_key[i].load(std::memory_order_relaxed);
        if (t == key) return i;
        if (!t && g_key[i].compare_exchange_strong(t, key)) return i;
        if (t == key) return i;
    }
    return kThreads - 1;
}

const char* guest_name(uint64_t tid)
{
    if (tid == 1) return "main";
    if (tid >= 2 && tid < 0x10000u) {
        unsigned t = 0, c = 0;
        const char* n = nullptr;
        if (ppu_prof_snapshot((int)tid - 1, &t, &c, &n) && n && *n) return n;
        return "?";
    }
    return tid >= 0x7FFF0000u ? "host-only" : "?";
}

/* Guest memory that is always committed: main memory and the stack region. */
bool stack_ok(uint32_t a)
{
    return (a >= 0x00010000u && a < 0x10010000u - 32u) || (a >= 0xD0000000u && a < 0xE0000000u - 32u);
}

/* The return addresses up the guest stack from sp: each frame's back chain is
 * the doubleword at 0(sp) (its low word at +4), and the LR a function saved
 * sits at 16 in its caller's frame (the low word at +20). */
void callers(uint32_t sp, char* s, int n)
{
    int l = 0;
    s[0] = 0;
    for (int k = 0; k < 10 && stack_ok(sp) && l < n - 12; k++) {
        const uint32_t b = vm_read32(sp + 4u);
        if (b <= sp || b - sp > 0x40000u || !stack_ok(b)) break;
        l += snprintf(s + l, (size_t)(n - l), " %08X", vm_read32(b + 20u));
        sp = b;
    }
}

void summary(const char* when)
{
    fprintf(stderr, "[kz-ctx] %s: calls that started while another thread was inside the hole reserve, fence or label"
                    " wait %llu\n", when, (unsigned long long)g_overlap.load());
    for (int f = 0; f < F_N; f++)
        for (int i = 0; i < kThreads; i++) {
            const uint64_t n = g_calls[f][i].load();
            if (!n) continue;
            const uint64_t key = g_key[i].load();
            char w[640] = "";
            if (f == F_WAIT) {
                int lw = snprintf(w, sizeof w, ", waited %.1f ms in all, %.2f ms at most", g_wait_us[i].load() / 1e3,
                                  g_wait_max[i].load() / 1e3);
                for (int c = 0; c < C_N && lw < (int)sizeof w - 80; c++)
                    if (const uint64_t k = g_wcheck[i][c].load())
                        lw += snprintf(w + lw, sizeof w - lw, "; %s %llu", kCheck[c], (unsigned long long)k);
                if (g_short[i].load() && lw < (int)sizeof w - 80)
                    lw += snprintf(w + lw, sizeof w - lw, "; entered with its label short (so it writes) %llu",
                                   (unsigned long long)g_short[i].load());
                if (g_pre_n[i].load() && lw < (int)sizeof w - 120)
                    snprintf(w + lw, sizeof w - lw, "; the fix waited for the label first %llu times (%.1f ms in all,"
                             " %.2f ms at most, 20 ms or more %llu)", (unsigned long long)g_pre_n[i].load(),
                             g_pre_us[i].load() / 1e3, g_pre_max[i].load() / 1e3,
                             (unsigned long long)g_pre_late[i].load());
            }
            const int h = g_host_of[i].load();
            char hs[32];
            if (h > 0) snprintf(hs, sizeof hs, "host thread #%d", h - 1);
            else snprintf(hs, sizeof hs, "%s", h < 0 ? "several host threads" : "host thread ?");
            fprintf(stderr, "[kz-ctx]   %s on r13=0x%08X, guest thread 0x%llX (%s), %s%s: %llu calls%s\n", kName[f],
                    (uint32_t)key, (unsigned long long)(key >> 32), guest_name(key >> 32), hs,
                    i == g_render.load() ? ", the vertex upload's" : "", (unsigned long long)n, w);
        }
    for (int f : { F_HOLE, F_FENCE, F_WAIT }) {
        char a[400];
        int la = 0;
        for (int c = 0; c < C_N; c++) {
            const uint64_t n = g_check[f][c].load();
            if (n && la < (int)sizeof a - 100) la += snprintf(a + la, sizeof a - la, "%s %s %llu", la ? ";" : "", kCheck[c],
                                                     (unsigned long long)n);
        }
        if (la) fprintf(stderr, "[kz-ctx]   %s, what it wrote:%s\n", kName[f], a);
    }
}

void at_quit()
{
    if (on()) summary("at quit");
}

void every_30s()
{
    static std::atomic<uint64_t> next{0};
    const uint64_t t = now_us();
    uint64_t nx = next.load(std::memory_order_relaxed);
    if (t < nx || !next.compare_exchange_strong(nx, t + 30000000u)) return;
    if (nx) summary("30 s");
}

/* v4: the PSGL device's two run-time callbacks. The flip handler (code 0x00360D28) calls the function whose
 * descriptor sits at dev+0x238, the vblank handler (code 0x00360DC4) the one at dev+0x44+0x1F8 = dev+0x23C,
 * dev = *(*(TOC-0x7834)); both run at 60 Hz on the runtime's interrupt thread, and the title stores both at run
 * time, so the EBOOT alone does not name them. Each descriptor (and the code and TOC it holds) is printed the
 * first time and whenever one changes, so the code they reach can be checked for writes into the command
 * buffer. The word at dev+0x44 is printed too, in case the vblank one is read through it. */
bool mapped(uint32_t a)
{
    return stack_ok(a) && stack_ok(a + 0x240u);
}
void note_callbacks(uint32_t toc)
{
    static std::atomic<uint64_t> last{~0ull};
    static std::atomic<int> said{0}, said_odd{0};
    const uint32_t p = vm_read32(toc - 0x7834u);
    const uint32_t dev = mapped(p) ? vm_read32(p) : 0u;
    if (!dev || !mapped(dev)) {
        if (dev && !said_odd.exchange(1))
            fprintf(stderr, "[kz-ctx] PSGL device at 0x%08X (through 0x%08X) is outside main memory: callbacks not read\n",
                    dev, p);
        return;
    }
    const uint32_t fl = vm_read32(dev + 0x238u), vb = vm_read32(dev + 0x23Cu), w44 = vm_read32(dev + 0x44u);
    const uint64_t now = ((uint64_t)fl << 32) | vb;
    uint64_t was = last.load(std::memory_order_relaxed);
    if (now == was || !last.compare_exchange_strong(was, now)) return;
    if (said.fetch_add(1) >= 16) return;
    auto word = [](uint32_t opd, uint32_t k) { return opd && mapped(opd) ? vm_read32(opd + k) : 0u; };
    const uint32_t w44v = w44 && mapped(w44) && mapped(w44 + 0x200u) ? vm_read32(w44 + 0x1F8u) : 0u;
    fprintf(stderr, "[kz-ctx] PSGL device 0x%08X: flip callback (dev+0x238) descriptor 0x%08X, code 0x%08X, toc 0x%08X;"
                    " vblank callback (dev+0x23C) descriptor 0x%08X, code 0x%08X, toc 0x%08X; word at dev+0x44 0x%08X"
                    " (+0x1F8 through it 0x%08X)\n",
            dev, fl, word(fl, 0), word(fl, 4), vb, word(vb, 0), word(vb, 4), w44, w44v);
}

/* A call of function f: counts, the first sight of (function, thread), the
 * first calls on a thread other than the vertex upload's. Returns the slot. */
int note(ppu_context* ctx, int f)
{
    note_callbacks((uint32_t)ctx->gpr[2]);
    const uint32_t r13 = (uint32_t)ctx->gpr[13];
    const uint64_t tid = ctx->thread_id, key = (tid << 32) | r13;
    const int i = slot_of(key);
    static std::atomic<int> registered{0};
    if (!registered.exchange(1)) kz_native_at_quit(at_quit);
    if (t_host < 0) t_host = g_hosts.fetch_add(1);
    {
        int h = g_host_of[i].load(std::memory_order_relaxed);
        if (!h) g_host_of[i].compare_exchange_strong(h, t_host + 1);
        else if (h > 0 && h != t_host + 1) g_host_of[i].store(-1);
    }
    uint64_t t0 = g_t0.load(std::memory_order_relaxed);
    if (!t0) { g_t0.compare_exchange_strong(t0, now_us()); t0 = g_t0.load(); }
    if (f == F_VP) { int r = -1; g_render.compare_exchange_strong(r, i); }
    if (f == F_HANDOUT) t_handouts++;
    const uint64_t n = g_calls[f][i].fetch_add(1, std::memory_order_relaxed) + 1;
    const int render = g_render.load(std::memory_order_relaxed);
    const bool other = render >= 0 && i != render;
    if ((n == 1 && g_said.fetch_add(1) < 64) || (other && n <= 8 && g_said_other.fetch_add(1) < 128)) {
        const uint32_t toc = (uint32_t)ctx->gpr[2];
        char c[160];
        callers((uint32_t)ctx->gpr[1], c, sizeof c);
        fprintf(stderr, "[kz-ctx] %s call %llu at %.3f s on r13=0x%08X, guest thread 0x%llX (%s)%s, host thread #%d"
                        " (lr=0x%08X); context word 0x%08X, the vertex upload's 0x%08X; callers:%s\n",
                kName[f], (unsigned long long)n, (now_us() - t0) / 1e6, r13, (unsigned long long)tid, guest_name(tid),
                other ? ", NOT the vertex upload's thread" : "", t_host, (uint32_t)ctx->lr,
                vm_read32(toc - kQSlot[f]) + 0x1Cu, vm_read32(toc - 0x7CF0u) + 0x1Cu, c);
    }
    if (!(++t_notes & 255u)) every_30s();
    return i;
}

/* The hole reserve, the fence and the label wait: another thread already inside one? */
void enter(uint64_t key, int f)
{
    uint64_t was = 0;
    if (!g_inside.compare_exchange_strong(was, key) && was != key) {
        const uint64_t n = g_overlap.fetch_add(1) + 1;
        const int g = g_inside_fn.load();
        if (n <= 16)
            fprintf(stderr, "[kz-ctx] %s starts on r13=0x%08X (guest thread 0x%llX, %s, host thread #%d) while r13=0x%08X"
                            " (guest thread 0x%llX, %s, host thread #%d) is inside %s\n",
                    kName[f], (uint32_t)key, (unsigned long long)(key >> 32), guest_name(key >> 32), t_host, (uint32_t)was,
                    (unsigned long long)(was >> 32), guest_name(was >> 32), g_inside_host.load(), kName[g >= 0 ? g : f]);
        return;
    }
    g_inside_fn.store(f);
    g_inside_host.store(t_host);
}
void leave(uint64_t key)
{
    uint64_t me = key;
    g_inside.compare_exchange_strong(me, 0u);
}

/* n count-1 packets with these headers, at a? */
bool packets_at(uint32_t a, const uint32_t* hdr, int n)
{
    for (int k = 0; k < n; k++)
        if (vm_read32(a + 8u * (uint32_t)k) != hdr[k]) return false;
    return true;
}

/* What a call that wrote n packets wrote, `current` cur0 before and cur1 after. */
int check_packets(uint32_t cur0, uint32_t cur1, const uint32_t* hdr, int n, bool handout)
{
    const uint32_t len = 8u * (uint32_t)n;
    if (cur1 == cur0) return C_NONE;
    if (cur1 - len < cur1 && packets_at(cur1 - len, hdr, n)) {
        if (handout) return C_HANDOUT;
        if (cur1 - cur0 == len) return C_OK;
        if (cur1 > cur0 && cur1 - cur0 < 0x10000u) return C_BEFORE;
    }
    if (!handout && cur1 > cur0 && cur1 - cur0 < 0x10000u && packets_at(cur0, hdr, n)) return C_AFTER;
    return C_BROKEN;
}

void report_check(int f, int c, int slot, ppu_context* ctx, uint32_t at, uint32_t cur0, uint32_t cur1)
{
    g_check[f][c].fetch_add(1, std::memory_order_relaxed);
    if (c == C_OK || c == C_NONE || c == C_HANDOUT || c == C_MOVED) return;
    if (g_said_check.fetch_add(1) >= 32) return;
    const uint64_t key = g_key[slot].load();
    char a[200];
    int la = 0;
    for (uint32_t k = 0; k < 12; k++) la += snprintf(a + la, sizeof a - la, " %08X", vm_read32((at & ~3u) + k * 4u));
    fprintf(stderr, "[kz-ctx] %s on r13=0x%08X (guest thread 0x%llX, %s; lr=0x%08X): %s; current 0x%08X before, 0x%08X"
                    " after; from 0x%08X:%s\n",
            kName[f], (uint32_t)key, (unsigned long long)(key >> 32), guest_name(key >> 32), (uint32_t)ctx->lr,
            kCheck[c], cur0, cur1, at & ~3u, a);
}

}  // namespace

void func_003174B0(ppu_context* ctx)
{
    if (!on()) { func_003174B0_lifted(ctx); return; }
    const int slot = note(ctx, F_HOLE);
    const uint64_t key = g_key[slot].load();
    const uint32_t nwords = (uint32_t)ctx->gpr[3], out = (uint32_t)ctx->gpr[4], toc = (uint32_t)ctx->gpr[2];
    const uint32_t cw = vm_read32(toc - kQSlot[F_HOLE]) + 0x1Cu, cur0 = vm_read32(cw);
    enter(key, F_HOLE);
    func_003174B0_lifted(ctx);
    leave(key);
    const uint32_t hole = vm_read32(out), cur1 = vm_read32(cw);
    bool ok = !(hole & 127u) && (vm_read32(hole) >> 29) == 1u;
    for (uint32_t k = 1; ok && k < nwords; k++)
        ok = (k & 31u) ? vm_read32(hole + k * 4u) == 0u : (vm_read32(hole + k * 4u) >> 29) == 1u;
    const uint32_t end = hole + nwords * 4u;
    const int c = !ok ? C_BROKEN : cur1 == end ? C_OK : (cur1 > end && cur1 - end < 0x10000u) ? C_AFTER : C_BROKEN;
    report_check(F_HOLE, c, slot, ctx, hole, cur0, cur1);
}

void func_00355228(ppu_context* ctx)
{
    if (!on()) { func_00355228_lifted(ctx); return; }
    const int slot = note(ctx, F_FENCE);
    const uint64_t key = g_key[slot].load();
    const uint32_t toc = (uint32_t)ctx->gpr[2];
    const uint32_t cw = vm_read32(toc - kQSlot[F_FENCE]) + 0x1Cu, cur0 = vm_read32(cw);
    const uint64_t h0 = t_handouts;
    enter(key, F_FENCE);
    func_00355228_lifted(ctx);
    leave(key);
    const uint32_t cur1 = vm_read32(cw);
    static const uint32_t hdr[2] = { 0x00041D6Cu, 0x00041D70u };
    const int c = check_packets(cur0, cur1, hdr, 2, t_handouts != h0);
    report_check(F_FENCE, c, slot, ctx, c == C_AFTER ? cur0 : cur1 - 24u, cur0, cur1);
}

void func_00355334(ppu_context* ctx)
{
    if (!on()) { kz_user_handler_label_wait(ctx); func_00355334_lifted(ctx); return; }
    const int slot = note(ctx, F_WAIT);
    const uint64_t key = g_key[slot].load();
    {   /* the fix (psgl_label_wait.cpp), timed */
        const uint64_t p0 = now_us();
        kz_user_handler_label_wait(ctx);
        const uint64_t p = now_us() - p0;
        if (p >= 20) {
            g_pre_n[slot].fetch_add(1, std::memory_order_relaxed);
            g_pre_us[slot].fetch_add(p, std::memory_order_relaxed);
            if (p >= 20000) g_pre_late[slot].fetch_add(1, std::memory_order_relaxed);
            uint64_t pm = g_pre_max[slot].load(std::memory_order_relaxed);
            while (p > pm && !g_pre_max[slot].compare_exchange_weak(pm, p)) {}
        }
    }
    const uint32_t toc = (uint32_t)ctx->gpr[2];
    const uint32_t cw = vm_read32(toc - kQSlot[F_WAIT]) + 0x1Cu, cur0 = vm_read32(cw);
    const uint64_t h0 = t_handouts, t0 = now_us();
    enter(key, F_WAIT);
    /* func_00355334's own test, just before it runs: the cached value (*(TOC-0x78F4))[0], then the label at
     * *(*(TOC-0x78F0)+0x10)+0xC00, against fence[+4]. Either reached: it returns writing nothing. */
    const uint32_t fence = (uint32_t)ctx->gpr[3], want = vm_read32(fence + 4u);
    const uint32_t cached = vm_read32(vm_read32(toc - 0x78F4u));
    const uint32_t label = vm_read32(vm_read32(vm_read32(toc - 0x78F0u) + 0x10u) + 0xC00u);
    const bool writes = !kz_label_reached(cached, want) && !kz_label_reached(label, want);
    func_00355334_lifted(ctx);
    leave(key);
    const uint64_t us = now_us() - t0;
    g_wait_us[slot].fetch_add(us, std::memory_order_relaxed);
    uint64_t m = g_wait_max[slot].load(std::memory_order_relaxed);
    while (us > m && !g_wait_max[slot].compare_exchange_weak(m, us)) {}
    const uint32_t cur1 = vm_read32(cw);
    static const uint32_t hdr[4] = { 0x00041710u, 0x00041714u, 0x00041714u, 0x00041714u };
    const int c = !writes ? (cur1 == cur0 ? C_NONE : C_MOVED) : check_packets(cur0, cur1, hdr, 4, t_handouts != h0);
    g_wcheck[slot][c].fetch_add(1, std::memory_order_relaxed);
    if (writes) {
        g_short[slot].fetch_add(1, std::memory_order_relaxed);
        const int render = g_render.load(std::memory_order_relaxed);
        if (render >= 0 && slot != render && g_said_short.fetch_add(1) < 32)
            fprintf(stderr, "[kz-ctx] func_00355334 label wait on r13=0x%08X (guest thread 0x%llX, %s) entered with its"
                            " label short (0x%08X, cached 0x%08X, fence 0x%08X), so it wrote: %s; current 0x%08X before,"
                            " 0x%08X after, %.3f ms in it\n",
                    (uint32_t)key, (unsigned long long)(key >> 32), guest_name(key >> 32), label, cached, want,
                    kCheck[c], cur0, cur1, us / 1e3);
    }
    report_check(F_WAIT, c, slot, ctx, c == C_AFTER ? cur0 : cur1 - 40u, cur0, cur1);
}

void func_003173F0(ppu_context* ctx)
{
    if (on()) note(ctx, F_RESERVE);
    func_003173F0_lifted(ctx);
}

void func_00364D20(ppu_context* ctx)
{
    if (on()) note(ctx, F_HANDOUT);
    func_00364D20_lifted(ctx);
}

/* From psgl_vp.cpp's func_00312218. */
void kz_ctx_note_vp(ppu_context* ctx)
{
    if (on()) note(ctx, F_VP);
}

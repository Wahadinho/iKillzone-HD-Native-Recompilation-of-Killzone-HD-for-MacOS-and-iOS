/*
 * KZ_CTX_WATCH=1 (diagnostic, off by default): which guest threads write into
 * PSGL's command buffer, and whether a writer finds `current` moved under it.
 *
 * Why: in the four split-screen FIFO incidents (Windows, 2026-11-28) another
 * packet sits inside an invalidate-vertex-cache sequence (0x1710, then 0x1714
 * three times: one straight run of stores that loads `current` again before
 * each packet), and in one of them the park of a hole sits 8 bytes past the
 * line it names. A single thread cannot do either: both need a second writer
 * that moves `current` between two of the first one's loads.
 *
 * Wrapped here, each calling its lifted body:
 *   func_003174B0  the SPU-hole reserve (r3 words, r4 the hole's EA out): one
 *                  128-byte line, a park (JUMP to itself) and 31 NOPs. Checked
 *                  after: the line holds exactly that, `current` is past it.
 *   func_00355228  the fence (a back-end label write, 0x1D6C + 0x1D70).
 *                  Checked after: the 16 bytes behind `current` are it.
 *   func_00355334  the label wait that emits the invalidate (0x1710 + 0x1714 x3).
 *   func_003173F0  the reserve when the block is nearly full.
 *   func_00364D20  the block hand-out (it waits for get).
 * Each (function, guest thread) pair is printed the first time it is seen, and
 * a call that starts while another thread is inside one of the first two is
 * reported. Counts per function and thread at quit.
 */
#include "native_ppu.h"
#include <atomic>
#include <cstdio>
#include <cstdlib>

namespace {

enum { F_HOLE, F_FENCE, F_WAIT, F_RESERVE, F_HANDOUT, F_VP, F_N };
const char* const kName[F_N] = { "func_003174B0 hole", "func_00355228 fence", "func_00355334 label wait",
                                 "func_003173F0 reserve", "func_00364D20 hand-out", "func_00312218 vp upload" };
/* The TOC slot each one reads its PSGL context from (`current` at +0x1C). */
const uint32_t kQSlot[F_N] = { 0x7CB0u, 0x78F0u, 0x78F0u, 0x7CB0u, 0x77E8u, 0x7CF0u };

bool on()
{
    static const bool v = getenv("KZ_CTX_WATCH") && atoi(getenv("KZ_CTX_WATCH"));
    return v;
}

constexpr int kThreads = 16;
std::atomic<uint32_t> g_tid[kThreads];                 /* guest r13 of each thread seen */
std::atomic<uint64_t> g_calls[F_N][kThreads];
std::atomic<uint32_t> g_inside{0};                     /* r13 inside the hole reserve or the fence, 0 none */
std::atomic<int> g_inside_fn{-1};
std::atomic<uint64_t> g_overlap{0}, g_bad_hole{0}, g_bad_fence{0};
std::atomic<int> g_said{0};

int slot_of(uint32_t r13)
{
    for (int i = 0; i < kThreads; i++) {
        uint32_t t = g_tid[i].load(std::memory_order_relaxed);
        if (t == r13) return i;
        if (!t && g_tid[i].compare_exchange_strong(t, r13)) return i;
        if (t == r13) return i;
    }
    return kThreads - 1;
}

void at_quit()
{
    if (!on()) return;
    fprintf(stderr, "[kz-ctx] at quit: threads inside the hole reserve or fence at once %llu, holes not as reserved"
                    " %llu, fences not where written %llu\n",
            (unsigned long long)g_overlap.load(), (unsigned long long)g_bad_hole.load(),
            (unsigned long long)g_bad_fence.load());
    for (int f = 0; f < F_N; f++)
        for (int i = 0; i < kThreads; i++) {
            const uint64_t n = g_calls[f][i].load();
            if (n) fprintf(stderr, "[kz-ctx]   %s on r13=0x%08X: %llu calls\n", kName[f], g_tid[i].load(),
                           (unsigned long long)n);
        }
}

/* A call of function f on this guest thread: counts, the first sight of the
 * pair, and the context word it uses against the vertex upload's. */
uint32_t note(ppu_context* ctx, int f)
{
    const uint32_t r13 = (uint32_t)ctx->gpr[13];
    const int i = slot_of(r13);
    static std::atomic<int> registered{0};
    if (!registered.exchange(1)) kz_native_at_quit(at_quit);
    if (g_calls[f][i].fetch_add(1, std::memory_order_relaxed) == 0 && g_said.fetch_add(1) < 48) {
        const uint32_t toc = (uint32_t)ctx->gpr[2];
        fprintf(stderr, "[kz-ctx] %s first runs on guest thread r13=0x%08X (lr=0x%08X); its context word at"
                        " 0x%08X, the vertex upload's at 0x%08X\n",
                kName[f], r13, (uint32_t)ctx->lr, vm_read32(toc - kQSlot[f]) + 0x1Cu, vm_read32(toc - 0x7CF0u) + 0x1Cu);
    }
    return r13;
}

/* The hole reserve and the fence: another thread already inside one? */
void enter(uint32_t r13, int f)
{
    uint32_t was = 0;
    if (!g_inside.compare_exchange_strong(was, r13) && was != r13) {
        const uint64_t n = g_overlap.fetch_add(1) + 1;
        if (n <= 16)
            fprintf(stderr, "[kz-ctx] %s starts on r13=0x%08X while r13=0x%08X is inside %s\n", kName[f], r13, was,
                    kName[g_inside_fn.load() >= 0 ? g_inside_fn.load() : f]);
        return;
    }
    g_inside_fn.store(f);
}
void leave(uint32_t r13)
{
    uint32_t me = r13;
    g_inside.compare_exchange_strong(me, 0u);
}

}  // namespace

void func_003174B0(ppu_context* ctx)
{
    if (!on()) { func_003174B0_lifted(ctx); return; }
    const uint32_t r13 = note(ctx, F_HOLE);
    const uint32_t nwords = (uint32_t)ctx->gpr[3], out = (uint32_t)ctx->gpr[4], toc = (uint32_t)ctx->gpr[2];
    const uint32_t cw = vm_read32(toc - kQSlot[F_HOLE]) + 0x1Cu, cur0 = vm_read32(cw);
    enter(r13, F_HOLE);
    func_003174B0_lifted(ctx);
    leave(r13);
    const uint32_t hole = vm_read32(out), cur1 = vm_read32(cw);
    bool ok = !(hole & 127u) && cur1 == hole + nwords * 4u && (vm_read32(hole) >> 29) == 1u;
    for (uint32_t k = 1; ok && k < nwords; k++)
        ok = (k & 31u) ? vm_read32(hole + k * 4u) == 0u : (vm_read32(hole + k * 4u) >> 29) == 1u;
    if (ok) return;
    const uint64_t n = g_bad_hole.fetch_add(1) + 1;
    if (n > 16) return;
    fprintf(stderr, "[kz-ctx] hole reserve on r13=0x%08X (lr=0x%08X, %u words): the hole at 0x%08X does not hold"
                    " its park and NOPs, or `current` is not just past it: current 0x%08X before, 0x%08X after\n",
            r13, (uint32_t)ctx->lr, nwords, hole, cur0, cur1);
    char a[200];
    int la = 0;
    for (uint32_t k = 0; k < 12; k++) la += snprintf(a + la, sizeof a - la, " %08X", vm_read32((hole & ~3u) + k * 4u));
    fprintf(stderr, "[kz-ctx]   at the hole:%s\n", a);
}

void func_00355228(ppu_context* ctx)
{
    if (!on()) { func_00355228_lifted(ctx); return; }
    const uint32_t r13 = note(ctx, F_FENCE);
    const uint32_t toc = (uint32_t)ctx->gpr[2];
    const uint32_t cw = vm_read32(toc - kQSlot[F_FENCE]) + 0x1Cu, cur0 = vm_read32(cw);
    enter(r13, F_FENCE);
    func_00355228_lifted(ctx);
    leave(r13);
    const uint32_t cur1 = vm_read32(cw);
    if (cur1 == cur0) return;   /* the callback refused: nothing written */
    if (vm_read32(cur1 - 16u) == 0x00041D6Cu && vm_read32(cur1 - 8u) == 0x00041D70u) return;
    const uint64_t n = g_bad_fence.fetch_add(1) + 1;
    if (n > 16) return;
    char a[200];
    int la = 0;
    for (uint32_t k = 0; k < 8; k++) la += snprintf(a + la, sizeof a - la, " %08X", vm_read32(cur1 - 24u + k * 4u));
    fprintf(stderr, "[kz-ctx] fence on r13=0x%08X (lr=0x%08X): the 16 bytes behind `current` are not it (current 0x%08X"
                    " before, 0x%08X after); from current-24:%s\n",
            r13, (uint32_t)ctx->lr, cur0, cur1, a);
}

void func_00355334(ppu_context* ctx)
{
    if (on()) note(ctx, F_WAIT);
    func_00355334_lifted(ctx);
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

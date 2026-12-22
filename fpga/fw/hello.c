/* Legitimate program: a greeting and a checksum that keeps many registers
 * live at once (s0-s11 and t-registers), so a wrong register mapping changes
 * the result instead of passing unnoticed. No multiply: RV32I only. */
#include "mailbox.h"

static const char msg[] = "DeadDialect FPGA: hello from this session";

static uint32_t rotl(uint32_t x, int r) { return (x << r) | (x >> (32 - r)); }

__attribute__((noinline)) static uint32_t mix(const char *p)
{
    uint32_t a = 0x9E3779B9, b = 0x7F4A7C15, c = 0x94D049BB, d = 0xBF58476D;
    uint32_t e = 0x2545F491, f = 0x632BE5AB, g = 0x85EBCA6B, h = 0xC2B2AE35;
    uint32_t i = 0x27D4EB2F, j = 0x165667B1, k = 0xD3A2646C, l = 0xFD7046C5;
    for (int n = 0; p[n]; n++) {
        uint32_t ch = (uint8_t)p[n];
        a += ch; b ^= rotl(a, 5); c += b; d ^= rotl(c, 7);
        e += d; f ^= rotl(e, 11); g += f; h ^= rotl(g, 13);
        i += h; j ^= rotl(i, 17); k += j; l ^= rotl(k, 19);
        a ^= l;
    }
    return a ^ b ^ c ^ d ^ e ^ f ^ g ^ h ^ i ^ j ^ k ^ l;
}

int main(void)
{
    mailbox_puts(msg);
    MAILBOX_RESULT = mix(msg);
    return 0;
}

/* Shared mailbox at the top of the 64 KiB program RAM, read by the PS. */
#pragma once
#include <stdint.h>
#define MAILBOX_MSG      ((volatile char *)0xFF00)      /* NUL-terminated text */
#define MAILBOX_MSG_MAX  0xF0
#define MAILBOX_RESULT   (*(volatile uint32_t *)0xFFF0) /* program result word */
#define MAILBOX_DONE     (*(volatile uint32_t *)0xFFFC) /* "DDOK" when finished */

static inline void mailbox_puts(const char *s)
{
    int i = 0;
    for (; s[i] && i < MAILBOX_MSG_MAX - 1; i++)
        MAILBOX_MSG[i] = s[i];
    MAILBOX_MSG[i] = 0;
}

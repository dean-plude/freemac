/* A Mac takes any language and region for a locale, whether or not this
 * computer made one for it (freemac 1.376, Meld: Python's GTK apps call
 * setlocale(LC_ALL, "") with LANG=en_US.UTF-8 and stop on NULL). */
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <xlocale.h>

static const char *show(const char *s) { return s ? s : "(refused)"; }

/* What a Mac's <ctype.h> and <wctype.h> call for a character past ASCII;
 * the bits are BSD's _CTYPE_A (alpha) and _CTYPE_R (print). Tux Paint
 * looked for a locale in which the division sign is printable (1.394). */
extern unsigned long __maskrune(int c, unsigned long mask);
extern int __tolower(int c);
#define MAC_ALPHA 0x100UL
#define MAC_PRINT 0x40000UL

int main(void)
{
    printf("en_US.UTF-8: %s\n", show(setlocale(LC_ALL, "en_US.UTF-8")));
    printf("asked back: %s\n", show(setlocale(LC_NUMERIC, NULL)));

    mbstate_t st;
    memset(&st, 0, sizeof st);
    wchar_t w = 0;
    size_t n = mbrtowc(&w, "\xc3\xa9", 2, &st);
    printf("text is UTF-8: %s\n", n == 2 && w == 0xe9 ? "yes" : "no");

    printf("division sign printable: %s\n", __maskrune(0xf7, MAC_PRINT) ? "yes" : "no");
    printf("e acute a letter: %s\n", __maskrune(0xe9, MAC_ALPHA) ? "yes" : "no");
    printf("Greek capital delta lowered: %s\n", __tolower(0x394) == 0x3b4 ? "yes" : "no");

    printf("C: %s\n", show(setlocale(LC_ALL, "C")));
    printf("division sign printable in C: %s\n", __maskrune(0xf7, MAC_PRINT) ? "yes" : "no");
    printf("not a locale: %s\n", show(setlocale(LC_ALL, "not a locale")));

    setlocale(LC_TIME, "ja_JP.UTF-8");
    printf("one category: %s\n", show(setlocale(LC_ALL, NULL)));

    setenv("LANG", "de_DE.UTF-8", 1);
    unsetenv("LC_ALL");
    unsetenv("LC_TIME");
    printf("from LANG: %s\n", show(setlocale(LC_ALL, "")));

    locale_t l = newlocale(LC_ALL_MASK, "fr_FR.UTF-8", NULL);
    printf("newlocale fr_FR.UTF-8: %s\n", l ? "yes" : "no");
    if (l)
        freelocale(l);
    return 0;
}

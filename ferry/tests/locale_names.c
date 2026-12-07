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

int main(void)
{
    printf("en_US.UTF-8: %s\n", show(setlocale(LC_ALL, "en_US.UTF-8")));
    printf("asked back: %s\n", show(setlocale(LC_NUMERIC, NULL)));

    mbstate_t st;
    memset(&st, 0, sizeof st);
    wchar_t w = 0;
    size_t n = mbrtowc(&w, "\xc3\xa9", 2, &st);
    printf("text is UTF-8: %s\n", n == 2 && w == 0xe9 ? "yes" : "no");

    printf("C: %s\n", show(setlocale(LC_ALL, "C")));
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

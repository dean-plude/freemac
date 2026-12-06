// SPDX-License-Identifier: GPL-3.0-or-later
// std::ctype<char> of a named locale (freemac 1.361, Ferry 0.177.0): its
// tolower and toupper read the locale the facet was made for, and Natron's
// plug-in loader crashed in them before; a string is lowered and raised a
// character at a time and as a range, in the "C" locale and a named one.
#include <cstdio>
#include <locale>
#include <string>

static void cases(const char *name, const std::locale &loc)
{
    const std::ctype<char> &ct = std::use_facet<std::ctype<char>>(loc);
    std::string s = "Natron.OFX-Bundle 2.5";
    std::string lo = s, up = s;
    for (char &c : lo)
        c = ct.tolower(c);
    ct.toupper(&up[0], &up[0] + up.size());
    std::printf("%s: lower \"%s\", upper \"%s\", is alpha %d %d\n", name, lo.c_str(), up.c_str(),
                ct.is(std::ctype_base::alpha, 'N'), ct.is(std::ctype_base::alpha, '2'));
    std::printf("  std::tolower 'Q' %c, std::toupper 'x' %c\n", std::tolower('Q', loc), std::toupper('x', loc));
}

int main()
{
    cases("C", std::locale::classic());
    try {
        cases("C.UTF-8", std::locale("C.UTF-8"));
    } catch (const std::exception &) {
        std::printf("C.UTF-8: no such locale\n");
    }
    return 0;
}

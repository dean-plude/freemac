// SPDX-License-Identifier: GPL-3.0-or-later
// Wide-character streams and character classes on this system's libc++
// (freemac 1.349, Ferry 0.167.0). A Mac program asks std::ctype<wchar_t>
// with the Mac's class masks and reads back Mac masks, so wide streams split
// words at spaces and the classes come out right, in the "C" locale and a
// named one; wistream::ignore, which Sioyek's settings reader calls, is
// there too.
#include <cstdio>
#include <locale>
#include <sstream>
#include <string>

static void classes(const char *name, const std::locale &loc)
{
    const std::ctype<wchar_t> &ct = std::use_facet<std::ctype<wchar_t>>(loc);
    std::printf("%s: space %d %d, alpha %d %d, digit %d %d, upper %d, punct %d, xdigit %d\n", name,
                ct.is(std::ctype_base::space, L' '), ct.is(std::ctype_base::space, L'x'),
                ct.is(std::ctype_base::alpha, L'q'), ct.is(std::ctype_base::alpha, L'7'),
                ct.is(std::ctype_base::digit, L'7'), ct.is(std::ctype_base::digit, L'q'),
                ct.is(std::ctype_base::upper, L'Q'), ct.is(std::ctype_base::punct, L'!'),
                ct.is(std::ctype_base::xdigit, L'f'));
    const wchar_t text[] = L"ab 9!";
    std::ctype_base::mask m[5];
    ct.is(text, text + 5, m);
    std::printf("  masks: a alpha+lower %d, ' ' space %d, 9 digit %d, ! punct %d\n",
                (m[0] & std::ctype_base::alpha) && (m[0] & std::ctype_base::lower) && !(m[0] & std::ctype_base::upper),
                (m[2] & std::ctype_base::space) != 0, (m[3] & std::ctype_base::digit) != 0,
                (m[4] & std::ctype_base::punct) != 0);
    std::printf("  first space at %d, first non-alpha at %d\n",
                (int)(ct.scan_is(std::ctype_base::space, text, text + 5) - text),
                (int)(ct.scan_not(std::ctype_base::alpha, text, text + 5) - text));
    std::printf("  isspace %d, isalpha %d\n", std::isspace(L'\t', loc), std::isalpha(L'z', loc));
}

int main()
{
    classes("C", std::locale::classic());
    try {
        classes("C.UTF-8", std::locale("C.UTF-8"));
    } catch (...) {
        classes("C.UTF-8", std::locale::classic());
    }

    std::wistringstream in(L"font_size 14\nshow_doc_path  1");
    std::wstring a, b;
    int n = 0;
    in >> a >> n;
    in.ignore(100, L'\n');
    in >> b;
    std::printf("read \"%ls\" %d, then \"%ls\"\n", a.c_str(), n, b.c_str());

    std::wistringstream skip(L"# comment\nkey value");
    skip.ignore(std::numeric_limits<std::streamsize>::max(), L'\n');
    std::wstring key, value;
    skip >> key >> value;
    std::printf("after the comment: \"%ls\" \"%ls\"\n", key.c_str(), value.c_str());
    return 0;
}

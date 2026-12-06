// SPDX-License-Identifier: GPL-3.0-or-later
// Stream buffers of a program that keeps no symbol names (built with hidden
// visibility and its local symbols stripped, as picotool, which Arduino IDE
// runs, is): its own seekoff and seekpos, and libc++'s file and string
// buffers made in the program, called by this system's libc++ from seekg,
// tellg and seekp, which pass a stream position differently from a Mac
// (freemac 1.369).
#include <cstdio>
#include <fstream>
#include <sstream>
#include <streambuf>
#include <string>
#include <unistd.h>

// A buffer over a fixed piece of text that counts its seeks.
class TextBuf : public std::streambuf {
public:
    explicit TextBuf(const char *text) : text_(text)
    {
        char *p = const_cast<char *>(text_.data());
        setg(p, p, p + text_.size());
    }
    int seeks = 0;

protected:
    pos_type seekoff(off_type off, std::ios_base::seekdir way, std::ios_base::openmode) override
    {
        seeks++;
        off_type base = way == std::ios_base::beg ? 0 : way == std::ios_base::cur ? gptr() - eback()
                                                                                    : egptr() - eback();
        return seekpos(pos_type(base + off), std::ios_base::in);
    }
    pos_type seekpos(pos_type pos, std::ios_base::openmode) override
    {
        seeks++;
        off_type at = off_type(pos);
        if (at < 0 || at > egptr() - eback())
            return pos_type(off_type(-1));
        setg(eback(), eback() + at, egptr());
        return pos;
    }

private:
    std::string text_;
};

// A buffer that only adds to a string buffer: its seekoff is the string
// buffer's, made in the program.
class Upper : public std::stringbuf {
public:
    using std::stringbuf::stringbuf;
};

int main()
{
    TextBuf tb("hello, stream positions");
    std::istream in(&tb);
    in.seekg(0, std::ios_base::end);
    std::printf("own buffer: size %lld\n", (long long)in.tellg());
    in.seekg(7);
    std::string word;
    in >> word;
    std::printf("own buffer: word at 7 '%s', %d seeks\n", word.c_str(), tb.seeks);
    std::streampos mark = in.tellg();
    in.seekg(-9, std::ios_base::end);
    in >> word;
    in.seekg(mark);
    std::string rest;
    in >> rest;
    std::printf("own buffer: from the end '%s', back at the mark '%s'\n", word.c_str(), rest.c_str());

    char path[] = "/tmp/ferry-unnamed-XXXXXX";
    int fd = mkstemp(path);
    if (fd < 0)
        return 1;
    close(fd);
    {
        std::ofstream out(path, std::ios::binary);
        out << "0123456789abcdef";
        out.seekp(4);
        out << "XY";
        std::printf("file: written to %lld\n", (long long)out.tellp());
    }
    std::ifstream file(path, std::ios::binary);
    file.seekg(0, std::ios::end);
    long long size = file.tellg();
    file.seekg(2, std::ios::beg);
    char got[7] = {0};
    file.read(got, 6);
    std::printf("file: size %lld, at 2 '%s', now at %lld\n", size, got, (long long)file.tellg());
    file.close();
    unlink(path);

    Upper sb("abcdefgh");
    std::istream s(&sb);
    s.seekg(-3, std::ios_base::end);
    std::string tail;
    s >> tail;
    std::printf("string buffer: last three '%s'\n", tail.c_str());
    return 0;
}

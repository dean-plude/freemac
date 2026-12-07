// SPDX-License-Identifier: GPL-3.0-or-later
// An app that keeps its files beside itself under /Applications, as
// OpenToonz does, installed in ~/Applications as freemac puts apps (freemac
// 1.391): the C library's calls and C++ file streams find, make, change and
// remove those files in ~/Applications.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fstream>
#include <iostream>
#include <string>

#define TOP "/Applications/FerryHomeAppsTest"

int main()
{
    struct stat st;
    std::cout << "stat: " << (stat(TOP "/data.txt", &st) == 0 ? "found" : "missing") << "\n";
    std::cout << "access: " << (access(TOP "/data.txt", R_OK) == 0 ? "readable" : "no") << "\n";
    FILE *f = fopen(TOP "/data.txt", "r");
    char line[64] = "";
    if (f) {
        fgets(line, sizeof line, f);
        fclose(f);
    }
    std::cout << "fopen: " << line;
    std::ifstream in(TOP "/data.txt");
    std::string word;
    in >> word;
    std::cout << "ifstream: " << word << "\n";

    std::cout << "mkdir: " << mkdir(TOP "/made", 0755) << "\n";
    {
        std::ofstream out(TOP "/made/a.txt");
        out << "written by ofstream\n";
    }
    {
        std::ofstream out;
        out.open(TOP "/made/b.txt");
        out << "written after open\n";
    }
    std::ifstream back(TOP "/made/a.txt");
    std::getline(back, word);
    std::cout << "read back: " << word << "\n";
    std::cout << "rename: " << rename(TOP "/made/b.txt", TOP "/made/c.txt") << "\n";
    std::cout << "chmod: " << chmod(TOP "/made/c.txt", 0600) << "\n";
    std::cout << "mode: " << ((stat(TOP "/made/c.txt", &st) == 0) ? (st.st_mode & 0777) : 0) << "\n";
    int fd = creat(TOP "/made/d.txt", 0644);
    std::cout << "creat: " << (fd >= 0 ? "made" : "failed") << "\n";
    if (fd >= 0)
        close(fd);
    std::cout << "unlink: " << unlink(TOP "/made/d.txt") << "\n";
    char *full = realpath(TOP "/data.txt", NULL);
    const char *home = getenv("HOME");
    std::cout << "realpath in home: "
              << (full && home && !strncmp(full, home, strlen(home)) ? "yes" : "no") << "\n";
    free(full);
    std::cout << "chdir: " << chdir(TOP) << "\n";
    std::cout << "relative stat: " << (stat("made/a.txt", &st) == 0 ? "found" : "missing") << "\n";
    return 0;
}

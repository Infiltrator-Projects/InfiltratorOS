// SPDX-License-Identifier: GPL-3.0-or-later
// Minimal native development console, deliberately not a POSIX shell or a
// login implementation. The caller assigns the identity and console device.
#define _POSIX_C_SOURCE 200809L
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <unistd.h>

#define LINE_MAXIMUM 4096
#define FILE_MAXIMUM 65536

// Escape terminal control characters in untrusted path names or file bytes.
// Literal tabs/newlines are allowed only in displayed file contents.
static void display(const unsigned char *p, size_t length, int multiline)
{
    for (size_t i = 0; i < length; ++i) {
        unsigned c = p[i];
        if ((c >= 32 && c < 127) || (multiline && (c == '\n' || c == '\t')))
            putchar((int)c);
        else printf("\\x%02x", c);
    }
}

static void name(const char *value)
{
    display((const unsigned char *)value, strlen(value), 0);
}

static void error(const char *command, const char *message)
{
    printf("error %s: %s\n", command, message);
}

// Return 1 for a complete line, 0 for EOF, -1 for an invalid/oversized line.
// Always consume the rest of an oversized line so its suffix cannot execute.
static int read_line(char line[LINE_MAXIMUM])
{
    size_t n = 0;
    int invalid = 0, c;
    while ((c = getchar()) != EOF && c != '\n') {
        if (!c || n == LINE_MAXIMUM - 1) invalid = 1;
        else line[n++] = (char)c;
    }
    if (c == EOF && !n && !invalid) return 0;
    if (invalid || c == EOF) return -1;
    if (n && line[n-1] == '\r') --n;
    line[n] = 0;
    return 1;
}

static void list(const char *path)
{
    struct dirent **entries = NULL;
    int count = scandir(path, &entries, NULL, alphasort);
    if (count < 0) { error("ls", strerror(errno)); return; }
    for (int i = 0; i < count; ++i) {
        const char *entry = entries[i]->d_name;
        if (strcmp(entry, ".") && strcmp(entry, "..")) {
            fputs("entry: ", stdout); name(entry); putchar('\n');
        }
        free(entries[i]);
    }
    free(entries);
}

static void show_file(const char *path)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) { error("cat", strerror(errno)); return; }
    struct stat st;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_size > FILE_MAXIMUM) {
        error("cat", "not a bounded regular file"); close(fd); return;
    }
    fputs("file: ", stdout); name(path); putchar('\n');
    unsigned char data[1024];
    size_t total = 0;
    for (;;) {
        ssize_t n = read(fd, data, sizeof data);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) { error("cat", strerror(errno)); break; }
        if (n == 0) break;
        size_t count = (size_t)n;
        if (count > FILE_MAXIMUM - total) {
            display(data, FILE_MAXIMUM - total, 1);
            puts("\nerror cat: output limit reached"); break;
        }
        display(data, count, 1); total += count;
    }
    close(fd);
    puts("\nend file");
}

int main(int argc, char **argv)
{
    int qualification = argc == 2 && !strcmp(argv[1], "--qualification");
    if (argc != 1 && !qualification) return 2;
    setvbuf(stdout, NULL, _IONBF, 0);
    puts("InfiltratorOS native development console");
    if (qualification) puts("INDEPENDENT_ROOT_CONSOLE_READY");
    char line[LINE_MAXIMUM];
    for (;;) {
        fputs("InfiltratorOS> ", stdout);
        int result = read_line(line);
        if (!result) return 1; // no implicit clean session exit on disconnect
        putchar('\n');
        if (result < 0) { error("input", "invalid or oversized line"); continue; }
        char *command = line;
        while (*command == ' ' || *command == '\t') ++command;
        char *argument = command + strcspn(command, " \t");
        if (*argument) {
            *argument++ = 0;
            while (*argument == ' ' || *argument == '\t') ++argument;
        }
        if (!*command) continue;
        if (!strcmp(command, "help") && !*argument)
            puts("Commands: help, pwd, cd PATH, ls [PATH], cat PATH, uname, identity, exit");
        else if (!strcmp(command, "pwd") && !*argument) {
            char cwd[LINE_MAXIMUM];
            if (!getcwd(cwd, sizeof cwd)) error("pwd", strerror(errno));
            else { fputs("cwd: ", stdout); name(cwd); putchar('\n'); }
        } else if (!strcmp(command, "cd") && *argument) {
            if (chdir(argument)) error("cd", strerror(errno));
        } else if (!strcmp(command, "ls")) list(*argument ? argument : ".");
        else if (!strcmp(command, "cat") && *argument) show_file(argument);
        else if (!strcmp(command, "uname") && !*argument) {
            struct utsname identity;
            if (uname(&identity)) error("uname", strerror(errno));
            else { fputs("kernel: ", stdout); name(identity.release); putchar('\n'); }
        } else if (!strcmp(command, "identity") && !*argument)
            printf("uid: %lu gid: %lu\n", (unsigned long)getuid(), (unsigned long)getgid());
        else if (!strcmp(command, "exit") && !*argument) {
            if (qualification) puts("INDEPENDENT_ROOT_CONSOLE_EXIT");
            return 0;
        } else error("command", "unknown command or invalid arguments");
    }
}

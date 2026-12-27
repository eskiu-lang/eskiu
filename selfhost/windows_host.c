// MinGW host services for the self-hosted driver. The driver waits synchronously
// and owns the CRT descriptors while spawning. Never pass source paths to cmd.exe.
#define _GNU_SOURCE
#include <windows.h>
#include <io.h>
#include <fcntl.h>
#include <process.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>

static void normalize(char *s) {
    for (; *s; ++s) if (*s == '\\') *s = '/';
}

int esk_win_exe(char *buf, unsigned size) {
    DWORD n = GetModuleFileNameA(NULL, buf, size);
    if (!n || n >= size) return 0;
    normalize(buf);
    return 1;
}

char *realpath(const char *path, char *buf) {
    if (_access(path, 0)) return NULL;
    char *p = _fullpath(buf, path, _MAX_PATH);
    if (p) normalize(p);
    return p;
}

int dprintf(int fd, const char *fmt, ...) {
    va_list args;
    char *s = NULL;
    va_start(args, fmt);
    int n = vasprintf(&s, fmt, args);
    va_end(args);
    if (n >= 0) n = _write(fd, s, n);
    free(s);
    return n;
}

// _spawnvp joins arguments with spaces. Escape backslashes before quotes
// (including the closing quote) according to the Windows CRT rules.
static char *quote(const char *s) {
    char *buf = malloc(2 * strlen(s) + 3);
    if (!buf) return NULL;
    char *p = buf;
    *p++ = '"';
    while (*s) {
        size_t n = strspn(s, "\\");
        s += n;
        if (!*s || *s == '"') n *= 2;
        memset(p, '\\', n);
        p += n;
        if (*s == '"') *p++ = '\\';
        if (*s) *p++ = *s++;
    }
    *p++ = '"';
    *p = 0;
    return buf;
}

int esk_win_child(void) {
    const char *s = getenv("_ESKIU_CAPTURE_FD");
    if (!s) return -1;
    int fd = atoi(s);
    _putenv("_ESKIU_CAPTURE_FD=");
    return fd;
}

int esk_win_spawn(char **argv, int quiet, int *capture, int restore) {
    int rc = 127, out = -1, err = -1, sink = -1;
    int n = 0;
    FILE *tmp = NULL;
    if (capture) *capture = -1;
    while (argv[n]) ++n;
    char **args = calloc(n + 1, sizeof(char *));
    if (!args) return rc;
    for (int i = 0; i < n; ++i)
        if (!(args[i] = quote(argv[i]))) goto done;
    fflush(NULL);
    if (quiet) {
        sink = _open("NUL", _O_WRONLY);
        out = _dup(1);
        if (sink < 0 || out < 0 || _dup2(sink, 1)) goto done;
    }
    if (quiet || capture || restore >= 0) {
        err = _dup(2);
        if (err < 0) goto done;
        if (capture) {
            char marker[48];
            tmp = tmpfile();
            if (!tmp || _dup2(_fileno(tmp), 2)) goto done;
            snprintf(marker, sizeof marker, "_ESKIU_CAPTURE_FD=%d", err);
            if (_putenv(marker)) goto done;
        } else if (_dup2(quiet ? sink : restore, 2)) goto done;
    }
    intptr_t status = _spawnvp(_P_WAIT, argv[0], (const char *const *)args);
    if (status != -1) rc = (int)status;
    if (tmp && _lseek(_fileno(tmp), 0, SEEK_SET) == 0)
        *capture = _dup(_fileno(tmp));
done:
    if (capture) _putenv("_ESKIU_CAPTURE_FD=");
    if (err >= 0) { _dup2(err, 2); _close(err); }
    if (out >= 0) { _dup2(out, 1); _close(out); }
    if (sink >= 0) _close(sink);
    if (tmp) fclose(tmp);
    for (int i = 0; i < n; ++i) free(args[i]);
    free(args);
    return rc;
}

// A completion probe may contain edits made after an earlier failed parse.
// Pass that exact buffer through an inherited temporary file, never argv.
int esk_win_probe(char **argv, int *capture, char **src) {
    const char *marker = getenv("_ESKIU_PROBE");
    if (marker) {
        int fd = atoi(marker);
        _putenv("_ESKIU_PROBE=");
        esk_win_child();
        if (fd >= 0) {
            long size = _filelength(fd);
            if (size < 0 || !(*src = calloc((size_t)size + 1, 1)) ||
                _read(fd, *src, size) != size) _exit(1);
            _close(fd);
        }
        return -1;
    }
    *capture = -1;
    FILE *tmp = NULL;
    int rc = 127;
    if (*src) {
        tmp = tmpfile();
        if (!tmp || fputs(*src, tmp) < 0 || fseek(tmp, 0, SEEK_SET)) goto done;
    }
    char flag[48];
    snprintf(flag, sizeof flag, "_ESKIU_PROBE=%d", tmp ? _fileno(tmp) : -1);
    if (_putenv(flag)) goto done;
    rc = esk_win_spawn(argv, 1, capture, -1);
    _putenv("_ESKIU_PROBE=");
done:
    if (tmp) fclose(tmp);
    return rc;
}

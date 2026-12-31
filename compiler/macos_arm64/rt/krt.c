// krt.c — Krypton macOS runtime for BUILTINs.
// Provides C implementations of all BUILTINs used by Krypton IR on macOS.
// Called from generated arm64 assembly: args in x0-x3, result in x0.
//
// Value convention: int64_t. Small values (< 2^40) are integers;
// values >= 2^40 are char* string pointers. Negative integers are rare
// in IR output; if they appear they'll be >= 2^40 as unsigned and may
// be misinterpreted as pointers — this matches the existing Linux
// smart-int model (VADDR_BASE threshold).

#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <ctype.h>
#include <errno.h>
#include <stdint.h>

/* Krypton runtime stack — separate from C stack (sp) so C functions
   called via bl cannot overwrite Krypton values. 64KB should be plenty
   for expression evaluation stack depth. */
#define KRT_STACK_SIZE 65536
char krypton_stack_mem[KRT_STACK_SIZE];
char *krypton_stack_top = krypton_stack_mem + KRT_STACK_SIZE;

/* Save slot for x19 (Krypton stack pointer) across C function calls.
   System libraries like malloc may not strictly honor the AAPCS64
   callee-saved register convention, so we save x19 to a fixed global
   instead of the C stack (sp), which malloc may corrupt. */
volatile int64_t krt_x19_save = 0;
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

/* Pointer-vs-int: values >= 2^32 in unsigned range that are non-negative as
 * signed int64 are treated as heap pointers. Negative signed values (high bit
 * set) are integers (e.g. -1 error codes), not pointers. */
#define IS_PTR(v) ((int64_t)(v) >= (int64_t)(1ULL << 32))
#define AS_PTR(v) ((char*)(uintptr_t)(v))

/* ── String truthiness ─────────────────────────────────────────── */
int64_t krt_isTruthy(int64_t v) {
    if (v == 0) return 0;
    if (IS_PTR(v)) {
        char *s = AS_PTR(v);
        if (!s || !*s) return 0;
        if (strcmp(s, "0") == 0) return 0;
        if (strcmp(s, "false") == 0) return 0;
        return 1;
    }
    return 1;
}

/* ── startsWith(s, prefix) ─────────────────────────────────────── */
int64_t krt_startsWith(int64_t s, int64_t prefix) {
    if (!IS_PTR(s) || !IS_PTR(prefix)) return 0;
    char *a = AS_PTR(s), *b = AS_PTR(prefix);
    if (!a || !b) return 0;
    size_t bl = strlen(b);
    if (strlen(a) < bl) return 0;
    return strncmp(a, b, bl) == 0 ? 1 : 0;
}

/* ── len(s) ────────────────────────────────────────────────────── */
int64_t krt_len(int64_t v) {
    if (!IS_PTR(v)) return 0;
    char *s = AS_PTR(v);
    if (!s) return 0;
    return (int64_t)strlen(s);
}

/* ── trim(s) ───────────────────────────────────────────────────── */
int64_t krt_trim(int64_t v) {
    if (!IS_PTR(v)) { char buf[32]; snprintf(buf, sizeof buf, "%lld", (long long)v); /* not used */ }
    if (!IS_PTR(v)) return 0;
    char *s = AS_PTR(v);
    if (!s) return 0;
    while (*s && isspace((unsigned char)*s)) s++;
    if (!*s) { /* return empty string — allocate */ char *r = strdup(""); return (int64_t)(uintptr_t)r; }
    char *end = s + strlen(s) - 1;
    while (end > s && isspace((unsigned char)*end)) end--;
    end[1] = '\0';
    char *r = strdup(s);
    return (int64_t)(uintptr_t)r;
}

/* ── toInt(s) ──────────────────────────────────────────────────── */
int64_t krt_toInt(int64_t v) {
    if (!IS_PTR(v)) return v;
    char *s = AS_PTR(v);
    if (!s) return 0;
    return (int64_t)strtoll(s, NULL, 10);
}

/* ── toLower(s) ────────────────────────────────────────────────── */
int64_t krt_toLower(int64_t v) {
    if (!IS_PTR(v)) return 0;
    char *s = AS_PTR(v);
    if (!s) return 0;
    char *r = strdup(s);
    for (char *p = r; *p; p++) *p = tolower((unsigned char)*p);
    return (int64_t)(uintptr_t)r;
}

/* ── charCode(s) — char code of first char ─────────────────────── */
int64_t krt_charCode(int64_t v) {
    if (!IS_PTR(v)) return 0;
    char *s = AS_PTR(v);
    if (!s || !*s) return 0;
    return (int64_t)(unsigned char)s[0];
}

/* ── fromCharCode(c) ── single-char string ─────────────────────── */
int64_t krt_fromCharCode(int64_t c) {
    char buf[2] = {(char)(c & 0xFF), '\0'};
    char *r = strdup(buf);
    return (int64_t)(uintptr_t)r;
}

/* ── isDigit(c) ────────────────────────────────────────────────── */
int64_t krt_isDigit(int64_t v) {
    if (!IS_PTR(v)) return isdigit((int)v) ? 1 : 0;
    char *s = AS_PTR(v);
    if (!s || !*s) return 0;
    return isdigit((unsigned char)s[0]) ? 1 : 0;
}

/* ── contains(s, substr) ───────────────────────────────────────── */
int64_t krt_contains(int64_t s, int64_t sub) {
    if (!IS_PTR(s) || !IS_PTR(sub)) return 0;
    char *a = AS_PTR(s), *b = AS_PTR(sub);
    if (!a || !b) return 0;
    return strstr(a, b) != NULL ? 1 : 0;
}

/* ── endsWith(s, suffix) ───────────────────────────────────────── */
int64_t krt_endsWith(int64_t s, int64_t suffix) {
    if (!IS_PTR(s) || !IS_PTR(suffix)) return 0;
    char *a = AS_PTR(s), *b = AS_PTR(suffix);
    if (!a || !b) return 0;
    size_t al = strlen(a), bl = strlen(b);
    if (al < bl) return 0;
    return strcmp(a + al - bl, b) == 0 ? 1 : 0;
}

/* ── indexOf(s, substr) ────────────────────────────────────────── */
int64_t krt_indexOf(int64_t s, int64_t sub) {
    if (!IS_PTR(s) || !IS_PTR(sub)) return -1;
    char *a = AS_PTR(s), *b = AS_PTR(sub);
    if (!a || !b) return -1;
    char *found = strstr(a, b);
    if (!found) return -1;
    return (int64_t)(found - a);
}

/* ── replace(s, old, new) ──────────────────────────────────────── */
int64_t krt_replace(int64_t s, int64_t old, int64_t new_) {
    if (!IS_PTR(s) || !IS_PTR(old) || !IS_PTR(new_)) return 0;
    char *a = AS_PTR(s), *o = AS_PTR(old), *n = AS_PTR(new_);
    if (!a || !o || !*o || !n) return (int64_t)(uintptr_t)(s ? strdup(a) : strdup(""));
    size_t ol = strlen(o), nl = strlen(n);
    // Count occurrences
    size_t count = 0;
    char *p = a;
    while ((p = strstr(p, o)) != NULL) { count++; p += ol; }
    // Build result
    size_t rlen = strlen(a) + count * (nl - ol) + 1;
    char *r = malloc(rlen);
    char *wp = r;
    const char *rp = a;
    while ((p = strstr(rp, o)) != NULL) {
        size_t copylen = p - rp;
        memcpy(wp, rp, copylen);
        wp += copylen;
        memcpy(wp, n, nl);
        wp += nl;
        rp = p + ol;
    }
    strcpy(wp, rp);
    return (int64_t)(uintptr_t)r;
}

/* ── ksplit_at(s, idx) ── split by comma, return nth element ──── */
/* Used by geometry.k color accessors (compiled as CALL ksplit_at). */
int64_t ksplit_at(int64_t s, int64_t idx) {
    if (!IS_PTR(s)) return 0;
    char *a = AS_PTR(s);
    if (!a) return 0;
    int64_t n = (int64_t)idx;
    int64_t cur = 0;
    char *start = a;
    for (char *p = a;; p++) {
        if (*p == ',' || *p == '\0') {
            if (cur == n) {
                size_t len = (size_t)(p - start);
                char *r = malloc(len + 1);
                if (!r) return 0;
                memcpy(r, start, len);
                r[len] = '\0';
                return (int64_t)(uintptr_t)r;
            }
            if (*p == '\0') break;
            cur++;
            start = p + 1;
        }
    }
    return 0;
}

/* ── split(s, delim) ── returns bufNew'd array of string ptrs ──── */
/* Implemented as a buf of qword pointers — same layout as Krypton lists */
int64_t krt_split(int64_t s, int64_t delim) {
    if (!IS_PTR(s) || !IS_PTR(delim)) return 0;
    char *a = AS_PTR(s), *d = AS_PTR(delim);
    if (!a || !d) return 0;
    size_t dl = strlen(d);
    // Count parts
    size_t nparts = 1;
    char *p = a;
    while ((p = strstr(p, d)) != NULL) { nparts++; p += dl; }
    // Allocate buf: 24-byte header + nparts*8 pointers
    size_t bufsize = 24 + nparts * 8;
    char *buf = malloc(bufsize);
    memset(buf, 0, bufsize);
    *(int64_t*)(buf + 0) = (int64_t)nparts;        // count
    *(int64_t*)(buf + 8) = (int64_t)nparts;        // cap
    *(int64_t*)(buf + 16) = (int64_t)(uintptr_t)(buf + 24); // storage
    char *storage = buf + 24;
    char *rp = a;
    size_t i = 0;
    while ((p = strstr(rp, d)) != NULL) {
        size_t copylen = p - rp;
        char *part = malloc(copylen + 1);
        memcpy(part, rp, copylen);
        part[copylen] = '\0';
        *(int64_t*)(storage + i * 8) = (int64_t)(uintptr_t)part;
        i++;
        rp = p + dl;
    }
    // Last part
    char *part = strdup(rp);
    *(int64_t*)(storage + i * 8) = (int64_t)(uintptr_t)part;
    return (int64_t)(uintptr_t)buf;
}

/* ── sbNew() ── string builder: [count][cap][storage ptr] ──────── */
int64_t krt_sbNew(void) {
    char *buf = malloc(24);
    memset(buf, 0, 24);
    *(int64_t*)(buf + 0) = 0;          // count
    *(int64_t*)(buf + 8) = 64;         // cap
    char **storage = malloc(64 * sizeof(char*));
    memset(storage, 0, 64 * sizeof(char*));
    *(int64_t*)(buf + 16) = (int64_t)(uintptr_t)storage;
    return (int64_t)(uintptr_t)buf;
}

/* ── sbAppend(sb, x) ── append string or int to builder ────────── */
int64_t krt_sbAppend(int64_t sb, int64_t x) {
    if (!sb) return sb;
    char *b = (char*)(uintptr_t)sb;
    int64_t count = *(int64_t*)(b + 0);
    int64_t cap = *(int64_t*)(b + 8);
    char **storage = (char**)(uintptr_t)*(int64_t*)(b + 16);
    if (count >= cap) {
        size_t newcap = cap * 2;
        char **newst = malloc(newcap * sizeof(char*));
        memcpy(newst, storage, cap * sizeof(char*));
        free(storage);
        storage = newst;
        *(int64_t*)(b + 8) = newcap;
        *(int64_t*)(b + 16) = (int64_t)(uintptr_t)storage;
    }
    char tmp[64];
    char *str;
    if (IS_PTR(x)) {
        str = AS_PTR(x);
    } else {
        snprintf(tmp, sizeof tmp, "%lld", (long long)x);
        str = tmp;
    }
    storage[count] = strdup(str);
    *(int64_t*)(b + 0) = count + 1;
    return sb;
}

/* ── sbToString(sb) ── join all parts into one string ──────────── */
int64_t krt_sbToString(int64_t sb) {
    if (!sb) return (int64_t)(uintptr_t)strdup("");
    char *b = (char*)(uintptr_t)sb;
    int64_t count = *(int64_t*)(b + 0);
    char **storage = (char**)(uintptr_t)*(int64_t*)(b + 16);
    size_t total = 1;
    for (int64_t i = 0; i < count; i++) {
        if (storage[i]) total += strlen(storage[i]);
    }
    char *r = malloc(total);
    r[0] = '\0';
    char *wp = r;
    for (int64_t i = 0; i < count; i++) {
        if (storage[i]) {
            size_t l = strlen(storage[i]);
            memcpy(wp, storage[i], l);
            wp += l;
        }
    }
    *wp = '\0';
    // Free storage
    for (int64_t i = 0; i < count; i++) free(storage[i]);
    free(storage);
    free(b);
    return (int64_t)(uintptr_t)r;
}

/* ── print(s) ── print to stdout, no newline ── push 0 ─────────── */
int64_t krt_print(int64_t s) {
    if (IS_PTR(s)) {
        char *str = AS_PTR(s);
        if (str) fputs(str, stdout);
    } else {
        printf("%lld", (long long)s);
    }
    fflush(stdout);
    return 0;
}

/* ── kp(s) ── print with newline (puts) ── push 0 ──────────────── */
int64_t krt_kp(int64_t s) {
    if (IS_PTR(s)) {
        char *str = AS_PTR(s);
        if (str) puts(str);
    } else {
        printf("%lld\n", (long long)s);
    }
    fflush(stdout);
    return 0;
}

/* ── printErr(s) ── print to stderr ────────────────────────────── */
int64_t krt_printErr(int64_t s) __attribute__((noinline));
int64_t krt_printErr(int64_t s) {
    if (IS_PTR(s)) {
        char *str = AS_PTR(s);
        if (str) fputs(str, stderr);
    } else {
        fprintf(stderr, "%lld", (long long)s);
    }
    fflush(stderr);
    return 0;
}

/* ── Debug: print x19 value ── */
int64_t krt_dbg_x19(int64_t dummy) {
    (void)dummy;
    return 0;
}

/* ── exit(code) ────────────────────────────────────────────────── */
void krt_exit(int64_t code) {
    exit((int)code);
}

/* ── environ(name) ── getenv ───────────────────────────────────── */
/* Use a static empty string instead of strdup("") to avoid calling
   malloc, which may corrupt the x19 Krypton stack pointer. */
static char krt_empty_str[] = "";
int64_t krt_environ(int64_t name) __attribute__((noinline));
int64_t krt_environ(int64_t name) {
    if (!IS_PTR(name)) return 0;
    char *n = AS_PTR(name);
    if (!n) return 0;
    char *v = getenv(n);
    if (!v) return (int64_t)(uintptr_t)krt_empty_str;
    char *r = strdup(v);
    return (int64_t)(uintptr_t)r;
}

/* ── argCount() ────────────────────────────────────────────────── */
/* Set by _main before calling __main__ */
int krt_argc = 0;
char **krt_argv = NULL;
int64_t krt_argCount(void) { return (int64_t)(krt_argc > 0 ? krt_argc - 1 : 0); }

/* ── arg(idx) ──────────────────────────────────────────────────── */
/* idx is 0-based over actual arguments (skips argv[0] program name).
   Returns the argv pointer directly (no strdup — argv lives for the
   program's lifetime). */
int64_t krt_arg(int64_t idx) __attribute__((noinline));
int64_t krt_arg(int64_t idx) {
    if (IS_PTR(idx)) {
        char *s = AS_PTR(idx);
        long parsed = strtol(s, NULL, 10);
        if (s != NULL && *s != '\0') {
            idx = parsed;
        } else {
            return 0;
        }
    }
    if (idx < 0 || idx + 1 >= krt_argc) return 0;
    int64_t r = (int64_t)(uintptr_t)krt_argv[idx + 1];
    return r;
}

/* ── append(dst, src) ── string append ───────────────────────────── */
int64_t krt_append(int64_t dst, int64_t src) {
    if (!IS_PTR(dst) || !IS_PTR(src)) return 0;
    char *d = AS_PTR(dst), *s = AS_PTR(src);
    if (!d || !s) return 0;
    size_t dl = strlen(d), sl = strlen(s);
    char *r = malloc(dl + sl + 1);
    if (!r) return 0;
    memcpy(r, d, dl);
    memcpy(r + dl, s, sl);
    r[dl + sl] = '\0';
    return (int64_t)(uintptr_t)r;
}

/* ── bitwise helpers (called as regular functions) ─────────────── */
int64_t bitAnd(int64_t a, int64_t b) { return a & b; }
int64_t bitOr(int64_t a, int64_t b) { return a | b; }
int64_t bitXor(int64_t a, int64_t b) { return a ^ b; }
int64_t bitShl(int64_t a, int64_t b) { return a << b; }
int64_t bitShr(int64_t a, int64_t b) { return (int64_t)((uint64_t)a >> b); }
int64_t bitNot(int64_t a) { return ~a; }

/* ── GC shadow stack stubs (no-op in this runtime) ─────────────── */
static int64_t _gc_shadow[1024];
static int _gc_shadow_top = 0;
int64_t krt_gcShadowPush(int64_t v) { if (_gc_shadow_top < 1024) _gc_shadow[_gc_shadow_top++] = v; return v; }
int64_t krt_gcShadowPop(void) { if (_gc_shadow_top > 0) _gc_shadow_top--; return 0; }
int64_t krt_gcShadowSlot(int64_t i) { return (int64_t)(uintptr_t)&_gc_shadow[i]; }



/* ── bufNew(size) ──────────────────────────────────────────────── */
int64_t krt_bufNew(int64_t size) {
    char *buf = malloc((size_t)size + 1);
    memset(buf, 0, (size_t)size + 1);
    return (int64_t)(uintptr_t)buf;
}

/* ── bufGetByte(buf, offset) ───────────────────────────────────── */
int64_t krt_bufGetByte(int64_t buf, int64_t off) {
    if (!buf) return 0;
    char *b = AS_PTR(buf);
    return (int64_t)(unsigned char)b[off];
}

/* ── bufSetByte(buf, offset, val) ──────────────────────────────── */
int64_t krt_bufSetByte(int64_t buf, int64_t off, int64_t val) {
    if (!buf) return 0;
    char *b = AS_PTR(buf);
    b[off] = (char)(val & 0xFF);
    return 0;
}

/* ── bufGetQwordAt(buf, offset) ────────────────────────────────── */
int64_t krt_bufGetQwordAt(int64_t buf, int64_t off) {
    if (!buf) return 0;
    char *b = AS_PTR(buf);
    int64_t val;
    memcpy(&val, b + off, 8);
    return val;
}

/* ── bufSetQwordAt(buf, offset, val) ───────────────────────────── */
int64_t krt_bufSetQwordAt(int64_t buf, int64_t off, int64_t val) {
    if (!buf) return 0;
    char *b = AS_PTR(buf);
    memcpy(b + off, &val, 8);
    return 0;
}

/* ── readFile(path) ────────────────────────────────────────────── */
int64_t krt_readFile(int64_t path) __attribute__((noinline));
int64_t krt_readFile(int64_t path) {
    if (!IS_PTR(path)) return 0;
    char *p = AS_PTR(path);
    if (!p) return 0;
    FILE *f = fopen(p, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *data = malloc(sz + 1);
    fread(data, 1, sz, f);
    data[sz] = '\0';
    fclose(f);
    return (int64_t)(uintptr_t)data;
}

/* ── writeBytes(path, hexContent) ──────────────────────────────── */
/* Hex-decode "xHH" sequences and write raw bytes to a file. */
int64_t writeBytes(int64_t path, int64_t content) {
    if (!IS_PTR(path) || !IS_PTR(content)) return 0;
    char *p = AS_PTR(path);
    char *c = AS_PTR(content);
    if (!p || !c) return 0;
    FILE *f = fopen(p, "wb");
    if (!f) return 0;
    for (size_t i = 0; c[i]; i++) {
        if (c[i] == 'x' && c[i+1] && c[i+2]) {
            char h[3] = { c[i+1], c[i+2], 0 };
            unsigned char b = (unsigned char)strtol(h, NULL, 16);
            fputc(b, f);
            i += 2;
        }
    }
    fclose(f);
    return 0;
}
int64_t krt_writeBytes(int64_t path, int64_t content) { return writeBytes(path, content); }

/* ── writeFile(path, content) ──────────────────────────────────── */
int64_t krt_writeFile(int64_t path, int64_t content) {
    if (!IS_PTR(path) || !IS_PTR(content)) return 0;
    char *p = AS_PTR(path), *c = AS_PTR(content);
    if (!p || !c) return 0;
    FILE *f = fopen(p, "wb");
    if (!f) return 0;
    fputs(c, f);
    fclose(f);
    return 1;
}

/* ── exec(cmd) ── run command, return exit code ────────────────── */
int64_t krt_exec(int64_t cmd) {
    if (!IS_PTR(cmd)) return 0;
    char *c = AS_PTR(cmd);
    if (!c) return 0;
    return (int64_t)system(c);
}

/* ── shellRun(cmd) ── run shell command, return exit code ──────── */
int64_t krt_shellRun(int64_t cmd) { return krt_exec(cmd); }

/* ── sleepUs(us, delay) ── usleep ──────────────────────────────── */
int64_t krt_sleepUs(int64_t us, int64_t delay) {
    usleep((useconds_t)us);
    return 0;
}

/* ── fdRead(fd, n) ── read from fd ─────────────────────────────── */
int64_t krt_fdRead(int64_t fd, int64_t n) {
    char *buf = malloc((size_t)n + 1);
    ssize_t r = read((int)fd, buf, (size_t)n);
    if (r < 0) { free(buf); return 0; }
    buf[r] = '\0';
    return (int64_t)(uintptr_t)buf;
}

/* ── fdWrite(fd, data, len) ── write to fd ─────────────────────── */
int64_t krt_fdWrite(int64_t fd, int64_t data, int64_t len) {
    if (!IS_PTR(data)) return 0;
    char *d = AS_PTR(data);
    if (!d) return 0;
    ssize_t r = write((int)fd, d, (size_t)len);
    return (int64_t)r;
}

/* ── structNew() ── allocate struct record ─────────────────────── */
int64_t krt_structNew(void) {
    /* Struct layout: [count (int64)][cap (int64)][entries ptr (int64)] = 24 bytes
       entries: array of [key (int64)][val (int64)] pairs */
    int64_t *r = (int64_t*)malloc(24);
    r[0] = 0; /* count */
    r[1] = 0; /* cap */
    r[2] = 0; /* entries */
    return (int64_t)(uintptr_t)r;
}

static int krt_key_eq(int64_t a, int64_t b) {
    if (a == b) return 1;
    if (IS_PTR(a) && IS_PTR(b)) {
        const char *sa = AS_PTR(a);
        const char *sb = AS_PTR(b);
        if (sa && sb) return strcmp(sa, sb) == 0;
    }
    return 0;
}

/* ── setField(struct, key, val) ────────────────────────────────── */
int64_t krt_setField(int64_t st, int64_t key, int64_t val) {
    if (!st) return 0;
    int64_t *hdr = (int64_t*)AS_PTR(st);
    if (!hdr) return 0;
    int64_t count = hdr[0];
    int64_t cap = hdr[1];
    int64_t *entries = (int64_t*)(uintptr_t)hdr[2];
    /* update existing */
    for (int64_t i = 0; i < count; i++) {
        if (krt_key_eq(entries[i*2], key)) {
            entries[i*2 + 1] = val;
            return st;
        }
    }
    /* append */
    if (count >= cap) {
        int64_t newcap = cap < 8 ? 8 : cap * 2;
        int64_t *ne = (int64_t*)realloc(entries, (size_t)newcap * 2 * sizeof(int64_t));
        if (!ne) return st;
        entries = ne;
        hdr[1] = newcap;
        hdr[2] = (int64_t)(uintptr_t)entries;
    }
    entries[count*2] = key;
    entries[count*2 + 1] = val;
    hdr[0] = count + 1;
    return st;
}

/* ── getField(struct, key) ─────────────────────────────────────── */
int64_t krt_getField(int64_t st, int64_t key) {
    if (!st) return 0;
    int64_t *hdr = (int64_t*)AS_PTR(st);
    if (!hdr) return 0;
    int64_t count = hdr[0];
    int64_t *entries = (int64_t*)(uintptr_t)hdr[2];
    for (int64_t i = 0; i < count; i++) {
        if (krt_key_eq(entries[i*2], key)) {
            return entries[i*2 + 1];
        }
    }
    return 0;
}

/* ── count(l) ── return size of Krypton list ─────────────────────── */
int64_t krt_count(int64_t l) {
    if (!l) return 0;
    char *p = AS_PTR(l);
    int64_t n;
    memcpy(&n, p, 8);
    return n;
}

/* ── lineCount(tokens) ── count newlines + 1 ─────────────────────── */
int64_t krt_lineCount(int64_t v) {
    if (!IS_PTR(v)) return 1;
    char *s = AS_PTR(v);
    if (!s) return 1;
    int64_t n = 1;
    for (char *p = s; *p; p++) if (*p == '\n') n++;
    return n;
}

/* ── getLine(tokens, idx) ── return idx-th line (0-based) ────────── */
int64_t krt_getLine(int64_t tokens, int64_t idx) {
    if (!IS_PTR(tokens)) return 0;
    char *s = AS_PTR(tokens);
    if (!s) return 0;
    int64_t cur = 0;
    char *start = s;
    while (*s) {
        if (cur == idx) {
            char *end = s;
            while (*end && *end != '\n') end++;
            size_t len = end - start;
            char *r = malloc(len + 1);
            memcpy(r, start, len);
            r[len] = '\0';
            return (int64_t)(uintptr_t)r;
        }
        if (*s == '\n') { cur++; start = s + 1; }
        s++;
    }
    if (cur == idx && *start) {
        char *r = strdup(start);
        return (int64_t)(uintptr_t)r;
    }
    return 0;
}

/* ── substring(s, start, end) ── substring ───────────────────────── */
int64_t krt_substring(int64_t s, int64_t start, int64_t end) {
    if (!IS_PTR(s)) return 0;
    char *p = AS_PTR(s);
    if (!p) return 0;
    size_t len = strlen(p);
    if (start < 0) start = 0;
    if (end > (int64_t)len) end = len;
    if (start >= end) return (int64_t)(uintptr_t)strdup("");
    size_t slen = end - start;
    char *r = malloc(slen + 1);
    memcpy(r, p + start, slen);
    r[slen] = '\0';
    return (int64_t)(uintptr_t)r;
}

/* ── reverse(l) ── reverse Krypton list in place ─────────────────── */
int64_t krt_reverse(int64_t l) {
    if (!l) return l;
    char *p = AS_PTR(l);
    int64_t count, cap;
    memcpy(&count, p, 8);
    memcpy(&cap, p + 8, 8);
    char **storage = (char **)(uintptr_t)*(int64_t *)(p + 16);
    for (int64_t i = 0; i < count / 2; i++) {
        char *tmp = storage[i];
        storage[i] = storage[count - 1 - i];
        storage[count - 1 - i] = tmp;
    }
    return l;
}

/* ── C main entry point ────────────────────────────────────────── */
/* Sets krt_argc/krt_argv then calls the Krypton __main__ */
extern void _kr_main(void);
int main(int argc, char **argv) {
    krt_argc = argc;
    krt_argv = argv;
    _kr_main();
    return 0;
}

/* ── callPtr(fp, nargs, ...) ── call function pointer ──────────── */
/* Complex — for now, just return 0 */
int64_t krt_callPtr(int64_t fp, int64_t nargs, int64_t a1, int64_t a2) {
    (void)fp; (void)nargs; (void)a1; (void)a2;
    return 0;
}

/* ── krt_add(a, b) ── polymorphic addition (int+int or string+string) ───── */
int64_t krt_add(int64_t a, int64_t b) __attribute__((noinline));
int64_t krt_add(int64_t a, int64_t b) {
    if (IS_PTR(a) || IS_PTR(b)) {
        char sa[64], sb[64];
        char *sa_p = IS_PTR(a) ? AS_PTR(a) : (snprintf(sa, sizeof sa, "%lld", (long long)a), sa);
        char *sb_p = IS_PTR(b) ? AS_PTR(b) : (snprintf(sb, sizeof sb, "%lld", (long long)b), sb);
        size_t la = strlen(sa_p), lb = strlen(sb_p);
        char *r = malloc(la + lb + 1);
        if (!r) return 0;
        memcpy(r, sa_p, la);
        memcpy(r + la, sb_p, lb);
        r[la + lb] = '\0';
        return (int64_t)(uintptr_t)r;
    }
    return a + b;
}

/* ── krt_eq(a, b) ── polymorphic equality ────────────────────────── */
int64_t krt_eq(int64_t a, int64_t b) __attribute__((noinline));
int64_t krt_eq(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) == 0 ? 1 : 0;
    }
    return a == b ? 1 : 0;
}

/* ── krt_neq(a, b) ── polymorphic inequality ─────────────────────── */
int64_t krt_neq(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) != 0 ? 1 : 0;
    }
    return a != b ? 1 : 0;
}

/* ── krt_lt(a, b) ── polymorphic less-than ───────────────────────── */
int64_t krt_lt(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) < 0 ? 1 : 0;
    }
    return a < b ? 1 : 0;
}

/* ── krt_gt(a, b) ── polymorphic greater-than ────────────────────── */
int64_t krt_gt(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) > 0 ? 1 : 0;
    }
    return a > b ? 1 : 0;
}

/* ── krt_lte(a, b) ── polymorphic less-than-or-equal ─────────────── */
int64_t krt_lte(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) <= 0 ? 1 : 0;
    }
    return a <= b ? 1 : 0;
}

/* ── krt_gte(a, b) ── polymorphic greater-than-or-equal ──────────── */
int64_t krt_gte(int64_t a, int64_t b) {
    if (IS_PTR(a) && IS_PTR(b)) {
        return strcmp(AS_PTR(a), AS_PTR(b)) >= 0 ? 1 : 0;
    }
    return a >= b ? 1 : 0;
}

/* ── krt_concat(a, b) ── string concatenation ──────────────────── */
int64_t krt_concat(int64_t a, int64_t b) __attribute__((noinline));
int64_t krt_concat(int64_t a, int64_t b) {
    char sa[64], sb[64];
    char *sa_p = IS_PTR(a) ? AS_PTR(a) : (snprintf(sa, sizeof sa, "%lld", (long long)a), sa);
    char *sb_p = IS_PTR(b) ? AS_PTR(b) : (snprintf(sb, sizeof sb, "%lld", (long long)b), sb);
    size_t la = strlen(sa_p), lb = strlen(sb_p);
    char *r = malloc(la + lb + 1);
    if (!r) return 0;
    memcpy(r, sa_p, la);
    memcpy(r + la, sb_p, lb);
    r[la + lb] = '\0';
    return (int64_t)(uintptr_t)r;
}

/* ── krt_index(s, i) ── char at index ──────────────────────────── */
int64_t krt_index(int64_t s, int64_t i) {
    if (!IS_PTR(s)) return 0;
    char *p = AS_PTR(s);
    if (!p) return 0;
    if (i < 0 || i >= (int64_t)strlen(p)) return 0;
    char buf[2] = { p[i], '\0' };
    char *r = strdup(buf);
    return (int64_t)(uintptr_t)r;
}

/* ── toUpper(s) ──────────────────────────────────────────────────── */
int64_t krt_toUpper(int64_t v) {
    if (!IS_PTR(v)) return 0;
    char *s = AS_PTR(v);
    if (!s) return 0;
    char *r = strdup(s);
    for (char *p = r; *p; p++) *p = toupper((unsigned char)*p);
    return (int64_t)(uintptr_t)r;
}

/* ── padLeft(s, width, padChar) ──────────────────────────────────── */
int64_t krt_padLeft(int64_t s, int64_t width, int64_t padChar) {
    if (!IS_PTR(s)) return 0;
    char *str = AS_PTR(s);
    if (!str) return 0;
    size_t slen = strlen(str);
    int64_t w = width;
    if (w < 0) w = 0;
    size_t wd = (size_t)w;
    char pc = (char)(padChar & 0xFF);
    if (slen >= wd) return (int64_t)(uintptr_t)strdup(str);
    size_t rlen = wd;
    char *r = malloc(rlen + 1);
    memset(r, pc, wd - slen);
    memcpy(r + (wd - slen), str, slen);
    r[rlen] = '\0';
    return (int64_t)(uintptr_t)r;
}

/* ── padRight(s, width, padChar) ─────────────────────────────────── */
int64_t krt_padRight(int64_t s, int64_t width, int64_t padChar) {
    if (!IS_PTR(s)) return 0;
    char *str = AS_PTR(s);
    if (!str) return 0;
    size_t slen = strlen(str);
    int64_t w = width;
    if (w < 0) w = 0;
    size_t wd = (size_t)w;
    char pc = (char)(padChar & 0xFF);
    if (slen >= wd) return (int64_t)(uintptr_t)strdup(str);
    size_t rlen = wd;
    char *r = malloc(rlen + 1);
    memcpy(r, str, slen);
    memset(r + slen, pc, wd - slen);
    r[rlen] = '\0';
    return (int64_t)(uintptr_t)r;
}

/* ── sockMake() ── create TCP socket, return fd ──────────────────── */
int64_t krt_sockMake(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    return (int64_t)fd;
}

/* ── sockConnect(fd, a, b, cc, d, ph, pl) ── connect to IPv4:port ── */
int64_t krt_sockConnect(int64_t fd, int64_t a, int64_t b, int64_t cc, int64_t d, int64_t ph, int64_t pl) {
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)((ph * 256 + pl) & 0xFFFF));
    addr.sin_addr.s_addr = htonl(((uint32_t)a << 24) | ((uint32_t)b << 16) | ((uint32_t)cc << 8) | (uint32_t)d);
    int rc = connect((int)fd, (struct sockaddr *)&addr, sizeof(addr));
    return (int64_t)rc;
}

/* ── sockSend(fd, data, len) ── send bytes on socket ─────────────── */
int64_t krt_sockSend(int64_t fd, int64_t data, int64_t len) {
    if (!IS_PTR(data)) return -1;
    char *d = AS_PTR(data);
    if (!d) return -1;
    ssize_t total = 0;
    while (total < len) {
        ssize_t r = send((int)fd, d + total, (size_t)(len - total), 0);
        if (r < 0) return (int64_t)r;
        total += r;
    }
    return (int64_t)total;
}

/* ── sockRecvStr(fd) ── read string from socket ─────────────────── */
/* Reads until newline or null byte. For binary SOCKS5 responses that
 * contain embedded nulls (no newline), reads first byte then drains
 * remaining available bytes with a short timeout so the full response
 * is returned as a length-preserving buffer (nulls kept as bytes). */
int64_t krt_sockRecvStr(int64_t fd) {
    size_t cap = 256;
    size_t len = 0;
    char *buf = malloc(cap + 1);
    if (!buf) return 0;
    while (1) {
        char c;
        ssize_t r = recv((int)fd, &c, 1, 0);
        if (r <= 0) break;
        if (len >= cap) {
            cap *= 2;
            char *nb = realloc(buf, cap + 1);
            if (!nb) { free(buf); return 0; }
            buf = nb;
        }
        buf[len++] = c;
        if (c == '\n') break;
        if (c == '\0') {
            /* Could be binary (SOCKS5) or real null terminator.
             * Drain any immediately available bytes with short timeout. */
            struct timeval tv;
            tv.tv_sec = 0;
            tv.tv_usec = 200000; /* 200ms */
            setsockopt((int)fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
            while (1) {
                char c2;
                ssize_t r2 = recv((int)fd, &c2, 1, 0);
                if (r2 <= 0) break;
                if (len >= cap) {
                    cap *= 2;
                    char *nb2 = realloc(buf, cap + 1);
                    if (!nb2) { break; }
                    buf = nb2;
                }
                buf[len++] = c2;
                if (len >= 512) break;
            }
            /* restore blocking (no timeout) */
            tv.tv_sec = 0;
            tv.tv_usec = 0;
            setsockopt((int)fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
            break;
        }
    }
    buf[len] = '\0';
    return (int64_t)(uintptr_t)buf;
}

/* ── sockClose(fd) ── close socket ───────────────────────────────── */
int64_t krt_sockClose(int64_t fd) {
    return (int64_t)close((int)fd);
}

/* ── ObjC msgSend stubs (called by generated code) ───────────────── */
/* These are called via _objc_msgSend_N variants in generated code.   */
/* We provide a minimal set; real implementations should use libobjc.  */
int64_t objc_msgSend(int64_t rcvr, int64_t sel, ...) { (void)rcvr; (void)sel; return 0; }
int64_t objc_msgSend_stret(int64_t rcvr, int64_t sel, ...) { (void)rcvr; (void)sel; return 0; }
int64_t objc_msgSendSuper(int64_t rcvr, int64_t sel, ...) { (void)rcvr; (void)sel; return 0; }
/* The _N and _dN/_fpret variants just call the base stub */
int64_t objc_msgSend_1(int64_t a, int64_t b) { return objc_msgSend(a, b); }
int64_t objc_msgSend_2(int64_t a, int64_t b, int64_t c) { return objc_msgSend(a, b, c); }
int64_t objc_msgSend_3(int64_t a, int64_t b, int64_t c, int64_t d) { return objc_msgSend(a, b, c, d); }
int64_t objc_msgSend_4(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e) { return objc_msgSend(a, b, c, d, e); }
int64_t objc_msgSend_5(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f) { return objc_msgSend(a, b, c, d, e, f); }
int64_t objc_msgSend_6(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, int64_t g) { return objc_msgSend(a, b, c, d, e, f, g); }
int64_t objc_msgSend_d1(int64_t a, int64_t b, int64_t c) { return objc_msgSend(a, b, c); }
int64_t objc_msgSend_d2(int64_t a, int64_t b, int64_t c, int64_t d) { return objc_msgSend(a, b, c, d); }
int64_t objc_msgSend_d3(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e) { return objc_msgSend(a, b, c, d, e); }
int64_t objc_msgSend_fpret(int64_t a, int64_t b) { return objc_msgSend(a, b); }
/* Additional frame/point/rect/rgb variants called by cocoa code */
int64_t objc_msgSend_frame(int64_t a, int64_t b) { return objc_msgSend(a, b); }
int64_t objc_msgSend_pd1(int64_t a, int64_t b, int64_t c) { return objc_msgSend(a, b, c); }
int64_t objc_msgSend_point_x(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_point_y(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_rect(int64_t a, int64_t b) { return objc_msgSend(a, b); }
int64_t objc_msgSend_rect_h(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_rect_w(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_rectp(int64_t a, int64_t b) { return objc_msgSend(a, b); }
int64_t objc_msgSend_rgb(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_rgba(int64_t a) { return objc_msgSend(a, 0); }
/* Additional variants */
int64_t objc_msgSend_rounded(int64_t a) { return objc_msgSend(a, 0); }
int64_t objc_msgSend_timer(int64_t a) { return objc_msgSend(a, 0); }
/* CF stubs */
int64_t CFRelease(int64_t obj) { (void)obj; return 0; }
int64_t CFRetain(int64_t obj) { (void)obj; return 0; }

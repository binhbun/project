#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>

#include <arpa/inet.h>
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <netdb.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

// =====================================================================================
// 0. TYPEDEF + LOG
// =====================================================================================

typedef int (*getaddrinfo_fn)(const char *, const char *,
                              const struct addrinfo *, struct addrinfo **);
typedef int (*connect_fn)(int, const struct sockaddr *, socklen_t);

#define DDLog(fmt, ...) NSLog(@"[DeltaDump] " fmt, ##__VA_ARGS__)

// =====================================================================================
// 1. BASE64 + P12 IDENTITY
// =====================================================================================

static const char kB64P12[] =
"MIIDygIBAzCCA5AGCSqGSIb3DQEHAaCCA4EEggN9MIIDeTCCAm8GCSqGSIb3DQEHBqCCAmAwggJcAgEAMIICVQYJKoZIhvcNAQcB"
"MBwGCiqGSIb3DQEMAQMwDgQI9VFTr7ewcsYCAggAgIICKOwUzZsrTC93rfIGsK0qRJdoeZIhQR0aK1jbEoVajcGP5xC3ZmbsccnM"
"W7blBK8chf+VRFz3CBb5Z6jD5YUUv5YM7H4iT3OfHhjfInyfujfjJd+VVZCY31JyX46PtM2rV01DdjpgzIdOSfwzhP/4P02Bkd4K"
"OAQuL9mw4vZkqKhEYB2zijYxK/f4TLU0XkVJEqWokfpf2bqMp8ka/9D2HKca9e2V7QFAr8WZEJ8P1r1kZoAbiUu5Q2OB/PMYgOg1"
"Ef43jFt6V77OVWzjUzO0G7aNci7HgjS3uZx4AaxVNfquncwZDr8L0Z8UqrqbAu+R3qYwNSv5+n2x7oN1JmFXbwFPP0HUViUU1dbK"
"LGSaKFpDFwNco8wtPh62U1lgTwpBlzTfNA8iqEKe4vCfWr6tg/mmlzJK6o5VKtmZMIKOkUNCrA+U4eTz0PdGoVSG0ZGMyurahPvb"
"XyxuKEo5MtB62M9KmBy6dAz2+BnszwipyanhEVfow8gJVjBP/IDAxw8lj6a2R/rFgeYHmZdWwLxgwuP8ARaApH7iIWmdyouNb5he"
"rJrQuPdc1JnZwcA3OF0P+dEACpmwD9kIOEj6d7haB1E8jigSmptrTsf8J0h477RDyJnBWCsBAOb9y6SOYbZJmydlnYCw5Xxd3cpF"
"B0LRJ/emOt9FVsPdQYSp/q7GtDStBvS5qbC9+AKs310dffgJEtfLt2bwkYeG1zosWrmb2GlSLUUGJYU+HTCCAQIGCSqGSIb3DQEH"
"AaCB9ASB8TCB7jCB6wYLKoZIhvcNAQwKAQKggbQwgbEwHAYKKoZIhvcNAQwBAzAOBAiQdeHkfeGT1AICCAAEgZAXkvg8WR0xgQ1T"
"ba5CuAPt2cwpzFXuPoB7UZaeoKqdBpq9hj6dKQGZ///43N+0abmKc2klAU1kptCtW4n4ZOqSc6b9724F/dG+1MK5BCb7d8K9UnzW"
"RpBECgjCH4VjwrXhCasGnTYz5tw7mPXp7Y1tcFJDK3J7ocd0MADt0f3UUWybNA6NRi+Q6rJyNmihs+oxJTAjBgkqhkiG9w0BCRUx"
"FgQUP4nkCqGgemdKmvO0i1oK8S0uUMMwMTAhMAkGBSsOAwIaBQAEFPtz/CAjXOvk/59yGzxrJOOuWMz7BAgwjS2dztLeMgICCAA=";

static int dd_b64v(unsigned char c)
{
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static unsigned char *dd_b64_decode(const char *in, size_t *outLen)
{
    if (!in) return NULL;
    size_t n = strlen(in);
    unsigned char *out = (unsigned char *)malloc(n / 4 * 3 + 8);
    if (!out) return NULL;

    size_t o = 0;
    int acc = 0, bits = 0;
    for (size_t i = 0; i < n; i++) {
        int v = dd_b64v((unsigned char)in[i]);
        if (v < 0) continue;
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[o++] = (unsigned char)((acc >> bits) & 0xff);
        }
    }
    if (outLen) *outLen = o;
    return out;
}

static CFDataRef      gP12Data  = NULL;
static SecIdentityRef gIdentity = NULL;

static void dd_load_identity(void)
{
    if (gIdentity) return;

    size_t len = 0;
    unsigned char *raw = dd_b64_decode(kB64P12, &len);
    if (!raw || len < 0x20) { if (raw) free(raw); DDLog(@"P12 decode fail"); return; }

    gP12Data = CFDataCreate(kCFAllocatorDefault, raw, (CFIndex)len);
    free(raw);
    if (!gP12Data) { DDLog(@"CFDataCreate fail"); return; }

    CFStringRef pass = CFStringCreateWithCString(kCFAllocatorDefault, "delta", kCFStringEncodingUTF8);
    if (!pass) return;

    const void *keys[1]   = { kSecImportExportPassphrase };
    const void *values[1] = { pass };
    CFDictionaryRef opts = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 1,
                                              &kCFTypeDictionaryKeyCallBacks,
                                              &kCFTypeDictionaryValueCallBacks);

    CFArrayRef items = NULL;
    OSStatus st = errSecInternalError;
    if (opts) {
        st = SecPKCS12Import(gP12Data, opts, &items);
        CFRelease(opts);
    }

    if (st == errSecSuccess && items && CFArrayGetCount(items) > 0) {
        CFDictionaryRef item = (CFDictionaryRef)CFArrayGetValueAtIndex(items, 0);
        if (item) {
            CFTypeRef ident = CFDictionaryGetValue(item, kSecImportItemIdentity);
            if (ident) gIdentity = (SecIdentityRef)CFRetain(ident);
        }
    }
    if (items) CFRelease(items);
    CFRelease(pass);

    DDLog(@"P12 load: status=%d identity=%p", (int)st, gIdentity);
}

// =====================================================================================
// 2. HOST MATCHING
// =====================================================================================

static int dd_host_has_suffix(const char *host, const char *suffix)
{
    if (!host || !suffix) return 0;
    size_t hl = strlen(host), sl = strlen(suffix);
    if (sl == 0 || hl < sl) return 0;
    const char *p = host + (hl - sl);
    for (size_t i = 0; i < sl; i++) {
        char c = p[i];
        if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
        if (c != suffix[i]) return 0;
    }
    return 1;
}

static int dd_is_fake_host(const char *host)
{
    if (!host) return 0;
    size_t len = strlen(host);
    if (len == 0 || len >= 0x80) return 0;

    char buf[0x80];
    memcpy(buf, host, len + 1);
    while (len > 0 && buf[len - 1] == '.') buf[--len] = 0;

    if (dd_host_has_suffix(buf, "platoboost.app")) return 1;
    if (dd_host_has_suffix(buf, "platoboost.me"))  return 1;
    if (dd_host_has_suffix(buf, "platoboost.cc"))  return 1;
    if (dd_host_has_suffix(buf, "platoboost.net")) return 1;
    return 0;
}

// =====================================================================================
// 3. IP CACHE của platoboost
// =====================================================================================

#define DD_MAX_IPS 32

static struct in_addr  gFakeIPs[DD_MAX_IPS];
static int             gFakeIPCount = 0;
static pthread_mutex_t gIPLock = PTHREAD_MUTEX_INITIALIZER;
static volatile int    gFakeReady = 0;
static int             gFakePort  = 0xb935;   // 47413
static int             gFakeConns = 0;

static void dd_resolve_fake_hosts(void)
{
    static const char *hosts[] = {
        "api.platoboost.app",
        "api.platoboost.me",
        "api.platoboost.cc",
        "api.platoboost.net",
        NULL
    };

    void *sym = dlsym(RTLD_DEFAULT, "getaddrinfo");
    getaddrinfo_fn real_gai = (getaddrinfo_fn)sym;
    if (!real_gai) { DDLog(@"resolve: cannot get real getaddrinfo"); return; }

    int added = 0;
    pthread_mutex_lock(&gIPLock);
    for (int h = 0; hosts[h]; h++) {
        struct addrinfo hints, *res = NULL;
        memset(&hints, 0, sizeof(hints));
        hints.ai_family   = AF_INET;
        hints.ai_socktype = SOCK_STREAM;

        int rc = real_gai(hosts[h], "443", &hints, &res);
        if (rc != 0 || !res) {
            DDLog(@"resolve %s -> rc=%d", hosts[h], rc);
            continue;
        }

        for (struct addrinfo *p = res; p && gFakeIPCount < DD_MAX_IPS; p = p->ai_next) {
            if (p->ai_family != AF_INET) continue;
            struct sockaddr_in *s4 = (struct sockaddr_in *)p->ai_addr;
            int dup = 0;
            for (int i = 0; i < gFakeIPCount; i++) {
                if (gFakeIPs[i].s_addr == s4->sin_addr.s_addr) { dup = 1; break; }
            }
            if (!dup) {
                gFakeIPs[gFakeIPCount++] = s4->sin_addr;
                added++;
                char ipbuf[INET_ADDRSTRLEN];
                inet_ntop(AF_INET, &s4->sin_addr, ipbuf, sizeof(ipbuf));
                DDLog(@"resolve %s -> %s", hosts[h], ipbuf);
            }
        }
        freeaddrinfo(res);
    }
    pthread_mutex_unlock(&gIPLock);
    DDLog(@"resolve done: total IPs=%d (added %d)", gFakeIPCount, added);
}

static int dd_is_fake_ip(const struct in_addr *addr)
{
    if (!addr) return 0;
    int found = 0;
    pthread_mutex_lock(&gIPLock);
    for (int i = 0; i < gFakeIPCount; i++) {
        if (gFakeIPs[i].s_addr == addr->s_addr) { found = 1; break; }
    }
    pthread_mutex_unlock(&gIPLock);
    return found;
}

// =====================================================================================
// 4. FAKE SERVER + LỌC PATH
// =====================================================================================

// Trả về:
//   1 = path license đã biết
//   2 = path lạ nhưng có "key=" (đoán là license)
//   0 = path lạ không có key (không phải license)
static int dd_path_kind(const char *path)
{
    if (!path || !*path) return 0;

    if (strstr(path, "/public/expires"))      return 1;
    if (strstr(path, "/public/redeem"))       return 1;
    if (strstr(path, "/public/connectivity")) return 1;
    if (strstr(path, "/public/flag"))         return 1;
    if (strstr(path, "/public/start"))        return 1;

    if (strstr(path, "key="))                 return 2;

    return 0;
}

static int dd_query_has_key(const char *path)
{
    if (!path) return 0;
    const char *p = strstr(path, "key=");
    if (!p) return 0;
    p += 4;
    char c = *p;
    if (c == 0) return 0;
    if (c == '&' || c == ' ' || c == '\r' || c == '\n') return 0;
    return 1;
}

static long dd_build_json(char *out, size_t cap, const char *path)
{
    if (!out || cap == 0) return -1;
    if (!path) path = "";

    long long now_ms = (long long)time(NULL) * 1000LL;
    long long exp_ms = now_ms + 31536000000LL;

    int n = 0;
    if (strstr(path, "/public/start")) {
        n = snprintf(out, cap, "{\"success\":true,\"data\":{\"url\":\"https://key.gmvmoba.com/gmvmoba/getkey\"}}");
    } else if (strstr(path, "/public/connectivity")) {
        n = snprintf(out, cap, "{\"success\":true}");
    } else if (strstr(path, "/public/flag")) {
        n = snprintf(out, cap, "{\"success\":true,\"data\":{\"value\":false,\"hash\":\"\"}}");
    } else if (strstr(path, "/public/expires") || strstr(path, "/public/redeem")) {
        if (dd_query_has_key(path)) {
            n = snprintf(out, cap,
                         "{\"success\":true,\"data\":{\"valid\":true,\"expiration\":%lld,\"now\":%lld,\"hash\":\"\"}}",
                         exp_ms, now_ms);
        } else {
            n = snprintf(out, cap,
                         "{\"success\":true,\"data\":{\"valid\":false,\"expiration\":null,\"now\":%lld,\"hash\":\"\"}}",
                         now_ms);
        }
    } else {
        n = snprintf(out, cap,
                     "{\"success\":true,\"data\":{\"valid\":true,\"expiration\":%lld,\"now\":%lld,\"hash\":\"\"}}",
                     exp_ms, now_ms);
    }

    if (n < 0) return -1;
    return ((size_t)n >= cap) ? (long)(cap - 1) : (long)n;
}

static void dd_http_reply_status(CFWriteStreamRef ws, int status,
                                 const char *body, long blen)
{
    if (!ws) return;
    const char *stext = (status == 200) ? "OK" :
                        (status == 404) ? "Not Found" :
                        (status == 502) ? "Bad Gateway" :
                        (status == 400) ? "Bad Request" : "Error";
    char hdr[256];
    int hlen = snprintf(hdr, sizeof(hdr),
        "HTTP/1.1 %d %s\r\nContent-Type: application/json\r\n"
        "Content-Length: %zu\r\nConnection: close\r\n\r\n",
        status, stext, (size_t)(blen > 0 ? blen : 0));
    if (hlen > 0) CFWriteStreamWrite(ws, (const UInt8 *)hdr, hlen);
    if (blen > 0) CFWriteStreamWrite(ws, (const UInt8 *)body, (CFIndex)blen);
}

static void dd_http_reply(CFWriteStreamRef ws, const char *body, long blen)
{
    dd_http_reply_status(ws, 200, body, blen);
}

static const char *dd_strcasestr(const char *hay, const char *needle)
{
    if (!hay || !needle) return NULL;
    size_t nl = strlen(needle);
    if (nl == 0) return hay;
    for (const char *p = hay; *p; p++) {
        size_t i = 0;
        while (i < nl && p[i] &&
               tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) i++;
        if (i == nl) return p;
    }
    return NULL;
}

static int dd_try_listen_v4(void)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_len    = sizeof(addr);
    addr.sin_family = AF_INET;
    addr.sin_port   = htons((uint16_t)gFakePort);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        DDLog(@"bind :%d fail errno=%d", gFakePort, errno);
        close(fd); return -1;
    }
    if (listen(fd, 128) != 0) { close(fd); return -1; }
    return fd;
}

static void *dd_client_thread(void *arg)
{
    int fd = (int)(intptr_t)arg;

    CFReadStreamRef  rs = NULL;
    CFWriteStreamRef ws = NULL;
    CFStreamCreatePairWithSocket(kCFAllocatorDefault, fd, &rs, &ws);
    if (!rs || !ws) {
        if (rs) CFRelease(rs);
        if (ws) CFRelease(ws);
        if (fd >= 0) close(fd);
        __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
        return NULL;
    }

    CFReadStreamSetProperty(rs, kCFStreamPropertyShouldCloseNativeSocket, kCFBooleanTrue);
    CFWriteStreamSetProperty(ws, kCFStreamPropertyShouldCloseNativeSocket, kCFBooleanTrue);

    CFArrayRef certs = CFArrayCreate(kCFAllocatorDefault, (const void **)&gIdentity, 1, &kCFTypeArrayCallBacks);
    if (certs) {
        const void *keys[4] = {
            kCFStreamSSLCertificates,
            kCFStreamSSLIsServer,
            kCFStreamSSLValidatesCertificateChain,
            kCFStreamSSLLevel
        };
        const void *vals[4] = {
            certs,
            kCFBooleanTrue,
            kCFBooleanFalse,
            kCFStreamSocketSecurityLevelNegotiatedSSL
        };
        CFDictionaryRef ssl = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 4,
                                                 &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);
        if (ssl) {
            CFReadStreamSetProperty(rs, kCFStreamPropertySSLSettings, ssl);
            CFWriteStreamSetProperty(ws, kCFStreamPropertySSLSettings, ssl);
            CFRelease(ssl);
        }
        CFRelease(certs);
    }

    Boolean okR = CFReadStreamOpen(rs);
    Boolean okW = CFWriteStreamOpen(ws);
    DDLog(@"client: open R=%d W=%d", okR, okW);

    if (okR && okW) {
        char req[0x2000];
        size_t len = 0;
        char *hdrEnd = NULL;

        while (len + 1 < sizeof(req)) {
            CFIndex n = CFReadStreamRead(rs, (UInt8 *)req + len, (CFIndex)(sizeof(req) - 1 - len));
            if (n <= 0) break;
            len += (size_t)n;
            req[len] = 0;
            hdrEnd = strstr(req, "\r\n\r\n");
            if (hdrEnd) break;
        }

        if (hdrEnd) {
            // đọc nốt body nếu có content-length
            const char *clp = dd_strcasestr(req, "content-length:");
            if (clp) {
                long cl = strtol(clp + 15, NULL, 10);
                if (cl > 0 && cl < 0x10000) {
                    long have = (long)((req + len) - (hdrEnd + 4));
                    long need = cl - have;
                    if (need > 0) {
                        char junk[0x800];
                        while (need > 0) {
                            size_t chunk = (need < (long)sizeof(junk)) ? (size_t)need : sizeof(junk);
                            CFIndex n = CFReadStreamRead(rs, (UInt8 *)junk, (CFIndex)chunk);
                            if (n <= 0) break;
                            need -= (long)n;
                        }
                    }
                }
            }

            char path[0x400];
            path[0] = 0;
            char *sp1 = strchr(req, ' ');
            if (sp1) {
                const char *p = sp1 + 1;
                size_t i = 0;
                while (p[i] && p[i] != ' ' && p[i] != '\r' && i < 0x200) { path[i] = p[i]; i++; }
                path[i] = 0;
            }

            int kind = dd_path_kind(path);
            if (kind == 0) {
                DDLog(@"fake: path '%s' NOT license -> 404", path);
                const char *body = "{\"success\":false,\"error\":\"not_found\"}";
                dd_http_reply_status(ws, 404, body, (long)strlen(body));
            } else {
                if (kind == 2) DDLog(@"fake: UNKNOWN path '%s' has key= -> guess valid", path);
                char body[0x400];
                long blen = dd_build_json(body, sizeof(body), path);
                DDLog(@"fake req: %s -> %ld bytes", path, blen);
                dd_http_reply(ws, body, blen);
            }
            usleep(30000);
        } else {
            DDLog(@"client: no header end, len=%zu", len);
        }
    }

    if (rs) { CFReadStreamClose(rs); CFRelease(rs); }
    if (ws) { CFWriteStreamClose(ws); CFRelease(ws); }
    __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
    return NULL;
}

static void *dd_fake_server_thread(void *arg)
{
    (void)arg;
    usleep(600000);

    dd_load_identity();
    if (!gIdentity) {
        DDLog(@"fake server: NO identity -> disable (app will use real network)");
        return NULL;
    }

    int fd = -1;
    for (int i = 0; i <= 3 && fd < 0; i++) {
        gFakePort = 0xb935 + i;
        fd = dd_try_listen_v4();
    }
    if (fd < 0) { DDLog(@"fake server: bind all ports fail"); return NULL; }

    __atomic_store_n(&gFakeReady, 1, __ATOMIC_SEQ_CST);
    DDLog(@"fake server READY on 127.0.0.1:%d", gFakePort);

    for (;;) {
        int c = accept(fd, NULL, NULL);
        if (c < 0) { usleep(50000); continue; }

        int n = __atomic_add_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
        if (n >= 128) {
            __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
            close(c);
            continue;
        }

        struct timeval tv = { 5, 0 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        pthread_t th;
        if (pthread_create(&th, NULL, dd_client_thread, (void *)(intptr_t)c) == 0) {
            pthread_detach(th);
        } else {
            __atomic_sub_fetch(&gFakeConns, 1, __ATOMIC_SEQ_CST);
            close(c);
        }
    }
    return NULL;
}

// =====================================================================================
// 5. HOOK connect — fallback syscall
// =====================================================================================

static int dd_connect(int fd, const struct sockaddr *addr, socklen_t len);

static connect_fn orig_connect = NULL;
static pthread_once_t gConnOnce = PTHREAD_ONCE_INIT;

static int dd_raw_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    return (int)syscall(SYS_connect, fd, addr, len);
}

static void *dd_real_connect(void)
{
    const char *libs[] = {
        "/usr/lib/system/libsystem_kernel.dylib",
        "/usr/lib/system/libsystem_info.dylib",
        "/usr/lib/system/libsystem_network.dylib",
        NULL
    };
    for (int i = 0; libs[i]; i++) {
        void *h = dlopen(libs[i], RTLD_LAZY | RTLD_LOCAL);
        if (!h) continue;
        void *p = dlsym(h, "connect");
        if (p && p != (void *)&dd_connect) return p;
    }
    void *p = dlsym(RTLD_NEXT, "connect");
    if (p && p != (void *)&dd_connect) return p;
    p = dlsym(RTLD_DEFAULT, "connect");
    if (p && p != (void *)&dd_connect) return p;
    return NULL;
}

static void dd_conn_init(void)
{
    orig_connect = (connect_fn)dd_real_connect();
    DDLog(@"orig_connect=%p (fallback=%s)", orig_connect,
          orig_connect ? "no" : "syscall");
}

static inline int dd_do_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    if (orig_connect) return orig_connect(fd, addr, len);
    return dd_raw_connect(fd, addr, len);
}

static int dd_connect(int fd, const struct sockaddr *addr, socklen_t len)
{
    pthread_once(&gConnOnce, dd_conn_init);

    if (!addr || !gFakeReady) {
        return dd_do_connect(fd, addr, len);
    }

    if (addr->sa_family == AF_INET && len >= (socklen_t)sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *s4 = (const struct sockaddr_in *)addr;
        uint16_t port = ntohs(s4->sin_port);

        if (port == 443 && dd_is_fake_ip(&s4->sin_addr)) {
            char ipbuf[INET_ADDRSTRLEN];
            inet_ntop(AF_INET, &s4->sin_addr, ipbuf, sizeof(ipbuf));
            DDLog(@"HIJACK %s:443 -> 127.0.0.1:%d", ipbuf, gFakePort);

            struct sockaddr_in fake;
            memcpy(&fake, s4, sizeof(fake));
            fake.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            fake.sin_port        = htons((uint16_t)gFakePort);
            return dd_do_connect(fd, (struct sockaddr *)&fake, sizeof(fake));
        }
    }

    int rc = dd_do_connect(fd, addr, len);
    if (rc < 0 && addr && addr->sa_family == AF_INET &&
        len >= (socklen_t)sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *s4 = (const struct sockaddr_in *)addr;
        char ipbuf[INET_ADDRSTRLEN];
        inet_ntop(AF_INET, &s4->sin_addr, ipbuf, sizeof(ipbuf));
        DDLog(@"connect fail %s:%u errno=%d", ipbuf, ntohs(s4->sin_port), errno);
    }
    return rc;
}

__attribute__((used)) static struct {
    const void *replacement;
    const void *replacee;
} _interpose_connect __attribute__((section("__DATA,__interpose"))) = {
    (const void *)(uintptr_t)&dd_connect,
    (const void *)(uintptr_t)&connect,
};

// =====================================================================================
// 6. JSON GUARD
// =====================================================================================

static IMP gJsonOrigData   = NULL;
static IMP gJsonOrigStream = NULL;
static __thread int tJsonDepth = 0;

static id dd_guard_json_data(id self, SEL _cmd, id data, long opts, NSError **err)
{
    IMP orig = gJsonOrigData;
    if (!orig) return nil;
    if (tJsonDepth > 0) {
        return ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, data, opts, err);
    }
    if (err) *err = nil;
    tJsonDepth = 1;
    @try {
        id ret = ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, data, opts, err);
        tJsonDepth = 0;
        return ret;
    } @catch (NSException *e) {
        DDLog(@"JSON exception: %s | %s", e.name.UTF8String ?: "?", e.reason.UTF8String ?: "?");
        if (err) *err = [NSError errorWithDomain:@"DeltaDumpJSONGuard" code:-1 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    } @catch (...) {
        if (err) *err = [NSError errorWithDomain:@"DeltaDumpJSONGuard" code:-2 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    }
}

static id dd_guard_json_stream(id self, SEL _cmd, id stream, long opts, NSError **err)
{
    IMP orig = gJsonOrigStream;
    if (!orig) return nil;
    if (tJsonDepth > 0) {
        return ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, stream, opts, err);
    }
    if (err) *err = nil;
    tJsonDepth = 1;
    @try {
        id ret = ((id (*)(id, SEL, id, long, NSError **))orig)(self, _cmd, stream, opts, err);
        tJsonDepth = 0;
        return ret;
    } @catch (NSException *e) {
        DDLog(@"JSON stream exception: %s", e.reason.UTF8String ?: "?");
        if (err) *err = [NSError errorWithDomain:@"DeltaDumpJSONGuard" code:-1 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    } @catch (...) {
        if (err) *err = [NSError errorWithDomain:@"DeltaDumpJSONGuard" code:-2 userInfo:nil];
        tJsonDepth = 0;
        return nil;
    }
}

static void dd_json_guard_one(SEL sel, IMP *origOut, IMP newImp)
{
    Class cls = NSClassFromString(@"NSJSONSerialization");
    if (!cls || !sel || !newImp) return;
    Method m = class_getClassMethod(cls, sel);
    if (!m) return;
    IMP old = method_getImplementation(m);
    if (old == newImp) return;
    if (origOut) *origOut = old;
    method_setImplementation(m, newImp);
}

static void dd_json_guard_install(void)
{
    dd_json_guard_one(sel_registerName("JSONObjectWithData:options:error:"),
                      &gJsonOrigData, (IMP)&dd_guard_json_data);
    dd_json_guard_one(sel_registerName("JSONObjectWithStream:options:error:"),
                      &gJsonOrigStream, (IMP)&dd_guard_json_stream);
}

static void dd_json_guard_schedule(void)
{
    dd_json_guard_install();
    static int done = 0;
    if (__atomic_exchange_n(&done, 1, __ATOMIC_SEQ_CST)) return;

    static const double delays[5] = { 0.4, 1.0, 4.0, 10.0, 25.0 };
    for (int i = 0; i < 5; i++) {
        dispatch_time_t t = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delays[i] * 1e9));
        dispatch_after(t, dispatch_get_main_queue(), ^{ dd_json_guard_install(); });
    }
}

// =====================================================================================
// 7. CTOR
// =====================================================================================

__attribute__((constructor))
static void DeltaKeyBypassInit(void)
{
    @autoreleasepool {
        DDLog(@"init v3 (A+ path filter)");

        pthread_once(&gConnOnce, dd_conn_init);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1000000000LL),
                       dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            dd_resolve_fake_hosts();
        });

        dispatch_source_t timer = dispatch_source_create(
            DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
            dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        dispatch_source_set_timer(timer,
            dispatch_time(DISPATCH_TIME_NOW, 300000000000LL),
            300000000000LL, 1000000000LL);
        dispatch_source_set_event_handler(timer, ^{ dd_resolve_fake_hosts(); });
        dispatch_resume(timer);

        pthread_t th;
        if (pthread_create(&th, NULL, dd_fake_server_thread, NULL) == 0) {
            pthread_detach(th);
        }

        dd_json_guard_schedule();
    }
}
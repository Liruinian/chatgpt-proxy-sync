// Optional macOS helper. Bash owns all policy, files and launchctl changes.
// The LaunchAgent's StartInterval remains the fallback if this process exits.
#include <CoreFoundation/CoreFoundation.h>
#include <SystemConfiguration/SystemConfiguration.h>
#include <errno.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static void synchronize(CFRunLoopTimerRef timer, void *context) {
    char *argv[] = {"/bin/bash", (char *)context, "sync", NULL};
    pid_t child;
    int status;
    int error = posix_spawn(&child, argv[0], NULL, NULL, argv, environ);
    if (error) {
        errno = error;
        perror("proxy-sync");
        return;
    }
    // Serialize changes. A notification received meanwhile is delivered when
    // control returns to the run loop. A failed sync retries on the next tick.
    while (waitpid(child, &status, 0) < 0 && errno == EINTR) {}
    (void)timer;
}

static void changed(SCDynamicStoreRef store, CFArrayRef keys, void *context) {
    (void)store;
    (void)keys;
    // Coalesce the burst of notifications during a network switch.
    CFRunLoopTimerRef timer = context;
    CFAbsoluteTime next = CFAbsoluteTimeGetCurrent() + 0.25;
    if (CFRunLoopTimerGetNextFireDate(timer) > next)
        CFRunLoopTimerSetNextFireDate(timer, next);
}

static int watch(char *script) {
    CFRunLoopTimerContext timerContext = { .info = script };
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(),
                                                  30, 0, 0, synchronize, &timerContext);
    if (!timer) return 1;
    SCDynamicStoreContext storeContext = { .info = timer };
    SCDynamicStoreRef store = SCDynamicStoreCreate(NULL, CFSTR("ChatGPTProxySync"),
                                                  changed, &storeContext);
    if (!store) return 1;
    const void *key = CFSTR("State:/Network/Global/Proxies");
    CFArrayRef keys = CFArrayCreate(NULL, &key, 1, &kCFTypeArrayCallBacks);
    if (!keys || !SCDynamicStoreSetNotificationKeys(store, keys, NULL)) return 1;
    CFRunLoopSourceRef source = SCDynamicStoreCreateRunLoopSource(NULL, store, 0);
    if (!source) return 1;
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFRunLoopRun();
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    if (watch(argv[1]) != 0) {
        // If configd is unavailable, fall back to the periodic launchd job.
        execl("/bin/bash", "bash", argv[1], "sync", (char *)NULL);
        return 1;
    }
    return 0;
}

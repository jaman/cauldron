#include "beam.h"

#include <errno.h>
#include <libgen.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "app_config.h"

extern void erl_start(int argc, char **argv);

typedef struct {
    char **argv;
    int argc;
} BeamArgs;

static void mkdir_p(const char *path) {
    char tmp[PATH_MAX];
    snprintf(tmp, sizeof(tmp), "%s", path);
    for (char *p = tmp + 1; *p; p++) {
        if (*p == '/') {
            *p = '\0';
            mkdir(tmp, 0700);
            *p = '/';
        }
    }
    mkdir(tmp, 0700);
}

static void expand_marker(char *buf, size_t size, const char *marker, const char *replacement) {
    char *found = strstr(buf, marker);
    if (!found) return;
    char tail[8192];
    snprintf(tail, sizeof(tail), "%s", found + strlen(marker));
    snprintf(found, size - (size_t)(found - buf), "%s%s", replacement, tail);
}

static void executable_dir(char *out, size_t size) {
    char exe[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
    if (n > 0) {
        exe[n] = '\0';
        char *dir = dirname(exe);
        snprintf(out, size, "%s", dir);
    } else {
        if (!getcwd(out, size)) {
            snprintf(out, size, ".");
        }
    }
}

static void data_directory(char *out, size_t size) {
    const char *xdg = getenv("XDG_DATA_HOME");
    if (xdg && xdg[0]) {
        snprintf(out, size, "%s/%s", xdg, CAULDRON_APP_ID);
    } else {
        const char *home = getenv("HOME");
        snprintf(out, size, "%s/.local/share/%s", home ? home : "/tmp", CAULDRON_APP_ID);
    }
    mkdir_p(out);
}

static void set_subdir(const char *env_name, const char *data, const char *sub) {
    char path[PATH_MAX];
    snprintf(path, sizeof(path), "%s/%s", data, sub);
    mkdir_p(path);
    setenv(env_name, path, 1);
}

static void load_release_env(const char *root, const char *data) {
    char path[PATH_MAX];
    snprintf(path, sizeof(path), "%s/releases/env", root);
    FILE *fp = fopen(path, "r");
    if (!fp) return;

    char line[8192];
    while (fgets(line, sizeof(line), fp)) {
        line[strcspn(line, "\r\n")] = '\0';
        char *eq = strchr(line, '=');
        if (!eq) continue;
        *eq = '\0';
        char val[8192];
        snprintf(val, sizeof(val), "%s", eq + 1);
        expand_marker(val, sizeof(val), "$ROOT", root);
        expand_marker(val, sizeof(val), "$HOME", data);
        setenv(line, val, 1);
    }
    fclose(fp);
}

static BeamArgs *read_start_args(const char *root, const char *data) {
    char path[PATH_MAX];
    snprintf(path, sizeof(path), "%s/releases/start_args", root);
    FILE *fp = fopen(path, "r");
    if (!fp) {
        fprintf(stderr, "cauldron_native: missing %s\n", path);
        return NULL;
    }

    BeamArgs *args = calloc(1, sizeof(BeamArgs));
    args->argv = calloc(256, sizeof(char *));
    args->argv[args->argc++] = strdup("beam");

    char line[8192];
    while (fgets(line, sizeof(line), fp) && args->argc < 255) {
        line[strcspn(line, "\r\n")] = '\0';
        if (!line[0]) continue;
        expand_marker(line, sizeof(line), "$ROOT", root);
        expand_marker(line, sizeof(line), "$HOME", data);
        args->argv[args->argc++] = strdup(line);
    }
    fclose(fp);
    return args;
}

static void *beam_thread_main(void *ctx) {
    BeamArgs *args = (BeamArgs *)ctx;
    if (args) {
        erl_start(args->argc, args->argv);
    }
    return NULL;
}

void cn_linux_beam_start(void) {
    static int started = 0;
    if (started) return;
    started = 1;

    char exe_dir[PATH_MAX];
    char root[PATH_MAX];
    char data[PATH_MAX];
    char bindir[PATH_MAX];
    char ld_path[PATH_MAX * 2];

    executable_dir(exe_dir, sizeof(exe_dir));
    snprintf(root, sizeof(root), "%s/otp", exe_dir);
    data_directory(data, sizeof(data));

    set_subdir("XDG_CONFIG_HOME", data, "config");
    set_subdir("XDG_DATA_HOME", data, "data");
    set_subdir("XDG_STATE_HOME", data, "state");
    set_subdir("XDG_CACHE_HOME", data, "cache");
    set_subdir("TMPDIR", data, "tmp");

    setenv("CAULDRON_NATIVE_DATA", data, 1);
    setenv("ROOTDIR", root, 1);
    snprintf(bindir, sizeof(bindir), "%s/bin", root);
    setenv("BINDIR", bindir, 1);
    setenv("EMU", "beam", 1);
    setenv("PROGNAME", "erl", 1);
    setenv("ERL_CRASH_DUMP_SECONDS", "0", 1);

    const char *existing_ld = getenv("LD_LIBRARY_PATH");
    if (existing_ld && existing_ld[0]) {
        snprintf(ld_path, sizeof(ld_path), "%s/lib:%s/lib:%s", exe_dir, root, existing_ld);
    } else {
        snprintf(ld_path, sizeof(ld_path), "%s/lib:%s/lib", exe_dir, root);
    }
    setenv("LD_LIBRARY_PATH", ld_path, 1);

    load_release_env(root, data);
    BeamArgs *args = read_start_args(root, data);
    if (!args) return;

    pthread_attr_t attr;
    pthread_t thread;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 16 * 1024 * 1024);
    pthread_create(&thread, &attr, beam_thread_main, args);
    pthread_detach(thread);
    pthread_attr_destroy(&attr);
}

/* Coupe le son des flux PulseAudio de cette application, sans attendre que leur tampon se vide. */
#include <poll.h>
#include <pulse/pulseaudio.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static const char *TARGET = "rbplay";
static pa_mainloop *loop;
static pa_context *context;
static int announced;
static int pending;
static int waiting;
static int want_mute;
static int matched;
static int listing_only;

static void finish(void) {
    if (!waiting) {
        return;
    }
    waiting = 0;
    printf("ok\n");
    fflush(stdout);
}

static void mute_cb(pa_context *ctx, int success, void *userdata) {
    (void) ctx;
    (void) success;
    (void) userdata;
    if (pending > 0) {
        pending--;
    }
    if (pending == 0) {
        finish();
    }
}

static void info_cb(pa_context *ctx, const pa_sink_input_info *info, int eol, void *userdata) {
    const char *app;

    (void) userdata;
    if (eol) {
        if (listing_only) {
            printf("%s\n", matched ? "yes" : "no");
            fflush(stdout);
            waiting = 0;
            listing_only = 0;
            return;
        }
        if (pending == 0) {
            finish();
        }
        return;
    }

    app = pa_proplist_gets(info->proplist, "application.name");
    if (app && strncmp(app, TARGET, strlen(TARGET)) == 0) {
        matched = 1;
        if (listing_only) {
            return;
        }
        pending++;
        pa_context_set_sink_input_mute(ctx, info->index, want_mute, mute_cb, NULL);
    }
}

static void request_mute(int mute) {
    if (pa_context_get_state(context) != PA_CONTEXT_READY) {
        printf("ok\n");
        fflush(stdout);
        return;
    }
    want_mute = mute;
    pending = 0;
    waiting = 1;
    pa_context_get_sink_input_info_list(context, info_cb, NULL);
}

static void query(void) {
    if (pa_context_get_state(context) != PA_CONTEXT_READY) {
        printf("no\n");
        fflush(stdout);
        return;
    }
    matched = 0;
    listing_only = 1;
    pending = 0;
    waiting = 1;
    pa_context_get_sink_input_info_list(context, info_cb, NULL);
}

static void state_cb(pa_context *ctx, void *userdata) {
    pa_context_state_t state;

    (void) ctx;
    (void) userdata;
    state = pa_context_get_state(context);
    if (state == PA_CONTEXT_READY && !announced) {
        announced = 1;
        printf("ready\n");
        fflush(stdout);
    }
    if (state == PA_CONTEXT_FAILED || state == PA_CONTEXT_TERMINATED) {
        fprintf(stderr, "pulse indisponible\n");
        pa_mainloop_quit(loop, 1);
    }
}

int main(void) {
    char line[32];
    struct pollfd input;

    loop = pa_mainloop_new();
    context = pa_context_new(pa_mainloop_get_api(loop), "rbplay-gate");
    pa_context_set_state_callback(context, state_cb, NULL);
    if (pa_context_connect(context, NULL, PA_CONTEXT_NOFLAGS, NULL) < 0) {
        return 1;
    }

    input.fd = STDIN_FILENO;
    input.events = POLLIN;
    while (1) {
        if (waiting) {
            pa_mainloop_iterate(loop, 1, NULL);
            continue;
        }
        pa_mainloop_iterate(loop, 0, NULL);
        if (poll(&input, 1, 30) <= 0) {
            continue;
        }
        if (!fgets(line, sizeof line, stdin)) {
            break;
        }
        if (line[0] == '1') {
            request_mute(1);
        } else if (line[0] == '0') {
            request_mute(0);
        } else         if (line[0] == '?') {
            query();
        } else if (line[0] == 'q') {
            break;
        }
    }
    return 0;
}

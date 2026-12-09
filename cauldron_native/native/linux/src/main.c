#include <adwaita.h>
#include <gtk/gtk.h>
#include <stdlib.h>
#include <string.h>

#include "app_config.h"
#include "beam.h"
#include "cauldron_native.h"
#include "ui_store.h"

typedef struct {
    AdwApplication *app;
    GtkWindow *window;
    GtkWidget *root_container;
    GtkWidget *frame_picture;
    CnUiStore *store;
    gboolean ui_active;
} CnLinuxHost;

static CnLinuxHost host = {0};

typedef struct {
    uint8_t *bytes;
    size_t size;
} CnBytesPayload;

typedef struct {
    uint8_t *rgba;
    int width;
    int height;
} CnFramePayload;

static gboolean apply_ui_on_main(gpointer user_data) {
    CnBytesPayload *payload = (CnBytesPayload *)user_data;
    if (host.store && host.window) {
        cn_ui_store_apply_patch(host.store, payload->bytes, payload->size);
        GtkWidget *rendered = cn_ui_store_render_root(host.store);
        if (rendered) {
            host.ui_active = TRUE;
            adw_application_window_set_content(ADW_APPLICATION_WINDOW(host.window), rendered);
        }
    }
    free(payload->bytes);
    free(payload);
    return G_SOURCE_REMOVE;
}

static gboolean apply_request_on_main(gpointer user_data) {
    CnBytesPayload *payload = (CnBytesPayload *)user_data;
    cn_linux_handle_request(host.window, payload->bytes, payload->size);
    free(payload->bytes);
    free(payload);
    return G_SOURCE_REMOVE;
}

static gboolean apply_frame_on_main(gpointer user_data) {
    CnFramePayload *frame = (CnFramePayload *)user_data;
    if (host.frame_picture && !host.ui_active) {
        GBytes *bytes = g_bytes_new_take(frame->rgba, (gsize)frame->width * (gsize)frame->height * 4);
        GdkTexture *texture = gdk_memory_texture_new(
            frame->width, frame->height, GDK_MEMORY_R8G8B8A8, bytes, (gsize)frame->width * 4);
        gtk_picture_set_paintable(GTK_PICTURE(host.frame_picture), GDK_PAINTABLE(texture));
        g_object_unref(texture);
        g_bytes_unref(bytes);
    } else {
        free(frame->rgba);
    }
    free(frame);
    return G_SOURCE_REMOVE;
}

static gboolean quit_on_main(gpointer user_data) {
    (void)user_data;
    if (host.app) g_application_quit(G_APPLICATION(host.app));
    return G_SOURCE_REMOVE;
}

void cn_platform_ui(const uint8_t *json, size_t size) {
    CnBytesPayload *payload = calloc(1, sizeof(CnBytesPayload));
    if (!payload) return;
    payload->bytes = malloc(size);
    if (!payload->bytes) {
        free(payload);
        return;
    }
    memcpy(payload->bytes, json, size);
    payload->size = size;
    g_idle_add(apply_ui_on_main, payload);
}

void cn_platform_request(const uint8_t *json, size_t size) {
    CnBytesPayload *payload = calloc(1, sizeof(CnBytesPayload));
    if (!payload) return;
    payload->bytes = malloc(size);
    if (!payload->bytes) {
        free(payload);
        return;
    }
    memcpy(payload->bytes, json, size);
    payload->size = size;
    g_idle_add(apply_request_on_main, payload);
}

void cn_platform_present(const uint8_t *rgba, int width, int height) {
    size_t total = (size_t)width * (size_t)height * 4;
    CnFramePayload *frame = calloc(1, sizeof(CnFramePayload));
    if (!frame) return;
    frame->rgba = malloc(total);
    if (!frame->rgba) {
        free(frame);
        return;
    }
    memcpy(frame->rgba, rgba, total);
    frame->width = width;
    frame->height = height;
    g_idle_add(apply_frame_on_main, frame);
}

void cn_platform_overlay(const uint8_t *packed, size_t size) {
    (void)packed;
    (void)size;
}

void cn_platform_quit(void) {
    g_idle_add(quit_on_main, NULL);
}

void *cn_platform_gpu_surface(void) {
    if (!host.window) return NULL;
    GtkNative *native = GTK_NATIVE(host.window);
    return gtk_native_get_surface(native);
}

void cn_platform_hide_gpu_surface(void) {}

static void report_window_geometry(GtkWindow *window) {
    int width = gtk_widget_get_width(GTK_WIDGET(window));
    int height = gtk_widget_get_height(GTK_WIDGET(window));
    if (width <= 0) width = CAULDRON_WINDOW_WIDTH;
    if (height <= 0) height = CAULDRON_WINDOW_HEIGHT;
    int scale = gtk_widget_get_scale_factor(GTK_WIDGET(window));
    cn_screen(width, height, (float)scale, 0.0f, 0.0f, 0.0f, 0.0f);
    cn_ui_send_window(width, height);
}

static void on_window_size_notify(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)pspec;
    (void)user_data;
    report_window_geometry(GTK_WINDOW(obj));
}

static void on_window_active_notify(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)pspec;
    (void)user_data;
    gboolean active = gtk_window_is_active(GTK_WINDOW(obj));
    cn_lifecycle(active ? CN_LIFECYCLE_ACTIVE : CN_LIFECYCLE_INACTIVE);
}

static void on_activate(GtkApplication *app, gpointer user_data) {
    (void)user_data;
    host.store = cn_ui_store_new();

    GtkWidget *window = adw_application_window_new(app);
    host.window = GTK_WINDOW(window);
    gtk_window_set_title(host.window, CAULDRON_APP_NAME);
    gtk_window_set_default_size(host.window, CAULDRON_WINDOW_WIDTH, CAULDRON_WINDOW_HEIGHT);
    gtk_widget_set_size_request(window, CAULDRON_WINDOW_MIN_WIDTH, CAULDRON_WINDOW_MIN_HEIGHT);

    host.frame_picture = gtk_picture_new();
    adw_application_window_set_content(ADW_APPLICATION_WINDOW(window), host.frame_picture);

    g_signal_connect(window, "notify::default-width", G_CALLBACK(on_window_size_notify), NULL);
    g_signal_connect(window, "notify::default-height", G_CALLBACK(on_window_size_notify), NULL);
    g_signal_connect(window, "notify::is-active", G_CALLBACK(on_window_active_notify), NULL);

    gtk_window_present(host.window);
    report_window_geometry(host.window);
    cn_lifecycle(CN_LIFECYCLE_ACTIVE);
    cn_linux_beam_start();
}

int main(int argc, char **argv) {
    host.app = adw_application_new(CAULDRON_APP_ID, G_APPLICATION_DEFAULT_FLAGS);
    g_signal_connect(host.app, "activate", G_CALLBACK(on_activate), NULL);
    int status = g_application_run(G_APPLICATION(host.app), argc, argv);
    if (host.store) cn_ui_store_free(host.store);
    g_object_unref(host.app);
    return status;
}

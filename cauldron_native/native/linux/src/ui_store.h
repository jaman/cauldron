#ifndef CAULDRON_LINUX_UI_STORE_H
#define CAULDRON_LINUX_UI_STORE_H

#include <adwaita.h>
#include <gtk/gtk.h>
#include <stddef.h>
#include <stdint.h>

typedef struct CnUiStore CnUiStore;

CnUiStore *cn_ui_store_new(void);
void cn_ui_store_free(CnUiStore *store);

void cn_ui_store_apply_patch(CnUiStore *store, const uint8_t *json, size_t size);
GtkWidget *cn_ui_store_render_root(CnUiStore *store);

void cn_ui_send_event_null(const char *id, const char *kind);
void cn_ui_send_event_string(const char *id, const char *kind, const char *value);
void cn_ui_send_event_bool(const char *id, const char *kind, gboolean value);
void cn_ui_send_event_number(const char *id, const char *kind, double value);
void cn_ui_send_event_int(const char *id, const char *kind, int value);
void cn_ui_send_window(int width, int height);

void cn_linux_handle_request(GtkWindow *window, const uint8_t *json, size_t size);

#endif

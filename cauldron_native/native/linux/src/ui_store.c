#include "ui_store.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "app_config.h"
#include "cauldron_native.h"
#include "cn_json.h"

typedef struct {
    char *id;
    char *type;
    CnJsonValue *props;
    char **events;
    size_t event_count;
    char **children;
    size_t child_count;
} CnNode;

struct CnUiStore {
    char *root_id;
    GHashTable *nodes;
};

static GtkWidget *render_node(CnUiStore *store, const char *id);

static void cn_node_free(gpointer ptr) {
    CnNode *node = (CnNode *)ptr;
    if (!node) return;
    free(node->id);
    free(node->type);
    cn_json_free(node->props);
    for (size_t i = 0; i < node->event_count; i++) free(node->events[i]);
    free(node->events);
    for (size_t i = 0; i < node->child_count; i++) free(node->children[i]);
    free(node->children);
    free(node);
}

static bool node_has_event(const CnNode *node, const char *event_name) {
    if (!node || !event_name) return false;
    for (size_t i = 0; i < node->event_count; i++) {
        if (strcmp(node->events[i], event_name) == 0) return true;
    }
    return false;
}

static const char *node_prop_string(const CnNode *node, const char *key) {
    return cn_json_string(cn_json_object_get(node->props, key));
}

static bool node_prop_bool(const CnNode *node, const char *key, bool fallback) {
    return cn_json_bool(cn_json_object_get(node->props, key), fallback);
}

static double node_prop_number(const CnNode *node, const char *key, double fallback) {
    return cn_json_number(cn_json_object_get(node->props, key), fallback);
}

static void emit_json(const char *payload) {
    if (!payload) return;
    cn_ui_event((const uint8_t *)payload, strlen(payload));
}

void cn_ui_send_event_null(const char *id, const char *kind) {
    char *eid = cn_json_escape_string(id);
    char *ekind = cn_json_escape_string(kind);
    char *buf = g_strdup_printf("{\"id\":%s,\"kind\":%s}", eid, ekind);
    emit_json(buf);
    g_free(buf);
    free(eid);
    free(ekind);
}

void cn_ui_send_event_string(const char *id, const char *kind, const char *value) {
    char *eid = cn_json_escape_string(id);
    char *ekind = cn_json_escape_string(kind);
    char *eval = cn_json_escape_string(value ? value : "");
    char *buf = g_strdup_printf("{\"id\":%s,\"kind\":%s,\"value\":%s}", eid, ekind, eval);
    emit_json(buf);
    g_free(buf);
    free(eid);
    free(ekind);
    free(eval);
}

void cn_ui_send_event_bool(const char *id, const char *kind, gboolean value) {
    char *eid = cn_json_escape_string(id);
    char *ekind = cn_json_escape_string(kind);
    char *buf = g_strdup_printf("{\"id\":%s,\"kind\":%s,\"value\":%s}", eid, ekind,
                                value ? "true" : "false");
    emit_json(buf);
    g_free(buf);
    free(eid);
    free(ekind);
}

void cn_ui_send_event_number(const char *id, const char *kind, double value) {
    char *eid = cn_json_escape_string(id);
    char *ekind = cn_json_escape_string(kind);
    char *buf = g_strdup_printf("{\"id\":%s,\"kind\":%s,\"value\":%.6g}", eid, ekind, value);
    emit_json(buf);
    g_free(buf);
    free(eid);
    free(ekind);
}

void cn_ui_send_event_int(const char *id, const char *kind, int value) {
    char *eid = cn_json_escape_string(id);
    char *ekind = cn_json_escape_string(kind);
    char *buf = g_strdup_printf("{\"id\":%s,\"kind\":%s,\"value\":%d}", eid, ekind, value);
    emit_json(buf);
    g_free(buf);
    free(eid);
    free(ekind);
}

void cn_ui_send_window(int width, int height) {
    char *buf = g_strdup_printf("{\"window\":{\"width\":%d,\"height\":%d,\"compact\":false}}",
                                width, height);
    emit_json(buf);
    g_free(buf);
}

CnUiStore *cn_ui_store_new(void) {
    CnUiStore *store = calloc(1, sizeof(CnUiStore));
    if (!store) return NULL;
    store->nodes = g_hash_table_new_full(g_str_hash, g_str_equal, NULL, cn_node_free);
    return store;
}

void cn_ui_store_free(CnUiStore *store) {
    if (!store) return;
    free(store->root_id);
    g_hash_table_destroy(store->nodes);
    free(store);
}

static char **copy_string_array(const CnJsonValue *arr, size_t *out_count) {
    *out_count = 0;
    if (!arr || arr->type != CN_JSON_ARRAY || arr->as.array.count == 0) return NULL;
    char **list = calloc(arr->as.array.count, sizeof(char *));
    if (!list) return NULL;
    size_t count = 0;
    for (size_t i = 0; i < arr->as.array.count; i++) {
        const char *s = cn_json_string(arr->as.array.items[i]);
        if (s) list[count++] = strdup(s);
    }
    *out_count = count;
    return list;
}

static void upsert_node(CnUiStore *store, const CnJsonValue *record) {
    const char *id = cn_json_string(cn_json_object_get(record, "id"));
    const char *type = cn_json_string(cn_json_object_get(record, "type"));
    if (!id || !type) return;

    CnNode *node = calloc(1, sizeof(CnNode));
    if (!node) return;
    node->id = strdup(id);
    node->type = strdup(type);
    node->props = cn_json_clone(cn_json_object_get(record, "props"));
    node->events = copy_string_array(cn_json_object_get(record, "events"), &node->event_count);
    node->children = copy_string_array(cn_json_object_get(record, "children"), &node->child_count);

    g_hash_table_replace(store->nodes, node->id, node);
}

void cn_ui_store_apply_patch(CnUiStore *store, const uint8_t *json, size_t size) {
    if (!store || !json || size == 0) return;
    CnJsonValue *patch = cn_json_parse((const char *)json, size);
    if (!patch || patch->type != CN_JSON_OBJECT) {
        cn_json_free(patch);
        return;
    }

    const CnJsonValue *nodes = cn_json_object_get(patch, "nodes");
    if (nodes && nodes->type == CN_JSON_ARRAY) {
        for (size_t i = 0; i < nodes->as.array.count; i++) {
            upsert_node(store, nodes->as.array.items[i]);
        }
    }

    const CnJsonValue *removed = cn_json_object_get(patch, "removed");
    if (removed && removed->type == CN_JSON_ARRAY) {
        for (size_t i = 0; i < removed->as.array.count; i++) {
            const char *id = cn_json_string(removed->as.array.items[i]);
            if (id) g_hash_table_remove(store->nodes, id);
        }
    }

    const char *root = cn_json_string(cn_json_object_get(patch, "root"));
    if (root) {
        free(store->root_id);
        store->root_id = strdup(root);
    }

    cn_json_free(patch);
}

static void on_button_clicked(GtkButton *button, gpointer user_data) {
    (void)button;
    const char *id = (const char *)user_data;
    cn_ui_send_event_null(id, "tap");
}

static void on_entry_changed(GtkEditable *editable, gpointer user_data) {
    const char *id = (const char *)user_data;
    cn_ui_send_event_string(id, "change", gtk_editable_get_text(editable));
}

static void on_entry_activate(GtkEntry *entry, gpointer user_data) {
    const char *id = (const char *)user_data;
    cn_ui_send_event_string(id, "submit", gtk_editable_get_text(GTK_EDITABLE(entry)));
}

static void on_switch_notify(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)pspec;
    const char *id = (const char *)user_data;
    gboolean active = gtk_switch_get_active(GTK_SWITCH(obj));
    cn_ui_send_event_bool(id, "change", active);
}

static void on_scale_changed(GtkRange *range, gpointer user_data) {
    const char *id = (const char *)user_data;
    cn_ui_send_event_number(id, "change", gtk_range_get_value(range));
}

static void on_sidebar_row_selected(GtkListBox *box, GtkListBoxRow *row, gpointer user_data) {
    (void)box;
    if (!row) return;
    const char *split_id = (const char *)user_data;
    int idx = GPOINTER_TO_INT(g_object_get_data(G_OBJECT(row), "cn-sidebar-index"));
    cn_ui_send_event_int(split_id, "select", idx);
}

static void on_search_changed(GtkSearchEntry *entry, gpointer user_data) {
    const char *id = (const char *)user_data;
    cn_ui_send_event_string(id, "search", gtk_editable_get_text(GTK_EDITABLE(entry)));
}

static void on_paned_position(GObject *obj, GParamSpec *pspec, gpointer user_data) {
    (void)pspec;
    const char *id = (const char *)user_data;
    int pos = gtk_paned_get_position(GTK_PANED(obj));
    cn_ui_send_event_int(id, "resize", pos);
}

static void on_copy_code_clicked(GtkButton *button, gpointer user_data) {
    const char *code = (const char *)user_data;
    GdkClipboard *clipboard = gtk_widget_get_clipboard(GTK_WIDGET(button));
    if (clipboard && code) gdk_clipboard_set_text(clipboard, code);
}

static void on_audio_toggle(GtkButton *button, gpointer user_data) {
    GtkMediaStream *stream = GTK_MEDIA_STREAM(user_data);
    if (!stream) return;
    if (gtk_media_stream_get_playing(stream)) {
        gtk_media_stream_pause(stream);
        gtk_button_set_icon_name(button, "media-playback-start-symbolic");
    } else {
        gtk_media_stream_play(stream);
        gtk_button_set_icon_name(button, "media-playback-pause-symbolic");
    }
}

static void apply_font_class(GtkWidget *widget, const char *font_name) {
    if (!font_name) return;
    if (strcmp(font_name, "large_title") == 0) gtk_widget_add_css_class(widget, "title-1");
    else if (strcmp(font_name, "title") == 0) gtk_widget_add_css_class(widget, "title-2");
    else if (strcmp(font_name, "title2") == 0) gtk_widget_add_css_class(widget, "title-3");
    else if (strcmp(font_name, "title3") == 0) gtk_widget_add_css_class(widget, "title-4");
    else if (strcmp(font_name, "headline") == 0) gtk_widget_add_css_class(widget, "heading");
    else if (strcmp(font_name, "caption") == 0) gtk_widget_add_css_class(widget, "caption");
    else if (strcmp(font_name, "footnote") == 0) gtk_widget_add_css_class(widget, "dim-label");
}

static void apply_modifiers(GtkWidget *widget, const CnNode *node) {
    if (!widget || !node || !node->props) return;

    if (node_prop_bool(node, "disabled", false)) {
        gtk_widget_set_sensitive(widget, FALSE);
    }

    const CnJsonValue *mods = cn_json_object_get(node->props, "modifiers");
    if (!mods || mods->type != CN_JSON_ARRAY) return;

    for (size_t i = 0; i < mods->as.array.count; i++) {
        const CnJsonValue *pair = mods->as.array.items[i];
        if (!pair || pair->type != CN_JSON_ARRAY || pair->as.array.count != 2) continue;
        const char *name = cn_json_string(pair->as.array.items[0]);
        const CnJsonValue *val = pair->as.array.items[1];
        if (!name || !val) continue;

        if (strcmp(name, "padding") == 0) {
            int pad = 12;
            if (val->type == CN_JSON_NUMBER) pad = (int)val->as.number;
            gtk_widget_set_margin_top(widget, pad);
            gtk_widget_set_margin_bottom(widget, pad);
            gtk_widget_set_margin_start(widget, pad);
            gtk_widget_set_margin_end(widget, pad);
        } else if (strcmp(name, "font") == 0) {
            apply_font_class(widget, cn_json_string(val));
        } else if (strcmp(name, "opacity") == 0 && val->type == CN_JSON_NUMBER) {
            gtk_widget_set_opacity(widget, val->as.number);
        } else if (strcmp(name, "frame") == 0 && val->type == CN_JSON_OBJECT) {
            const CnJsonValue *w = cn_json_object_get(val, "width");
            const CnJsonValue *h = cn_json_object_get(val, "height");
            if (cn_json_has_number(w) || cn_json_has_number(h)) {
                gtk_widget_set_size_request(widget,
                                            cn_json_has_number(w) ? (int)w->as.number : -1,
                                            cn_json_has_number(h) ? (int)h->as.number : -1);
            }
            const char *max_w = cn_json_string(cn_json_object_get(val, "max_width"));
            if (max_w && strcmp(max_w, "infinity") == 0) gtk_widget_set_hexpand(widget, TRUE);
            const char *max_h = cn_json_string(cn_json_object_get(val, "max_height"));
            if (max_h && strcmp(max_h, "infinity") == 0) gtk_widget_set_vexpand(widget, TRUE);
        }
    }
}

static GtkWidget *render_split(CnUiStore *store, const CnNode *node) {
    GtkWidget *split = adw_overlay_split_view_new();
    adw_overlay_split_view_set_min_sidebar_width(ADW_OVERLAY_SPLIT_VIEW(split), 220.0);
    adw_overlay_split_view_set_max_sidebar_width(ADW_OVERLAY_SPLIT_VIEW(split), 340.0);

    GtkWidget *sidebar_box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
    const char *title = node_prop_string(node, "title");
    if (title && title[0]) {
        GtkWidget *header = adw_header_bar_new();
        adw_header_bar_set_title_widget(ADW_HEADER_BAR(header), gtk_label_new(title));
        gtk_box_append(GTK_BOX(sidebar_box), header);
    }

    const char *search = node_prop_string(node, "search");
    if (search) {
        GtkWidget *entry = gtk_search_entry_new();
        gtk_editable_set_text(GTK_EDITABLE(entry), search);
        g_signal_connect_data(entry, "search-changed", G_CALLBACK(on_search_changed),
                              g_strdup(node->id), (GClosureNotify)g_free, 0);
        gtk_box_append(GTK_BOX(sidebar_box), entry);
    }

    GtkWidget *list = gtk_list_box_new();
    gtk_widget_add_css_class(list, "navigation-sidebar");
    gtk_widget_set_vexpand(list, TRUE);

    int row_index = 0;
    int selected_index = (int)node_prop_number(node, "selected", -1.0);
    GtkWidget *footer_widget = NULL;
    GtkWidget *detail_widget = NULL;

    for (size_t i = 0; i < node->child_count; i++) {
        CnNode *part = g_hash_table_lookup(store->nodes, node->children[i]);
        if (!part) continue;

        if (strcmp(part->type, "sidebar") == 0) {
            for (size_t c = 0; c < part->child_count; c++) {
                GtkWidget *row_child = render_node(store, part->children[c]);
                if (!row_child) continue;
                GtkWidget *row = gtk_list_box_row_new();
                gtk_list_box_row_set_child(GTK_LIST_BOX_ROW(row), row_child);
                g_object_set_data(G_OBJECT(row), "cn-sidebar-index", GINT_TO_POINTER(row_index));
                gtk_list_box_append(GTK_LIST_BOX(list), row);
                if (row_index == selected_index) {
                    gtk_list_box_select_row(GTK_LIST_BOX(list), GTK_LIST_BOX_ROW(row));
                }
                row_index++;
            }
        } else if (strcmp(part->type, "sidebar_footer") == 0) {
            footer_widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
            for (size_t c = 0; c < part->child_count; c++) {
                GtkWidget *child = render_node(store, part->children[c]);
                if (child) gtk_box_append(GTK_BOX(footer_widget), child);
            }
        } else if (strcmp(part->type, "detail") == 0) {
            detail_widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
            gtk_widget_set_hexpand(detail_widget, TRUE);
            gtk_widget_set_vexpand(detail_widget, TRUE);
            for (size_t c = 0; c < part->child_count; c++) {
                GtkWidget *child = render_node(store, part->children[c]);
                if (child) gtk_box_append(GTK_BOX(detail_widget), child);
            }
        }
    }

    g_signal_connect_data(list, "row-selected", G_CALLBACK(on_sidebar_row_selected),
                          g_strdup(node->id), (GClosureNotify)g_free, 0);

    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_widget_set_vexpand(scroller, TRUE);
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), list);
    gtk_box_append(GTK_BOX(sidebar_box), scroller);
    if (footer_widget) gtk_box_append(GTK_BOX(sidebar_box), footer_widget);

    adw_overlay_split_view_set_sidebar(ADW_OVERLAY_SPLIT_VIEW(split), sidebar_box);
    adw_overlay_split_view_set_content(
        ADW_OVERLAY_SPLIT_VIEW(split),
        detail_widget ? detail_widget : gtk_box_new(GTK_ORIENTATION_VERTICAL, 0));

    return split;
}

static GtkWidget *render_inspector(CnUiStore *store, const CnNode *node) {
    GtkWidget *paned = gtk_paned_new(GTK_ORIENTATION_HORIZONTAL);
    gtk_paned_set_wide_handle(GTK_PANED(paned), TRUE);
    gtk_widget_set_hexpand(paned, TRUE);
    gtk_widget_set_vexpand(paned, TRUE);

    GtkWidget *primary = NULL;
    GtkWidget *inspector = NULL;
    bool open = node_prop_bool(node, "open", true);

    if (node->child_count > 0) primary = render_node(store, node->children[0]);
    if (open && node->child_count > 1) inspector = render_node(store, node->children[1]);

    if (primary) {
        gtk_paned_set_start_child(GTK_PANED(paned), primary);
        gtk_paned_set_resize_start_child(GTK_PANED(paned), TRUE);
        gtk_paned_set_shrink_start_child(GTK_PANED(paned), FALSE);
    }

    if (inspector) {
        gtk_paned_set_end_child(GTK_PANED(paned), inspector);
        gtk_paned_set_resize_end_child(GTK_PANED(paned), FALSE);
        gtk_paned_set_shrink_end_child(GTK_PANED(paned), FALSE);
        int width = (int)node_prop_number(node, "width", 360.0);
        int position = CAULDRON_WINDOW_WIDTH - width;
        if (position > 240) gtk_paned_set_position(GTK_PANED(paned), position);
    }

    if (node_has_event(node, "resize")) {
        g_signal_connect_data(paned, "notify::position", G_CALLBACK(on_paned_position),
                              g_strdup(node->id), (GClosureNotify)g_free, 0);
    }

    return paned;
}

static GtkWidget *render_markdown(const CnNode *node) {
    const char *content = node_prop_string(node, "content");
    if (!content) content = node_prop_string(node, "markdown");
    if (!content) content = "";

    GtkWidget *view = gtk_text_view_new();
    gtk_text_view_set_editable(GTK_TEXT_VIEW(view), FALSE);
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(view), GTK_WRAP_WORD_CHAR);
    gtk_widget_set_hexpand(view, TRUE);
    gtk_widget_set_vexpand(view, TRUE);

    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
    GtkTextTag *h1 = gtk_text_buffer_create_tag(buffer, "h1", "scale", 1.45, "weight",
                                                PANGO_WEIGHT_BOLD, NULL);
    GtkTextTag *h2 = gtk_text_buffer_create_tag(buffer, "h2", "scale", 1.25, "weight",
                                                PANGO_WEIGHT_BOLD, NULL);
    GtkTextTag *mono = gtk_text_buffer_create_tag(buffer, "mono", "family", "monospace", NULL);

    GtkTextIter iter;
    gtk_text_buffer_get_end_iter(buffer, &iter);

    char **lines = g_strsplit(content, "\n", -1);
    bool in_fence = false;
    for (size_t i = 0; lines && lines[i]; i++) {
        const char *line = lines[i];
        if (g_str_has_prefix(line, "```")) {
            in_fence = !in_fence;
            continue;
        }
        if (in_fence) {
            gtk_text_buffer_insert_with_tags(buffer, &iter, line, -1, mono, NULL);
        } else if (g_str_has_prefix(line, "# ")) {
            gtk_text_buffer_insert_with_tags(buffer, &iter, line + 2, -1, h1, NULL);
        } else if (g_str_has_prefix(line, "## ")) {
            gtk_text_buffer_insert_with_tags(buffer, &iter, line + 3, -1, h2, NULL);
        } else {
            gtk_text_buffer_insert(buffer, &iter, line, -1);
        }
        gtk_text_buffer_insert(buffer, &iter, "\n", 1);
    }
    g_strfreev(lines);

    GtkWidget *scroller = gtk_scrolled_window_new();
    gtk_widget_set_hexpand(scroller, TRUE);
    gtk_widget_set_vexpand(scroller, TRUE);
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), view);
    return scroller;
}

static GtkWidget *render_code_block(const CnNode *node) {
    const char *code = node_prop_string(node, "code");
    if (!code) code = node_prop_string(node, "content");
    if (!code) code = "";
    const char *lang = node_prop_string(node, "language");

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4);
    gtk_widget_add_css_class(box, "card");

    GtkWidget *header = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    GtkWidget *lang_label = gtk_label_new(lang ? lang : "code");
    gtk_widget_set_hexpand(lang_label, TRUE);
    gtk_widget_set_halign(lang_label, GTK_ALIGN_START);
    gtk_widget_add_css_class(lang_label, "dim-label");
    gtk_box_append(GTK_BOX(header), lang_label);

    GtkWidget *copy_btn = gtk_button_new_with_label("Copy");
    gtk_widget_add_css_class(copy_btn, "flat");
    g_signal_connect_data(copy_btn, "clicked", G_CALLBACK(on_copy_code_clicked), g_strdup(code),
                          (GClosureNotify)g_free, 0);
    gtk_box_append(GTK_BOX(header), copy_btn);
    gtk_box_append(GTK_BOX(box), header);

    GtkWidget *view = gtk_text_view_new();
    gtk_text_view_set_editable(GTK_TEXT_VIEW(view), FALSE);
    gtk_text_view_set_monospace(GTK_TEXT_VIEW(view), TRUE);
    gtk_text_buffer_set_text(gtk_text_view_get_buffer(GTK_TEXT_VIEW(view)), code, -1);
    gtk_box_append(GTK_BOX(box), view);

    return box;
}

static GtkWidget *render_image(const CnNode *node) {
    const char *source = node_prop_string(node, "source");
    if (!source) source = node_prop_string(node, "path");
    if (!source) source = node_prop_string(node, "name");

    GtkWidget *picture = gtk_picture_new();
    gtk_picture_set_can_shrink(GTK_PICTURE(picture), TRUE);
    gtk_picture_set_content_fit(GTK_PICTURE(picture), GTK_CONTENT_FIT_CONTAIN);
    if (source && g_file_test(source, G_FILE_TEST_EXISTS)) {
        gtk_picture_set_filename(GTK_PICTURE(picture), source);
    }
    return picture;
}

static GtkWidget *render_audio_player(const CnNode *node) {
    const char *source = node_prop_string(node, "source");
    if (!source) source = node_prop_string(node, "path");

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    gtk_widget_add_css_class(box, "card");

    GtkMediaStream *stream =
        (source && g_file_test(source, G_FILE_TEST_EXISTS)) ? gtk_media_file_new_for_filename(source)
                                                            : NULL;

    GtkWidget *play = gtk_button_new_from_icon_name("media-playback-start-symbolic");
    if (stream) {
        g_signal_connect_data(play, "clicked", G_CALLBACK(on_audio_toggle), stream,
                              (GClosureNotify)g_object_unref, 0);
    }
    gtk_box_append(GTK_BOX(box), play);

    GtkWidget *scrubber = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0.0, 1.0, 0.01);
    gtk_widget_set_hexpand(scrubber, TRUE);
    gtk_box_append(GTK_BOX(box), scrubber);

    return box;
}

static GtkWidget *render_node(CnUiStore *store, const char *id) {
    CnNode *node = g_hash_table_lookup(store->nodes, id);
    if (!node) return NULL;

    GtkWidget *widget = NULL;

    if (strcmp(node->type, "text") == 0) {
        const char *text = node_prop_string(node, "content");
        widget = gtk_label_new(text ? text : "");
        gtk_label_set_wrap(GTK_LABEL(widget), TRUE);
        gtk_label_set_xalign(GTK_LABEL(widget), 0.0f);
    } else if (strcmp(node->type, "button") == 0) {
        const char *title = node_prop_string(node, "title");
        widget = gtk_button_new_with_label(title ? title : "");
        const char *style = node_prop_string(node, "style");
        if (style && strcmp(style, "prominent") == 0) {
            gtk_widget_add_css_class(widget, "suggested-action");
        } else if (style && strcmp(style, "plain") == 0) {
            gtk_widget_add_css_class(widget, "flat");
        }
        const char *role = node_prop_string(node, "role");
        if (role && strcmp(role, "destructive") == 0) {
            gtk_widget_add_css_class(widget, "destructive-action");
        }
        g_signal_connect_data(widget, "clicked", G_CALLBACK(on_button_clicked), g_strdup(node->id),
                              (GClosureNotify)g_free, 0);
    } else if (strcmp(node->type, "text_field") == 0 || strcmp(node->type, "secure_field") == 0) {
        widget = strcmp(node->type, "secure_field") == 0 ? gtk_password_entry_new() : gtk_entry_new();
        const char *val = node_prop_string(node, "value");
        if (val) gtk_editable_set_text(GTK_EDITABLE(widget), val);
        const char *ph = node_prop_string(node, "placeholder");
        if (ph && GTK_IS_ENTRY(widget)) gtk_entry_set_placeholder_text(GTK_ENTRY(widget), ph);
        if (node_has_event(node, "change")) {
            g_signal_connect_data(widget, "changed", G_CALLBACK(on_entry_changed),
                                  g_strdup(node->id), (GClosureNotify)g_free, 0);
        }
        if (node_has_event(node, "submit") && GTK_IS_ENTRY(widget)) {
            g_signal_connect_data(widget, "activate", G_CALLBACK(on_entry_activate),
                                  g_strdup(node->id), (GClosureNotify)g_free, 0);
        }
    } else if (strcmp(node->type, "text_editor") == 0) {
        widget = gtk_text_view_new();
        const char *val = node_prop_string(node, "value");
        if (val) gtk_text_buffer_set_text(gtk_text_view_get_buffer(GTK_TEXT_VIEW(widget)), val, -1);
    } else if (strcmp(node->type, "toggle") == 0) {
        GtkWidget *row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
        const char *title = node_prop_string(node, "title");
        if (title) {
            GtkWidget *lbl = gtk_label_new(title);
            gtk_widget_set_hexpand(lbl, TRUE);
            gtk_label_set_xalign(GTK_LABEL(lbl), 0.0f);
            gtk_box_append(GTK_BOX(row), lbl);
        }
        GtkWidget *sw = gtk_switch_new();
        gtk_switch_set_active(GTK_SWITCH(sw), node_prop_bool(node, "value", false));
        g_signal_connect_data(sw, "notify::active", G_CALLBACK(on_switch_notify),
                              g_strdup(node->id), (GClosureNotify)g_free, 0);
        gtk_box_append(GTK_BOX(row), sw);
        widget = row;
    } else if (strcmp(node->type, "slider") == 0) {
        double lo = node_prop_number(node, "min", 0.0);
        double hi = node_prop_number(node, "max", 1.0);
        double step = node_prop_number(node, "step", 0.01);
        double val = node_prop_number(node, "value", lo);
        widget = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, lo, hi, step);
        gtk_range_set_value(GTK_RANGE(widget), val);
        g_signal_connect_data(widget, "value-changed", G_CALLBACK(on_scale_changed),
                              g_strdup(node->id), (GClosureNotify)g_free, 0);
    } else if (strcmp(node->type, "vstack") == 0 || strcmp(node->type, "hstack") == 0 ||
               strcmp(node->type, "screen") == 0 || strcmp(node->type, "form") == 0 ||
               strcmp(node->type, "theme") == 0) {
        GtkOrientation orient =
            strcmp(node->type, "hstack") == 0 ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL;
        int spacing = (int)node_prop_number(node, "spacing", 6.0);
        widget = gtk_box_new(orient, spacing);
        if (strcmp(node->type, "theme") == 0) {
            const char *scheme = node_prop_string(node, "scheme");
            AdwStyleManager *mgr = adw_style_manager_get_default();
            if (scheme && strcmp(scheme, "dark") == 0) {
                adw_style_manager_set_color_scheme(mgr, ADW_COLOR_SCHEME_FORCE_DARK);
            } else if (scheme && strcmp(scheme, "light") == 0) {
                adw_style_manager_set_color_scheme(mgr, ADW_COLOR_SCHEME_FORCE_LIGHT);
            }
        }
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (child) gtk_box_append(GTK_BOX(widget), child);
        }
    } else if (strcmp(node->type, "zstack") == 0) {
        widget = gtk_overlay_new();
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (!child) continue;
            if (i == 0) gtk_overlay_set_child(GTK_OVERLAY(widget), child);
            else gtk_overlay_add_overlay(GTK_OVERLAY(widget), child);
        }
    } else if (strcmp(node->type, "spacer") == 0) {
        widget = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
        gtk_widget_set_hexpand(widget, TRUE);
        gtk_widget_set_vexpand(widget, TRUE);
    } else if (strcmp(node->type, "divider") == 0) {
        widget = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL);
    } else if (strcmp(node->type, "scroll") == 0) {
        widget = gtk_scrolled_window_new();
        gtk_widget_set_hexpand(widget, TRUE);
        gtk_widget_set_vexpand(widget, TRUE);
        GtkWidget *inner = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (child) gtk_box_append(GTK_BOX(inner), child);
        }
        gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(widget), inner);
    } else if (strcmp(node->type, "list") == 0) {
        widget = gtk_list_box_new();
        gtk_widget_add_css_class(widget, "boxed-list");
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (child) gtk_list_box_append(GTK_LIST_BOX(widget), child);
        }
    } else if (strcmp(node->type, "section") == 0 || strcmp(node->type, "card") == 0) {
        GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 6);
        if (strcmp(node->type, "card") == 0) gtk_widget_add_css_class(box, "card");
        const char *title = node_prop_string(node, "title");
        if (title) {
            GtkWidget *hdr = gtk_label_new(title);
            gtk_widget_add_css_class(hdr, "heading");
            gtk_label_set_xalign(GTK_LABEL(hdr), 0.0f);
            gtk_box_append(GTK_BOX(box), hdr);
        }
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (child) gtk_box_append(GTK_BOX(box), child);
        }
        widget = box;
    } else if (strcmp(node->type, "split") == 0) {
        widget = render_split(store, node);
    } else if (strcmp(node->type, "inspector") == 0 || strcmp(node->type, "panes") == 0) {
        widget = render_inspector(store, node);
    } else if (strcmp(node->type, "markdown") == 0) {
        widget = render_markdown(node);
    } else if (strcmp(node->type, "code_block") == 0) {
        widget = render_code_block(node);
    } else if (strcmp(node->type, "image") == 0 || strcmp(node->type, "image_viewer") == 0) {
        widget = render_image(node);
    } else if (strcmp(node->type, "audio_player") == 0) {
        widget = render_audio_player(node);
    } else if (strcmp(node->type, "video") == 0) {
        const char *source = node_prop_string(node, "source");
        widget = gtk_video_new_for_filename(source);
    } else if (strcmp(node->type, "progress") == 0) {
        widget = gtk_progress_bar_new();
        gtk_progress_bar_set_fraction(GTK_PROGRESS_BAR(widget),
                                      node_prop_number(node, "value", 0.0));
    } else if (strcmp(node->type, "disclosure") == 0) {
        const char *title = node_prop_string(node, "title");
        widget = gtk_expander_new(title ? title : "");
        if (node->child_count > 0) {
            GtkWidget *child = render_node(store, node->children[0]);
            if (child) gtk_expander_set_child(GTK_EXPANDER(widget), child);
        }
    } else if (strcmp(node->type, "gpu_canvas") == 0) {
        widget = gtk_drawing_area_new();
        gtk_widget_set_hexpand(widget, TRUE);
        gtk_widget_set_vexpand(widget, TRUE);
    } else {
        widget = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
        for (size_t i = 0; i < node->child_count; i++) {
            GtkWidget *child = render_node(store, node->children[i]);
            if (child) gtk_box_append(GTK_BOX(widget), child);
        }
    }

    apply_modifiers(widget, node);
    return widget;
}

GtkWidget *cn_ui_store_render_root(CnUiStore *store) {
    if (!store || !store->root_id) return NULL;
    return render_node(store, store->root_id);
}

static void reply_ok(const char *id, const char *value_json) {
    char *eid = cn_json_escape_string(id ? id : "");
    char *msg = g_strdup_printf("{\"id\":%s,\"status\":\"ok\",\"value\":%s}", eid,
                                value_json ? value_json : "null");
    cn_result((const uint8_t *)msg, strlen(msg));
    g_free(msg);
    free(eid);
}

static void reply_error(const char *id, const char *reason) {
    char *eid = cn_json_escape_string(id ? id : "");
    char *ereason = cn_json_escape_string(reason ? reason : "unavailable");
    char *msg = g_strdup_printf("{\"id\":%s,\"status\":\"error\",\"reason\":%s}", eid, ereason);
    cn_result((const uint8_t *)msg, strlen(msg));
    g_free(msg);
    free(eid);
    free(ereason);
}

void cn_linux_handle_request(GtkWindow *window, const uint8_t *json, size_t size) {
    CnJsonValue *req = cn_json_parse((const char *)json, size);
    if (!req || req->type != CN_JSON_OBJECT) {
        cn_json_free(req);
        return;
    }

    const char *id = cn_json_string(cn_json_object_get(req, "id"));
    const char *kind = cn_json_string(cn_json_object_get(req, "kind"));
    if (!kind) {
        reply_error(id, "invalid_request");
        cn_json_free(req);
        return;
    }

    if (strcmp(kind, "clipboard_set") == 0) {
        const char *text = cn_json_string(cn_json_object_get(req, "text"));
        GdkClipboard *cb = window ? gtk_widget_get_clipboard(GTK_WIDGET(window)) : NULL;
        if (cb && text) {
            gdk_clipboard_set_text(cb, text);
            reply_ok(id, "true");
        } else {
            reply_error(id, "unavailable");
        }
    } else if (strcmp(kind, "open_url") == 0) {
        const char *url = cn_json_string(cn_json_object_get(req, "url"));
        if (url && window) {
            GtkUriLauncher *launcher = gtk_uri_launcher_new(url);
            gtk_uri_launcher_launch(launcher, window, NULL, NULL, NULL);
            g_object_unref(launcher);
            reply_ok(id, "true");
        } else {
            reply_error(id, "unavailable");
        }
    } else if (strcmp(kind, "device_info") == 0) {
        char *val = g_strdup_printf(
            "{\"platform\":\"linux\",\"toolkit\":\"gtk4\",\"app_id\":\"%s\",\"version\":\"%s\"}",
            CAULDRON_APP_ID, CAULDRON_APP_VERSION);
        reply_ok(id, val);
        g_free(val);
    } else {
        reply_error(id, "unsupported");
    }

    cn_json_free(req);
}

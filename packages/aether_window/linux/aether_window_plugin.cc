#include "include/aether_window/aether_window_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstring>

#define AETHER_WINDOW_PLUGIN(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), aether_window_plugin_get_type(), \
                              AetherWindowPlugin))

struct _AetherWindowPlugin {
  GObject parent_instance;
  FlPluginRegistrar* registrar;
  FlMethodChannel* channel;  // Weak pointer; messenger holds channel alive.
  GtkWindow* window;
  gulong state_handler_id;
  gulong active_handler_id;
  gulong destroy_handler_id;
  gboolean attached;
  gboolean maximized;
  gboolean minimized;
  gboolean fullscreen;
  gboolean always_on_top;
  gboolean active;
};

G_DEFINE_TYPE(AetherWindowPlugin, aether_window_plugin, g_object_get_type())

static void publish_state(AetherWindowPlugin* self) {
  if (!self->attached || !self->channel || !self->window) return;
  gint dpi = 96;
  gint scale = gtk_widget_get_scale_factor(GTK_WIDGET(self->window));
  if (scale > 0) dpi = scale * 96;

  g_autoptr(FlValue) state = fl_value_new_map();
  fl_value_set_string_take(state, "maximized",
                           fl_value_new_bool(self->maximized));
  fl_value_set_string_take(state, "minimized",
                           fl_value_new_bool(self->minimized));
  fl_value_set_string_take(state, "fullscreen",
                           fl_value_new_bool(self->fullscreen));
  fl_value_set_string_take(state, "alwaysOnTop",
                           fl_value_new_bool(self->always_on_top));
  fl_value_set_string_take(state, "active", fl_value_new_bool(self->active));
  fl_value_set_string_take(state, "maximizeHovered", fl_value_new_bool(FALSE));
  fl_value_set_string_take(state, "maximizePressed", fl_value_new_bool(FALSE));
  fl_value_set_string_take(state, "dpi", fl_value_new_int(dpi));
  fl_method_channel_invoke_method(self->channel, "stateChanged", state, nullptr,
                                  nullptr, nullptr);
}

static void disconnect_window_signals(AetherWindowPlugin* self) {
  if (!self->window) return;
  if (self->state_handler_id != 0) {
    g_signal_handler_disconnect(self->window, self->state_handler_id);
    self->state_handler_id = 0;
  }
  if (self->active_handler_id != 0) {
    g_signal_handler_disconnect(self->window, self->active_handler_id);
    self->active_handler_id = 0;
  }
  if (self->destroy_handler_id != 0) {
    g_signal_handler_disconnect(self->window, self->destroy_handler_id);
    self->destroy_handler_id = 0;
  }
}

static void detach_window(AetherWindowPlugin* self) {
  if (!self->attached && !self->window) return;
  disconnect_window_signals(self);
  self->window = nullptr;
  self->attached = FALSE;
  self->maximized = FALSE;
  self->minimized = FALSE;
  self->fullscreen = FALSE;
  self->always_on_top = FALSE;
  self->active = FALSE;
}

static gboolean on_window_state_event(GtkWidget* widget,
                                      GdkEventWindowState* event,
                                      gpointer user_data) {
  AetherWindowPlugin* self = AETHER_WINDOW_PLUGIN(user_data);
  if (!self->attached) return FALSE;
  GdkWindowState state = event->new_window_state;
  gboolean next_maximized = (state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  gboolean next_minimized = (state & GDK_WINDOW_STATE_ICONIFIED) != 0;
  gboolean next_fullscreen = (state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  // Wayland compositors may not report ABOVE; only overwrite when explicitly changed.
  gboolean next_above = (event->changed_mask & GDK_WINDOW_STATE_ABOVE) != 0
                            ? ((state & GDK_WINDOW_STATE_ABOVE) != 0)
                            : self->always_on_top;
  if (next_maximized != self->maximized || next_minimized != self->minimized ||
      next_fullscreen != self->fullscreen ||
      next_above != self->always_on_top) {
    self->maximized = next_maximized;
    self->minimized = next_minimized;
    self->fullscreen = next_fullscreen;
    self->always_on_top = next_above;
    publish_state(self);
  }
  return FALSE;
}

static void on_is_active_notify(GObject* object, GParamSpec* pspec,
                                gpointer user_data) {
  AetherWindowPlugin* self = AETHER_WINDOW_PLUGIN(user_data);
  if (!self->attached || !self->window) return;
  gboolean next_active = gtk_window_is_active(self->window) != FALSE;
  if (next_active != self->active) {
    self->active = next_active;
    publish_state(self);
  }
}

static void on_window_destroy(GtkWidget* widget, gpointer user_data) {
  AetherWindowPlugin* self = AETHER_WINDOW_PLUGIN(user_data);
  self->state_handler_id = 0;
  self->active_handler_id = 0;
  self->destroy_handler_id = 0;
  self->window = nullptr;
  self->attached = FALSE;
}

static gboolean attach_window(AetherWindowPlugin* self) {
  if (self->attached) return TRUE;
  if (!self->registrar) return FALSE;
  FlView* view = fl_plugin_registrar_get_view(self->registrar);
  if (!view) return FALSE;
  GtkWidget* toplevel = gtk_widget_get_toplevel(GTK_WIDGET(view));
  if (!GTK_IS_WINDOW(toplevel)) return FALSE;

  self->window = GTK_WINDOW(toplevel);
  GdkWindow* gdk_window = gtk_widget_get_window(toplevel);
  GdkWindowState state = gdk_window ? gdk_window_get_state(gdk_window)
                                    : static_cast<GdkWindowState>(0);
  self->maximized = (state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  self->minimized = (state & GDK_WINDOW_STATE_ICONIFIED) != 0;
  self->fullscreen = (state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  self->always_on_top = (state & GDK_WINDOW_STATE_ABOVE) != 0;
  self->active = gtk_window_is_active(self->window) != FALSE;

  self->state_handler_id =
      g_signal_connect(self->window, "window-state-event",
                       G_CALLBACK(on_window_state_event), self);
  self->active_handler_id = g_signal_connect(
      self->window, "notify::is-active", G_CALLBACK(on_is_active_notify), self);
  self->destroy_handler_id = g_signal_connect(
      self->window, "destroy", G_CALLBACK(on_window_destroy), self);
  self->attached = TRUE;
  publish_state(self);
  return TRUE;
}

static void set_fullscreen(AetherWindowPlugin* self, gboolean enabled) {
  if (!self->window) return;
  if (enabled) {
    gtk_window_fullscreen(self->window);
  } else {
    gtk_window_unfullscreen(self->window);
  }
  if (self->fullscreen != enabled) {
    self->fullscreen = enabled;
    publish_state(self);
  }
}

static void set_always_on_top(AetherWindowPlugin* self, gboolean enabled) {
  if (!self->window) return;
  gtk_window_set_keep_above(self->window, enabled);
  if (self->always_on_top != enabled) {
    self->always_on_top = enabled;
    publish_state(self);
  }
}

static void start_drag(AetherWindowPlugin* self) {
  if (!self->window) return;
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(self->window));
  if (!display) display = gdk_display_get_default();
  if (!display) return;
  GdkSeat* seat = gdk_display_get_default_seat(display);
  if (!seat) return;
  GdkDevice* pointer = gdk_seat_get_pointer(seat);
  if (!pointer) return;
  gint root_x = 0;
  gint root_y = 0;
  gdk_device_get_position(pointer, nullptr, &root_x, &root_y);
  gtk_window_begin_move_drag(self->window, 1, root_x, root_y,
                             gtk_get_current_event_time());
}

static void handle_method_call(FlMethodChannel* channel,
                               FlMethodCall* method_call, gpointer user_data) {
  AetherWindowPlugin* self = AETHER_WINDOW_PLUGIN(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "attach") == 0) {
    g_autoptr(FlValue) ok = fl_value_new_bool(attach_window(self));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(ok));
  } else if (!self->attached) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "detach") == 0) {
    detach_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setFullScreen") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      set_fullscreen(self, fl_value_get_bool(args));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "toggleFullScreen") == 0) {
    set_fullscreen(self, !self->fullscreen);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setAlwaysOnTop") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      set_always_on_top(self, fl_value_get_bool(args));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "minimize") == 0) {
    if (self->window) gtk_window_iconify(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "toggleMaximize") == 0) {
    if (self->window) {
      if (self->fullscreen) {
        set_fullscreen(self, FALSE);
      } else if (self->maximized) {
        gtk_window_unmaximize(self->window);
      } else {
        gtk_window_maximize(self->window);
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "close") == 0) {
    if (self->window) gtk_window_close(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "startDrag") == 0) {
    start_drag(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setDarkMode") == 0 ||
             std::strcmp(method, "setCornerPreference") == 0 ||
             std::strcmp(method, "setBackdrop") == 0 ||
             std::strcmp(method, "setHitRegions") == 0) {
    // Windows DWM / non-client hit-test methods are no-ops on GTK3.
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

static void aether_window_plugin_dispose(GObject* object) {
  AetherWindowPlugin* self = AETHER_WINDOW_PLUGIN(object);
  detach_window(self);
  if (self->channel) {
    g_object_remove_weak_pointer(G_OBJECT(self->channel),
                                 reinterpret_cast<gpointer*>(&self->channel));
    self->channel = nullptr;
  }
  g_clear_object(&self->registrar);
  G_OBJECT_CLASS(aether_window_plugin_parent_class)->dispose(object);
}

static void aether_window_plugin_class_init(AetherWindowPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = aether_window_plugin_dispose;
}

static void aether_window_plugin_init(AetherWindowPlugin* self) {
  self->registrar = nullptr;
  self->channel = nullptr;
  self->window = nullptr;
  self->state_handler_id = 0;
  self->active_handler_id = 0;
  self->destroy_handler_id = 0;
  self->attached = FALSE;
  self->maximized = FALSE;
  self->minimized = FALSE;
  self->fullscreen = FALSE;
  self->always_on_top = FALSE;
  self->active = FALSE;
}

void aether_window_plugin_register_with_registrar(
    FlPluginRegistrar* registrar) {
  AetherWindowPlugin* plugin = AETHER_WINDOW_PLUGIN(
      g_object_new(aether_window_plugin_get_type(), nullptr));
  plugin->registrar = FL_PLUGIN_REGISTRAR(g_object_ref(registrar));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "aether_window",
      FL_METHOD_CODEC(codec));
  plugin->channel = channel;
  g_object_add_weak_pointer(G_OBJECT(channel),
                            reinterpret_cast<gpointer*>(&plugin->channel));
  fl_method_channel_set_method_call_handler(
      channel, handle_method_call, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}

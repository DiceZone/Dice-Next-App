#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* main_window;
  FlView* main_view;
  // Set once the tray icon exists, from which the window opens again.
  gboolean close_to_tray;
  FlMethodChannel* settings_channel;
  GtkWindow* settings_window;
  int64_t settings_view_id;
  gint drag_x;
  gint drag_y;
  guint32 drag_time;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void settings_destroyed(GtkWidget*, MyApplication* self) {
  self->settings_window = nullptr;
  if (self->settings_channel) {
    g_autoptr(FlValue) id = fl_value_new_int(self->settings_view_id);
    fl_method_channel_invoke_method(self->settings_channel, "settingsClosed", id,
                                    nullptr, nullptr, nullptr);
  }
}

static void close_settings(MyApplication* self) {
  if (self->settings_window) {
    gtk_widget_destroy(GTK_WIDGET(self->settings_window));
  }
}

// Whether the desktop shows tray icons at the moment.
static bool tray_shown() {
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (!bus) return false;
  const char* watcher = "org.kde.StatusNotifierWatcher";
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, watcher, "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties",
      "Get", g_variant_new("(ss)", watcher, "IsStatusNotifierHostRegistered"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 1000, nullptr,
      nullptr);
  if (!reply) return false;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(reply, "(v)", &value);
  return g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) &&
         g_variant_get_boolean(value);
}

// The close button keeps the App and its cores running in the tray. Without a
// tray it closes the App: nothing could open the window again.
static gboolean main_window_closing(GtkWidget* window, GdkEvent*,
                                    MyApplication* self) {
  if (!self->close_to_tray || !tray_shown()) return FALSE;
  close_settings(self);
  gtk_widget_hide(window);
  return TRUE;
}

static bool configure_settings_frame(GtkWindow* window) {
  auto* widget = GTK_WIDGET(window);
  auto* screen = gtk_widget_get_screen(widget);
  auto* visual = gdk_screen_get_rgba_visual(screen);
  if (!visual || !gdk_screen_is_composited(screen)) {
    gtk_window_set_decorated(window, FALSE);
    return false;
  }

  gtk_widget_set_visual(widget, visual);
  auto* titlebar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
  gtk_widget_set_no_show_all(titlebar, TRUE);
  // A hidden titlebar still lets GTK draw the compositor shadow.
  gtk_window_set_titlebar(window, titlebar);
  gtk_widget_hide(titlebar);
  g_autoptr(GtkCssProvider) provider = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      provider, "window { background-color: transparent; background-image: none; }",
      -1, nullptr);
  gtk_style_context_add_provider(gtk_widget_get_style_context(widget),
                                 GTK_STYLE_PROVIDER(provider),
                                 GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  return true;
}

static void remember_drag_start(GtkGestureMultiPress* gesture, gint, gdouble,
                                gdouble, MyApplication* self) {
  auto* sequence = gtk_gesture_single_get_current_sequence(GTK_GESTURE_SINGLE(gesture));
  const auto* event = gtk_gesture_get_last_event(GTK_GESTURE(gesture), sequence);
  double x, y;
  if (event && gdk_event_get_root_coords(event, &x, &y)) {
    self->drag_x = static_cast<gint>(x);
    self->drag_y = static_cast<gint>(y);
    self->drag_time = gdk_event_get_time(event);
  }
}

static void settings_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* self = MY_APPLICATION(data);
  const char* name = fl_method_call_get_name(call);
  g_autoptr(FlValue) value = nullptr;
  if (g_str_equal(name, "mainViewId")) {
    close_settings(self);
    value = fl_value_new_int(fl_view_get_id(self->main_view));
  } else if (g_str_equal(name, "openSettings")) {
    if (!self->settings_window) {
      auto* window = GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(self)));
      self->settings_window = window;
      const bool transparent = configure_settings_frame(window);
      gtk_window_set_position(window, GTK_WIN_POS_CENTER);
      gtk_window_set_default_size(window, 900, 640);
      gtk_window_set_skip_taskbar_hint(window, TRUE);
      auto* args = fl_method_call_get_args(call);
      if (args && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
        gtk_window_set_title(window, fl_value_get_string(args));
      }

      auto* drag = gtk_gesture_multi_press_new(GTK_WIDGET(window));
      gtk_event_controller_set_propagation_phase(GTK_EVENT_CONTROLLER(drag), GTK_PHASE_CAPTURE);
      gtk_gesture_single_set_button(GTK_GESTURE_SINGLE(drag), GDK_BUTTON_PRIMARY);
      g_signal_connect(drag, "pressed", G_CALLBACK(remember_drag_start), self);
      g_object_set_data_full(G_OBJECT(window), "settings-drag", drag, g_object_unref);
      self->drag_time = 0;

      FlView* view = fl_view_new_for_engine(fl_view_get_engine(self->main_view));
      if (transparent) {
        const GdkRGBA clear{0.0, 0.0, 0.0, 0.0};
        fl_view_set_background_color(view, &clear);
      }
      gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
      g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb), self);
      gtk_widget_show(GTK_WIDGET(view));
      gtk_widget_realize(GTK_WIDGET(view));
      self->settings_view_id = fl_view_get_id(view);
      g_signal_connect(window, "destroy", G_CALLBACK(settings_destroyed), self);
    } else {
      gtk_window_present(self->settings_window);
    }
    value = fl_value_new_int(self->settings_view_id);
  } else if (g_str_equal(name, "closeSettings")) {
    close_settings(self);
  } else if (g_str_equal(name, "beginSettingsDrag")) {
    if (self->settings_window && self->drag_time) {
      gtk_window_begin_move_drag(self->settings_window, GDK_BUTTON_PRIMARY,
                                 self->drag_x, self->drag_y, self->drag_time);
      self->drag_time = 0;
    }
  } else if (g_str_equal(name, "setCloseToTray")) {
    auto* args = fl_method_call_get_args(call);
    self->close_to_tray = args && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL &&
                          fl_value_get_bool(args);
  } else if (g_str_equal(name, "show")) {
    if (self->main_window) gtk_window_present(self->main_window);
  } else if (g_str_equal(name, "quitApp")) {
    close_settings(self);
    g_application_quit(G_APPLICATION(self));
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, value, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // The App was started again, maybe because its window is in the tray.
  if (self->main_window) {
    gtk_window_present(self->main_window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);
  self->main_window = window;
  g_signal_connect_swapped(window, "destroy", G_CALLBACK(close_settings), self);
  g_signal_connect(window, "destroy", G_CALLBACK(gtk_widget_destroyed),
                   &self->main_window);
  g_signal_connect(window, "delete-event", G_CALLBACK(main_window_closing), self);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Dice!Next App");
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable) {
    g_autofree gchar* directory = g_path_get_dirname(executable);
    g_autofree gchar* icon = g_build_filename(
        directory, "data", "flutter_assets", "assets", "tray", "app_icon.png", nullptr);
    gtk_window_set_default_icon_from_file(icon, nullptr);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  self->main_view = view;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->settings_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "zone.dice.dicenext/linux_windows", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->settings_channel, settings_call, self, nullptr);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // Set by the launch script when it was started again: only shows the window
  // of the running App.
  if (g_getenv("DICENEXT_APP_SHOW") && !g_application_get_is_remote(application)) {
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->settings_channel);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     nullptr));
}

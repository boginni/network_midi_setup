#include "my_application.h"

#include <dlfcn.h>

#include <initializer_list>

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  // The AppIndicator in the panel, or nullptr when the desktop shows none:
  // then closing the window quits, as there would be no way back to it.
  gpointer tray;
  gboolean quitting;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// --- Tray icon -------------------------------------------------------------
//
// Closing the window hides it (out of the taskbar and Alt+Tab) and the app
// carries on sharing or receiving; the icon in the panel brings it back or
// quits. libayatana-appindicator is loaded at run time, so it isn't needed to
// build and its absence only means closing quits as before.

// Values of AppIndicatorCategory and AppIndicatorStatus.
constexpr gint kIndicatorCategoryApplicationStatus = 0;
constexpr gint kIndicatorStatusActive = 1;

typedef gpointer (*IndicatorNewFn)(const gchar*, const gchar*, gint);
typedef void (*IndicatorSetStatusFn)(gpointer, gint);
typedef void (*IndicatorSetTitleFn)(gpointer, const gchar*);
typedef void (*IndicatorSetMenuFn)(gpointer, GtkMenu*);
typedef void (*IndicatorSetTargetFn)(gpointer, GtkWidget*);

// Whether something in the session shows AppIndicators. GNOME doesn't by
// itself (Ubuntu adds an extension for it); without one the icon would never
// appear and a hidden window could not be brought back.
static gboolean tray_host_running() {
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return FALSE;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "NameHasOwner",
      g_variant_new("(s)", "org.kde.StatusNotifierWatcher"),
      G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, -1, nullptr, nullptr);
  if (reply == nullptr) return FALSE;
  gboolean has_owner = FALSE;
  g_variant_get(reply, "(b)", &has_owner);
  return has_owner;
}

static void show_window(MyApplication* self) {
  if (self->window == nullptr) return;
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_present(self->window);
}

static void tray_show_cb(GtkMenuItem* item, MyApplication* self) {
  show_window(self);
}

// Quits the way closing the window used to: Flutter asks the app first, so
// it lets go of the notes held on the other side.
static void tray_quit_cb(GtkMenuItem* item, MyApplication* self) {
  self->quitting = TRUE;
  gtk_window_close(self->window);
}

static gpointer tray_new(MyApplication* self) {
  if (!tray_host_running()) return nullptr;

  void* lib = nullptr;
  for (const char* name :
       {"libayatana-appindicator3.so.1", "libappindicator3.so.1"}) {
    lib = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
    if (lib != nullptr) break;
  }
  if (lib == nullptr) return nullptr;

  auto indicator_new =
      reinterpret_cast<IndicatorNewFn>(dlsym(lib, "app_indicator_new"));
  auto set_status = reinterpret_cast<IndicatorSetStatusFn>(
      dlsym(lib, "app_indicator_set_status"));
  auto set_title = reinterpret_cast<IndicatorSetTitleFn>(
      dlsym(lib, "app_indicator_set_title"));
  auto set_menu = reinterpret_cast<IndicatorSetMenuFn>(
      dlsym(lib, "app_indicator_set_menu"));
  auto set_target = reinterpret_cast<IndicatorSetTargetFn>(
      dlsym(lib, "app_indicator_set_secondary_activate_target"));
  if (indicator_new == nullptr || set_status == nullptr ||
      set_menu == nullptr) {
    dlclose(lib);
    return nullptr;
  }

  GtkWidget* menu = gtk_menu_new();
  GtkWidget* show_item = gtk_menu_item_new_with_label("Show Network MIDI");
  g_signal_connect(show_item, "activate", G_CALLBACK(tray_show_cb), self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), show_item);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  GtkWidget* quit_item = gtk_menu_item_new_with_label("Quit");
  g_signal_connect(quit_item, "activate", G_CALLBACK(tray_quit_cb), self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);
  gtk_widget_show_all(menu);

  gpointer tray = indicator_new(APPLICATION_ID, "network-wireless-symbolic",
                                kIndicatorCategoryApplicationStatus);
  if (set_title != nullptr) set_title(tray, "Network MIDI");
  set_menu(tray, GTK_MENU(menu));
  // A middle click on the icon shows the window too.
  if (set_target != nullptr) set_target(tray, show_item);
  set_status(tray, kIndicatorStatusActive);
  return tray;
}

// Runs before Flutter's own handler: with a tray, closing only hides.
static gboolean window_delete_cb(GtkWidget* window, GdkEvent* event,
                                 MyApplication* self) {
  if (self->tray == nullptr || self->quitting) return FALSE;
  gtk_widget_hide(window);
  return TRUE;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Opened again while running (maybe hidden in the tray): show that one.
  if (self->window != nullptr) {
    show_window(self);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  self->tray = tray_new(self);
  // Connected before the Flutter view adds its own, so it runs first.
  g_signal_connect(window, "delete-event", G_CALLBACK(window_delete_cb), self);

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Network MIDI");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Network MIDI");
  }

  gtk_window_set_default_size(window, 560, 820);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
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
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->tray);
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
  // One instance only: opening the app again from the menu brings back the
  // running one, which may be hidden in the tray.
  //
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_DEFAULT_FLAGS, nullptr));
}

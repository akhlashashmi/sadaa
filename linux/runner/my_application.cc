#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <cstring>

#include "flutter/generated_plugin_registrant.h"
#include "sada_linux_bridge.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  SadaLinuxBridge* bridge;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static gboolean on_window_delete_event(GtkWidget* widget, GdkEvent*, gpointer user_data) {
  auto* self = MY_APPLICATION(user_data);
  if (self->bridge && self->bridge->ShouldMinimizeToTray()) {
    gtk_widget_hide(widget);
    return TRUE;
  }
  return FALSE;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (self->window != nullptr) {
    if (self->bridge) {
      self->bridge->ShowMainWindow();
    } else {
      gtk_window_present(self->window);
    }
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 960, 720);
  gtk_widget_set_size_request(GTK_WIDGET(window), 420, 640);
  gtk_window_set_title(window, "Sadaa");

  g_signal_connect(window, "delete-event", G_CALLBACK(on_window_delete_event), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb), self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  self->bridge = new SadaLinuxBridge(GTK_APPLICATION(application), window, messenger);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Single-instance CLI handler allowing `sadaa --toggle` on Wayland & tiling WMs.
static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  gchar** argv = g_application_command_line_get_arguments(command_line, &argc);

  bool toggle_requested = false;
  for (gint i = 1; i < argc; ++i) {
    if (std::strcmp(argv[i], "--toggle") == 0) {
      toggle_requested = true;
      break;
    }
  }
  g_strfreev(argv);

  if (self->window == nullptr) {
    my_application_activate(application);
  }

  if (toggle_requested && self->bridge != nullptr) {
    self->bridge->ToggleCaptureFromExternal();
  } else if (self->bridge != nullptr) {
    self->bridge->ShowMainWindow();
  }
  return 0;
}

static void my_application_shutdown(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->bridge != nullptr) {
    delete self->bridge;
    self->bridge = nullptr;
  }
  self->window = nullptr;
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->window = nullptr;
  self->bridge = nullptr;
}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);
  return MY_APPLICATION(g_object_new(
      my_application_get_type(),
      "application-id", APPLICATION_ID,
      "flags", G_APPLICATION_HANDLES_COMMAND_LINE,
      nullptr));
}

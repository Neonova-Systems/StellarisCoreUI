/* astal-shim.c --- construct-time properties for Astal.Window.
 *
 * Astal.Window is a Wayland layer-shell surface. It reads its
 * `application`, `namespace`, `layer`, `anchor`, `exclusivity`, `keymode` and
 * margin properties inside its constructor, so they must be supplied to
 * g_object_new rather than set afterwards. cl-gobject-introspection does not
 * expose g_object_new_with_properties, and g_type_from_name cannot find the
 * Astal types until libastal-4 is loaded, so this file does the construction
 * and links against the library.
 *
 * Build:
 *   cc -shared -fPIC -o lisp/libastal-shim.so lisp/astal-shim.c \
 *      $(pkg-config --cflags --libs gtk4 astal-4-4.0)
 */

#include <gtk/gtk.h>
#include <astal-4.h>

GtkWindow *astal_shim_window_new(GtkApplication *application,
                                 const char *namespace_name,
                                 int layer,
                                 int anchor,
                                 int exclusivity,
                                 int keymode,
                                 int default_width,
                                 int default_height)
{
    GtkWindow *window = (GtkWindow *)g_object_new(
        ASTAL_TYPE_WINDOW,
        "application", application,
        "namespace", namespace_name ? namespace_name : "astal",
        "layer", layer,
        "anchor", anchor,
        "exclusivity", exclusivity,
        "keymode", keymode,
        "default-width", default_width,
        "default-height", default_height,
        NULL);
    /* g_object_new returns a floating reference; sink it so the window
     * survives the activate callback returning. */
    return (GtkWindow *)g_object_ref_sink(window);
}

void astal_shim_set_margins(GtkWindow *window,
                            int top, int bottom, int left, int right)
{
    g_object_set(window,
                 "margin-top", top,
                 "margin-bottom", bottom,
                 "margin-left", left,
                 "margin-right", right,
                 NULL);
}

/* Astal.Application is the layer-shell aware application base. A plain
 * GtkApplication works for the widgets but not for the layer surface. */
GtkApplication *astal_shim_application_new(const char *application_id)
{
    GtkApplication *application = (GtkApplication *)g_object_new(
        ASTAL_TYPE_APPLICATION,
        "application-id", application_id,
        "flags", G_APPLICATION_DEFAULT_FLAGS,
        NULL);
    return (GtkApplication *)g_object_ref_sink(application);
}

/* Content and lifecycle helpers, so the Lisp side never has to wrap a raw
 * GObject pointer into a GIR object. */
void astal_shim_set_child(GtkWindow *window, GtkWidget *child)
{
    gtk_window_set_child(window, child);
}

void astal_shim_window_show(GtkWindow *window)
{
    gtk_widget_set_visible(GTK_WIDGET(window), TRUE);
}

void astal_shim_application_run(GtkApplication *application)
{
    g_application_run(G_APPLICATION(application), 0, NULL);
}

void astal_shim_application_quit(GtkApplication *application)
{
    g_application_quit(G_APPLICATION(application));
}

GtkWidget *astal_shim_label_new(const char *text)
{
    return gtk_label_new(text);
}

GtkBox *astal_shim_box_new(int orientation, int spacing)
{
    return (GtkBox *)gtk_box_new(
        orientation == 1 ? GTK_ORIENTATION_VERTICAL : GTK_ORIENTATION_HORIZONTAL,
        spacing);
}

GtkDrawingArea *astal_shim_drawing_area_new(void)
{
    return (GtkDrawingArea *)gtk_drawing_area_new();
}

/* Connect a Lisp callback to the application's activate signal, so the window
 * is built after GTK has emitted startup. */
void astal_shim_connect_activate(GtkApplication *application,
                                 void *callback,
                                 void *data)
{
    g_signal_connect(application, "activate", G_CALLBACK(callback), data);
}

/* Load a stylesheet for the default display.
 *
 * This must run inside the application's activate handler: touching the GDK
 * display before g_application_run means Astal cannot create a layer surface,
 * and the window then never appears. */
int astal_shim_load_css(const char *path)
{
    GdkDisplay *display = gdk_display_get_default();
    if (!display) {
        return 0;
    }

    GtkCssProvider *provider = gtk_css_provider_new();
    gtk_css_provider_load_from_path(provider, path);

    gtk_style_context_add_provider_for_display(
        display, GTK_STYLE_PROVIDER(provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_unref(provider);
    return 1;
}

/* Run a callback when the layer surface is actually mapped.
 *
 * SBCL startup and surface mapping are slow enough that a timer started at
 * show() fires before the OSD is on screen. Start it on map instead. */
void astal_shim_on_map(GtkWindow *window, void *callback, void *data)
{
    g_signal_connect(window, "map", G_CALLBACK(callback), data);
}

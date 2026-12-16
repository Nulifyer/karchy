/* karchy-file-chooser: GTK 3 apps' own Open and Save dialogs are Files
 * (D-209).
 *
 * GTK 3 apps that build a GtkFileChooserDialog themselves (Mousepad, GIMP,
 * Geany) never ask the desktop portal: GTK_USE_PORTAL only reaches
 * GtkFileChooserNative. This module, loaded into every GTK 3 app through
 * GTK3_MODULES, takes the dialog's place the way GtkFileChooserNative's
 * portal code does (gtkfilechoosernativeportal.c), with Files answering:
 *
 * - GtkFileChooserDialog's show is replaced, so the dialog is never mapped
 *   (nothing flickers). An idle after the show (the app's own code right
 *   after gtk_widget_show and inside gtk_dialog_run has run by then) reads
 *   the chooser (action, title, filters, choices, folder, name, multiple,
 *   overwrite question, the accept button's label) and calls the shell's
 *   org.karchy.FilePicker, as karchy-files-portal does. A modal dialog
 *   holds the app's input meanwhile, as GTK's native dialog does.
 * - The answer goes back into the dialog: the chosen files through the
 *   chooser's get_files, get_current_folder and get_current_name (the
 *   dialog's GtkFileChooser vtable is wrapped), the filter and the choices
 *   through GTK's own setters, then the dialog's response with the id of
 *   the app's own accept button (or cancel), as a click on it gives:
 *   gtk_dialog_run returns it, and "response" handlers get it.
 * - Choices made with gtk_file_chooser_add_choice go to Files as choices;
 *   so do the check buttons and combo boxes of an app's extra widget, and
 *   what was chosen is set back on them. Anything else in an extra widget
 *   (a preview, a list) keeps its state.
 * - When Files can't answer (the shell isn't running, the call fails, the
 *   name's owner doesn't take the pick within ACK_SECONDS, or the dialog
 *   has no accept button to answer with), GTK's own dialog shows as
 *   before. An answer that isn't one (not JSON, no files) is a cancel.
 *   KARCHY_FILE_CHOOSER=gtk turns the module off.
 *
 * Two of GTK 3.24's private interface layouts are used (GTK 3 is frozen;
 * their sizes are checked at load, and a mismatch turns the module off):
 * GtkFileChooserIface, to answer get_files and keep the choices' list,
 * and GtkFileChooserEmbedIface, whose should_respond the dialog's own
 * response handler asks before it lets an accept response through (it
 * would stop ours, since the hidden widget has nothing selected).
 */

#include <gtk/gtk.h>
#include <json-glib/json-glib.h>
#include <string.h>
#include <unistd.h>

#define PICKER_NAME "org.karchy.FilePicker"
#define PICKER_PATH "/org/karchy/FilePicker"
#define PICKER_IFACE "org.karchy.FilePicker"
/* How long Files has to take a pick (see start_pick). */
#define ACK_SECONDS 5

/* gtk/gtkfilechooserprivate.h, GTK 3.24 */
typedef struct {
  GTypeInterface base_iface;
  gboolean (*set_current_folder) (GtkFileChooser *, GFile *, GError **);
  GFile *(*get_current_folder) (GtkFileChooser *);
  void (*set_current_name) (GtkFileChooser *, const gchar *);
  gchar *(*get_current_name) (GtkFileChooser *);
  gboolean (*select_file) (GtkFileChooser *, GFile *, GError **);
  void (*unselect_file) (GtkFileChooser *, GFile *);
  void (*select_all) (GtkFileChooser *);
  void (*unselect_all) (GtkFileChooser *);
  GSList *(*get_files) (GtkFileChooser *);
  GFile *(*get_preview_file) (GtkFileChooser *);
  gpointer (*get_file_system) (GtkFileChooser *);
  void (*add_filter) (GtkFileChooser *, GtkFileFilter *);
  void (*remove_filter) (GtkFileChooser *, GtkFileFilter *);
  GSList *(*list_filters) (GtkFileChooser *);
  gboolean (*add_shortcut_folder) (GtkFileChooser *, GFile *, GError **);
  gboolean (*remove_shortcut_folder) (GtkFileChooser *, GFile *, GError **);
  GSList *(*list_shortcut_folders) (GtkFileChooser *);
  void (*current_folder_changed) (GtkFileChooser *);
  void (*selection_changed) (GtkFileChooser *);
  void (*update_preview) (GtkFileChooser *);
  void (*file_activated) (GtkFileChooser *);
  GtkFileChooserConfirmation (*confirm_overwrite) (GtkFileChooser *);
  void (*add_choice) (GtkFileChooser *, const char *, const char *, const char **, const char **);
  void (*remove_choice) (GtkFileChooser *, const char *);
  void (*set_choice) (GtkFileChooser *, const char *, const char *);
  const char *(*get_choice) (GtkFileChooser *, const char *);
} ChooserIface;

/* gtk/gtkfilechooserembed.h, GTK 3.24 */
typedef struct {
  GTypeInterface base_iface;
  void (*get_default_size) (gpointer, gint *, gint *);
  gboolean (*should_respond) (gpointer);
  void (*initial_focus) (gpointer);
  void (*default_size_changed) (gpointer);
  void (*response_requested) (gpointer);
} EmbedIface;

static gboolean (*orig_set_current_folder) (GtkFileChooser *, GFile *, GError **);
static gboolean (*orig_select_file) (GtkFileChooser *, GFile *, GError **);
static void (*orig_show) (GtkWidget *);
static void (*orig_hide) (GtkWidget *);
static GSList *(*orig_get_files) (GtkFileChooser *);
static GFile *(*orig_get_current_folder) (GtkFileChooser *);
static gchar *(*orig_get_current_name) (GtkFileChooser *);
static void (*orig_add_choice) (GtkFileChooser *, const char *, const char *, const char **, const char **);
static void (*orig_remove_choice) (GtkFileChooser *, const char *);
static gboolean (*orig_should_respond) (gpointer);

/* The dialog whose answer is being emitted (see should_respond). */
static GtkWidget *answering = NULL;
static guint next_request = 1;

typedef struct {
  char *id;
  char *label;
  GPtrArray *options;  /* ids */
  GPtrArray *labels;
} Choice;

/* A check button or combo box of the app's extra widget, as a choice. */
typedef struct {
  char *id;
  GtkWidget *widget;
} ExtraChoice;

typedef struct {
  GtkWidget *dialog;
  guint idle;
  /* The pick Files has: its id, and the generation that tells a late
   * answer to an earlier pick apart. */
  char *request;
  guint generation;
  gboolean fell_back;
  GtkWidget *grab;
  gboolean answered;
  GSList *files;
  GPtrArray *choices;  /* Choice*, from add_choice */
  GPtrArray *extra;    /* ExtraChoice*, rebuilt for each pick */
  GPtrArray *filters;  /* GtkFileFilter*, in the order sent */
  /* Where the app pointed the dialog: a folder, or a file in it
   * (set_filename). Files opens there; otherwise where this app's last
   * pick was. */
  GFile *folder;
  GFile *selected;
  gulong destroy_handler;
  /* Waiting for Files to take the pick (its Accepted signal). */
  guint ack_timeout;
  guint ack_signal;
} State;

static void
choice_free (Choice *c)
{
  g_free (c->id);
  g_free (c->label);
  g_ptr_array_unref (c->options);
  g_ptr_array_unref (c->labels);
  g_free (c);
}

static void
extra_free (ExtraChoice *e)
{
  g_free (e->id);
  g_free (e);
}

static void
release_grab (State *s)
{
  if (s->grab)
    {
      gtk_grab_remove (s->grab);
      gtk_widget_destroy (s->grab);
      s->grab = NULL;
    }
}

static GDBusConnection *session_bus (void);

static void
stop_waiting_ack (State *s)
{
  if (s->ack_timeout)
    {
      g_source_remove (s->ack_timeout);
      s->ack_timeout = 0;
    }
  if (s->ack_signal)
    {
      g_dbus_connection_signal_unsubscribe (session_bus (), s->ack_signal);
      s->ack_signal = 0;
    }
}

static void
state_free (State *s)
{
  if (s->idle)
    g_source_remove (s->idle);
  stop_waiting_ack (s);
  release_grab (s);
  g_free (s->request);
  g_slist_free_full (s->files, g_object_unref);
  g_ptr_array_unref (s->choices);
  g_ptr_array_unref (s->extra);
  g_ptr_array_unref (s->filters);
  g_clear_object (&s->folder);
  g_clear_object (&s->selected);
  g_free (s);
}

static GDBusConnection *
session_bus (void)
{
  static GDBusConnection *bus = NULL;
  static gboolean tried = FALSE;
  if (!tried)
    {
      tried = TRUE;
      bus = g_bus_get_sync (G_BUS_TYPE_SESSION, NULL, NULL);
    }
  return bus;
}

static void cancel_pick (State *s);

static void
dialog_destroyed (GtkWidget *dialog, State *s)
{
  cancel_pick (s);
  if (s->idle)
    {
      g_source_remove (s->idle);
      s->idle = 0;
    }
}

static State *
state_of (gpointer dialog, gboolean create)
{
  State *s = g_object_get_data (G_OBJECT (dialog), "karchy-file-chooser");
  if (!s && create)
    {
      s = g_new0 (State, 1);
      s->dialog = dialog;
      s->choices = g_ptr_array_new_with_free_func ((GDestroyNotify) choice_free);
      s->extra = g_ptr_array_new_with_free_func ((GDestroyNotify) extra_free);
      s->filters = g_ptr_array_new_with_free_func (g_object_unref);
      g_object_set_data_full (G_OBJECT (dialog), "karchy-file-chooser", s, (GDestroyNotify) state_free);
      s->destroy_handler = g_signal_connect (dialog, "destroy", G_CALLBACK (dialog_destroyed), s);
    }
  return s;
}

/* The app left the pick (it destroyed the dialog): Files closes it. */
static void
cancel_pick (State *s)
{
  stop_waiting_ack (s);
  if (!s->request)
    return;
  GDBusConnection *bus = session_bus ();
  if (bus)
    g_dbus_connection_call (bus, PICKER_NAME, PICKER_PATH, PICKER_IFACE, "Close",
                            g_variant_new ("(s)", s->request), NULL,
                            G_DBUS_CALL_FLAGS_NO_AUTO_START, -1, NULL, NULL, NULL);
  g_clear_pointer (&s->request, g_free);
  s->generation++;
  release_grab (s);
}

/* ------------------------------------------------------------ responses */

/* The app's own accept button's response, as GtkFileChooserDialog finds
 * it (get_accept_action_widget), else the default button's, else any
 * button's with a positive id. 0 when there is none. */
static gint
accept_response (GtkDialog *dialog)
{
  static const gint stock[] = { GTK_RESPONSE_ACCEPT, GTK_RESPONSE_OK, GTK_RESPONSE_YES, GTK_RESPONSE_APPLY };
  for (guint i = 0; i < G_N_ELEMENTS (stock); i++)
    if (gtk_dialog_get_widget_for_response (dialog, stock[i]))
      return stock[i];

  GtkWidget *def = gtk_window_get_default_widget (GTK_WINDOW (dialog));
  if (def)
    {
      gint r = gtk_dialog_get_response_for_widget (dialog, def);
      if (r > 0)
        return r;
    }

  GList *buttons = NULL;
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkWidget *area = gtk_dialog_get_action_area (dialog);
  G_GNUC_END_IGNORE_DEPRECATIONS
  if (area)
    buttons = g_list_concat (buttons, gtk_container_get_children (GTK_CONTAINER (area)));
  GtkWidget *header = gtk_dialog_get_header_bar (dialog);
  if (header)
    buttons = g_list_concat (buttons, gtk_container_get_children (GTK_CONTAINER (header)));
  gint found = 0;
  for (GList *l = buttons; l && !found; l = l->next)
    {
      gint r = gtk_dialog_get_response_for_widget (dialog, l->data);
      if (r > 0)
        found = r;
    }
  g_list_free (buttons);
  return found;
}

static gint
cancel_response (GtkDialog *dialog)
{
  if (gtk_dialog_get_widget_for_response (dialog, GTK_RESPONSE_CANCEL))
    return GTK_RESPONSE_CANCEL;
  if (gtk_dialog_get_widget_for_response (dialog, GTK_RESPONSE_CLOSE))
    return GTK_RESPONSE_CLOSE;
  return GTK_RESPONSE_DELETE_EVENT;
}

/* The accept button's words: its label, or a stock item's ("gtk-open",
 * which apps such as Geany still use) as GTK draws it. */
static const char *
accept_label (GtkDialog *dialog, gint response)
{
  GtkWidget *button = gtk_dialog_get_widget_for_response (dialog, response);
  if (!button || !GTK_IS_BUTTON (button))
    return NULL;
  const char *label = gtk_button_get_label (GTK_BUTTON (button));
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkStockItem item;
  if (label && gtk_button_get_use_stock (GTK_BUTTON (button)) && gtk_stock_lookup (label, &item))
    return item.label;
  G_GNUC_END_IGNORE_DEPRECATIONS
  return label;
}

/* -------------------------------------------------- the app's extra widget */

/* The text a label beside a widget gives it: its mnemonic label, else the
 * label just before it in the same box, or left of it on its grid's or
 * table's row. */
static char *
label_for (GtkWidget *widget)
{
  GList *labels = gtk_widget_list_mnemonic_labels (widget);
  char *text = NULL;
  if (labels)
    text = g_strdup (gtk_label_get_text (GTK_LABEL (labels->data)));
  g_list_free (labels);
  if (text)
    return text;
  GtkWidget *parent = gtk_widget_get_parent (widget);
  /* Out of wrappers that hold just this one (an event box for a tooltip,
   * as Geany has). */
  while (parent && GTK_IS_BIN (parent) && !GTK_IS_EXPANDER (parent) && !GTK_IS_FRAME (parent)
         && !GTK_IS_BUTTON (parent) && !GTK_IS_WINDOW (parent))
    {
      widget = parent;
      parent = gtk_widget_get_parent (widget);
    }
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  gboolean rows = parent && (GTK_IS_GRID (parent) || GTK_IS_TABLE (parent));
  G_GNUC_END_IGNORE_DEPRECATIONS
  if (parent && GTK_IS_CONTAINER (parent))
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (parent));
      if (!rows)
        {
          GtkWidget *before = NULL;
          for (GList *l = children; l; l = l->next)
            {
              if (l->data == widget)
                break;
              before = l->data;
            }
          if (before && GTK_IS_LABEL (before))
            text = g_strdup (gtk_label_get_text (GTK_LABEL (before)));
        }
      else
        {
          /* In a grid or table: the label to its left on the same row. */
          gint top = 0, left = 0;
          gtk_container_child_get (GTK_CONTAINER (parent), widget, "top-attach", &top, "left-attach", &left, NULL);
          for (GList *l = children; l && !text; l = l->next)
            {
              gint t = 0, x = 0;
              if (!GTK_IS_LABEL (l->data))
                continue;
              gtk_container_child_get (GTK_CONTAINER (parent), l->data, "top-attach", &t, "left-attach", &x, NULL);
              if (t == top && x < left)
                text = g_strdup (gtk_label_get_text (GTK_LABEL (l->data)));
            }
        }
      g_list_free (children);
    }
  return text;
}

static char *
strip_label (const char *text)
{
  if (!text)
    return g_strdup ("");
  GString *out = g_string_new (NULL);
  for (const char *p = text; *p; p++)
    if (*p != '_')
      g_string_append_c (out, *p);
  char *s = g_string_free (out, FALSE);
  g_strstrip (s);
  gsize n = strlen (s);
  if (n > 0 && s[n - 1] == ':')
    s[n - 1] = '\0';
  return s;
}

/* The combo's entries as text: a GtkComboBoxText's, or the first string
 * column of another combo's list. */
static GPtrArray *
combo_entries (GtkComboBox *combo)
{
  GtkTreeModel *model = gtk_combo_box_get_model (combo);
  if (!model)
    return NULL;
  gint column = -1;
  if (GTK_IS_COMBO_BOX_TEXT (combo) || gtk_combo_box_get_has_entry (combo))
    column = gtk_combo_box_get_entry_text_column (combo);
  if (column < 0)
    for (gint c = 0; c < gtk_tree_model_get_n_columns (model) && column < 0; c++)
      if (gtk_tree_model_get_column_type (model, c) == G_TYPE_STRING)
        column = c;
  if (column < 0)
    return NULL;
  GPtrArray *out = g_ptr_array_new_with_free_func (g_free);
  GtkTreeIter iter;
  gboolean valid = gtk_tree_model_get_iter_first (model, &iter);
  while (valid)
    {
      /* A list in groups (a tree) isn't one flat list: left as it is. */
      if (gtk_tree_model_iter_has_child (model, &iter))
        {
          g_ptr_array_unref (out);
          return NULL;
        }
      gchar *text = NULL;
      gtk_tree_model_get (model, &iter, column, &text, -1);
      g_ptr_array_add (out, text ? text : g_strdup (""));
      valid = gtk_tree_model_iter_next (model, &iter);
    }
  return out;
}

static void
collect_extra (State *s, GtkWidget *widget, JsonBuilder *b)
{
  if (!gtk_widget_get_visible (widget))
    return;
  if (GTK_IS_CHECK_BUTTON (widget) && !GTK_IS_RADIO_BUTTON (widget))
    {
      char *label = strip_label (gtk_button_get_label (GTK_BUTTON (widget)));
      if (*label && gtk_widget_is_sensitive (widget))
        {
          ExtraChoice *e = g_new0 (ExtraChoice, 1);
          e->id = g_strdup_printf ("karchy-extra-%u", s->extra->len);
          e->widget = widget;
          g_ptr_array_add (s->extra, e);
          json_builder_begin_object (b);
          json_builder_set_member_name (b, "id");
          json_builder_add_string_value (b, e->id);
          json_builder_set_member_name (b, "label");
          json_builder_add_string_value (b, label);
          json_builder_set_member_name (b, "options");
          json_builder_begin_array (b);
          json_builder_end_array (b);
          json_builder_set_member_name (b, "value");
          json_builder_add_string_value (b, gtk_toggle_button_get_active (GTK_TOGGLE_BUTTON (widget)) ? "true" : "false");
          json_builder_end_object (b);
        }
      g_free (label);
      return;
    }
  if (GTK_IS_COMBO_BOX (widget) && !gtk_combo_box_get_has_entry (GTK_COMBO_BOX (widget)))
    {
      GPtrArray *entries = combo_entries (GTK_COMBO_BOX (widget));
      char *raw = label_for (widget);
      char *label = strip_label (raw);
      g_free (raw);
      if (entries && entries->len > 0 && *label && gtk_widget_is_sensitive (widget))
        {
          ExtraChoice *e = g_new0 (ExtraChoice, 1);
          e->id = g_strdup_printf ("karchy-extra-%u", s->extra->len);
          e->widget = widget;
          g_ptr_array_add (s->extra, e);
          json_builder_begin_object (b);
          json_builder_set_member_name (b, "id");
          json_builder_add_string_value (b, e->id);
          json_builder_set_member_name (b, "label");
          json_builder_add_string_value (b, label);
          json_builder_set_member_name (b, "options");
          json_builder_begin_array (b);
          for (guint i = 0; i < entries->len; i++)
            {
              char *option = g_strdup_printf ("%u", i);
              json_builder_begin_object (b);
              json_builder_set_member_name (b, "id");
              json_builder_add_string_value (b, option);
              json_builder_set_member_name (b, "label");
              json_builder_add_string_value (b, g_ptr_array_index (entries, i));
              json_builder_end_object (b);
              g_free (option);
            }
          json_builder_end_array (b);
          char *active = g_strdup_printf ("%d", MAX (0, gtk_combo_box_get_active (GTK_COMBO_BOX (widget))));
          json_builder_set_member_name (b, "value");
          json_builder_add_string_value (b, active);
          g_free (active);
          json_builder_end_object (b);
        }
      g_free (label);
      if (entries)
        g_ptr_array_unref (entries);
      return;
    }
  if (GTK_IS_CONTAINER (widget))
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (widget));
      for (GList *l = children; l; l = l->next)
        collect_extra (s, l->data, b);
      g_list_free (children);
    }
}

/* ------------------------------------------------------------ the request */

static void
add_filter_json (JsonBuilder *b, GtkFileFilter *filter)
{
  GVariant *v = g_variant_ref_sink (gtk_file_filter_to_gvariant (filter));
  const char *name = NULL;
  GVariantIter *rules = NULL;
  g_variant_get (v, "(&sa(us))", &name, &rules);
  json_builder_begin_object (b);
  json_builder_set_member_name (b, "name");
  json_builder_add_string_value (b, name ? name : "");
  json_builder_set_member_name (b, "rules");
  json_builder_begin_array (b);
  guint32 kind;
  const char *pattern;
  while (g_variant_iter_next (rules, "(u&s)", &kind, &pattern))
    {
      json_builder_begin_object (b);
      json_builder_set_member_name (b, "type");
      json_builder_add_int_value (b, kind);
      json_builder_set_member_name (b, "pattern");
      json_builder_add_string_value (b, pattern);
      json_builder_end_object (b);
    }
  json_builder_end_array (b);
  json_builder_end_object (b);
  g_variant_iter_free (rules);
  g_variant_unref (v);
}

/* A D-Bus string is UTF-8: a folder or name that isn't (a file name is
 * bytes) is sent empty, and Files opens at its usual place. What Files
 * answers comes back as URIs, which carry any bytes. */
static void
add_member_string (JsonBuilder *b, const char *name, const char *value)
{
  json_builder_set_member_name (b, name);
  json_builder_add_string_value (b, value && g_utf8_validate (value, -1, NULL) ? value : "");
}

static void
add_member_bool (JsonBuilder *b, const char *name, gboolean value)
{
  json_builder_set_member_name (b, name);
  json_builder_add_boolean_value (b, value);
}

static char *
app_id (void)
{
  GApplication *app = g_application_get_default ();
  const char *id = app ? g_application_get_application_id (app) : NULL;
  return g_strdup (id && *id ? id : (g_get_prgname () ? g_get_prgname () : ""));
}

static char *
build_request (State *s, gint accept)
{
  GtkFileChooser *chooser = GTK_FILE_CHOOSER (s->dialog);
  GtkFileChooserAction action = gtk_file_chooser_get_action (chooser);
  gboolean saving = action == GTK_FILE_CHOOSER_ACTION_SAVE;
  gboolean folder = action == GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER || action == GTK_FILE_CHOOSER_ACTION_CREATE_FOLDER;
  JsonBuilder *b = json_builder_new ();

  json_builder_begin_object (b);
  add_member_string (b, "id", s->request);
  add_member_string (b, "kind", saving ? "save" : "open");
  add_member_string (b, "title", gtk_window_get_title (GTK_WINDOW (s->dialog)));
  char *app = app_id ();
  add_member_string (b, "app", app);
  g_free (app);
  add_member_string (b, "parent", "");
  add_member_bool (b, "multiple", !saving && gtk_file_chooser_get_select_multiple (chooser));
  add_member_bool (b, "directory", folder);
  add_member_string (b, "acceptLabel", accept_label (GTK_DIALOG (s->dialog), accept));
  add_member_bool (b, "confirmOverwrite", gtk_file_chooser_get_do_overwrite_confirmation (chooser));

  /* Filters, and which is chosen. */
  g_ptr_array_set_size (s->filters, 0);
  GSList *filters = gtk_file_chooser_list_filters (chooser);
  GtkFileFilter *current = gtk_file_chooser_get_filter (chooser);
  gint index = -1;
  json_builder_set_member_name (b, "filters");
  json_builder_begin_array (b);
  for (GSList *l = filters; l; l = l->next)
    {
      if (l->data == current)
        index = s->filters->len;
      g_ptr_array_add (s->filters, g_object_ref (l->data));
      add_filter_json (b, l->data);
    }
  json_builder_end_array (b);
  g_slist_free (filters);
  json_builder_set_member_name (b, "currentFilter");
  json_builder_add_int_value (b, index);

  /* Where it opens, and the name a save starts with. */
  GFile *where = s->folder ? g_object_ref (s->folder) : s->selected ? g_file_get_parent (s->selected) : NULL;
  char *path = where ? g_file_get_path (where) : NULL;
  add_member_string (b, "currentFolder", path);
  g_free (path);
  g_clear_object (&where);
  gchar *name = saving ? orig_get_current_name (chooser) : NULL;
  if (saving && (!name || !*name) && s->selected)
    {
      g_free (name);
      name = g_file_get_basename (s->selected);
    }
  add_member_string (b, "currentName", name);
  g_free (name);
  add_member_string (b, "currentFile", "");
  json_builder_set_member_name (b, "files");
  json_builder_begin_array (b);
  json_builder_end_array (b);

  /* The app's choices, then its extra widget's. */
  g_ptr_array_set_size (s->extra, 0);
  json_builder_set_member_name (b, "choices");
  json_builder_begin_array (b);
  for (guint i = 0; i < s->choices->len; i++)
    {
      Choice *c = g_ptr_array_index (s->choices, i);
      const char *value = gtk_file_chooser_get_choice (chooser, c->id);
      json_builder_begin_object (b);
      add_member_string (b, "id", c->id);
      add_member_string (b, "label", c->label);
      json_builder_set_member_name (b, "options");
      json_builder_begin_array (b);
      for (guint o = 0; o < c->options->len; o++)
        {
          json_builder_begin_object (b);
          add_member_string (b, "id", g_ptr_array_index (c->options, o));
          add_member_string (b, "label", g_ptr_array_index (c->labels, o));
          json_builder_end_object (b);
        }
      json_builder_end_array (b);
      add_member_string (b, "value", value ? value : (c->options->len ? "" : "false"));
      json_builder_end_object (b);
    }
  /* GTK 3 draws add_choice's choices as the extra widget: an extra widget
   * of the app's own is there only when it added none. */
  GtkWidget *extra = s->choices->len == 0 ? gtk_file_chooser_get_extra_widget (chooser) : NULL;
  if (extra)
    collect_extra (s, extra, b);
  json_builder_end_array (b);
  json_builder_end_object (b);

  JsonGenerator *gen = json_generator_new ();
  JsonNode *root = json_builder_get_root (b);
  json_generator_set_root (gen, root);
  char *text = json_generator_to_data (gen, NULL);
  json_node_unref (root);
  g_object_unref (gen);
  g_object_unref (b);
  return text;
}

/* ------------------------------------------------------------ the answer */

static void respond (State *s, gint response);

/* A member or element when it is a string; NULL otherwise. */
static const char *
string_of (JsonNode *node)
{
  return node && JSON_NODE_HOLDS_VALUE (node) && json_node_get_value_type (node) == G_TYPE_STRING
    ? json_node_get_string (node) : NULL;
}

static JsonArray *
array_of (JsonNode *node)
{
  return node && JSON_NODE_HOLDS_ARRAY (node) ? json_node_get_array (node) : NULL;
}

/* Files' answer into the dialog. FALSE when it isn't one: not an object,
 * or no files, or a file that isn't a URI. The pick is then canceled, never
 * accepted with nothing in it. */
static gboolean
apply_answer (State *s, const char *text)
{
  JsonParser *parser = json_parser_new ();
  if (!text || !json_parser_load_from_data (parser, text, -1, NULL)
      || !JSON_NODE_HOLDS_OBJECT (json_parser_get_root (parser)))
    {
      g_object_unref (parser);
      return FALSE;
    }
  JsonObject *o = json_node_get_object (json_parser_get_root (parser));
  GtkFileChooser *chooser = GTK_FILE_CHOOSER (s->dialog);

  JsonArray *uris = array_of (json_object_get_member (o, "uris"));
  guint count = uris ? json_array_get_length (uris) : 0;
  for (guint i = 0; i < count; i++)
    {
      const char *uri = string_of (json_array_get_element (uris, i));
      char *scheme = uri ? g_uri_parse_scheme (uri) : NULL;
      gboolean is_uri = scheme != NULL;
      g_free (scheme);
      if (!is_uri)
        count = 0;
    }
  if (count == 0)
    {
      g_object_unref (parser);
      return FALSE;
    }
  g_slist_free_full (s->files, g_object_unref);
  s->files = NULL;
  for (guint i = 0; i < count; i++)
    s->files = g_slist_append (s->files, g_file_new_for_uri (string_of (json_array_get_element (uris, i))));
  s->answered = TRUE;

  JsonArray *choices = array_of (json_object_get_member (o, "choices"));
  for (guint i = 0; choices && i < json_array_get_length (choices); i++)
    {
      JsonArray *pair = array_of (json_array_get_element (choices, i));
      if (!pair || json_array_get_length (pair) != 2)
        continue;
      const char *id = string_of (json_array_get_element (pair, 0));
      const char *value = string_of (json_array_get_element (pair, 1));
      if (!id || !value)
        continue;
      gboolean extra = FALSE;
      for (guint e = 0; e < s->extra->len; e++)
        {
          ExtraChoice *x = g_ptr_array_index (s->extra, e);
          if (g_strcmp0 (x->id, id) != 0)
            continue;
          extra = TRUE;
          if (GTK_IS_TOGGLE_BUTTON (x->widget))
            gtk_toggle_button_set_active (GTK_TOGGLE_BUTTON (x->widget), g_strcmp0 (value, "true") == 0);
          else if (GTK_IS_COMBO_BOX (x->widget))
            gtk_combo_box_set_active (GTK_COMBO_BOX (x->widget), (gint) g_ascii_strtoll (value, NULL, 10));
        }
      if (!extra)
        gtk_file_chooser_set_choice (chooser, id, value);
    }

  JsonNode *filter = json_object_get_member (o, "currentFilter");
  if (filter && JSON_NODE_HOLDS_VALUE (filter) && json_node_get_value_type (filter) == G_TYPE_INT64)
    {
      gint64 index = json_node_get_int (filter);
      if (index >= 0 && index < s->filters->len)
        gtk_file_chooser_set_filter (chooser, g_ptr_array_index (s->filters, index));
    }
  g_object_unref (parser);
  return TRUE;
}

typedef struct {
  GWeakRef dialog;
  guint generation;
} Call;

static void
fall_back (State *s)
{
  /* GTK's own dialog, as without the module; reset when it is hidden. */
  g_clear_pointer (&s->request, g_free);
  release_grab (s);
  s->fell_back = TRUE;
  gtk_widget_show (s->dialog);
}

static void
picked (GObject *source, GAsyncResult *res, gpointer data)
{
  Call *call = data;
  GtkWidget *dialog = g_weak_ref_get (&call->dialog);
  GError *error = NULL;
  GVariant *reply = g_dbus_connection_call_finish (G_DBUS_CONNECTION (source), res, &error);
  State *s = dialog ? state_of (dialog, FALSE) : NULL;

  if (s && s->request && s->generation == call->generation)
    {
      g_clear_pointer (&s->request, g_free);
      stop_waiting_ack (s);
      release_grab (s);
      if (!reply)
        {
          /* Files isn't there, or went away during the pick: GTK's own
           * dialog, so the app never waits on an answer that won't come. */
          fall_back (s);
        }
      else
        {
          guint32 response = 2;
          const char *text = NULL;
          g_variant_get (reply, "(u&s)", &response, &text);
          if (response == 0 && apply_answer (s, text))
            respond (s, accept_response (GTK_DIALOG (dialog)));
          else
            respond (s, cancel_response (GTK_DIALOG (dialog)));
        }
    }

  if (reply)
    g_variant_unref (reply);
  g_clear_error (&error);
  if (dialog)
    g_object_unref (dialog);
  g_weak_ref_clear (&call->dialog);
  g_free (call);
}

static void
respond (State *s, gint response)
{
  GtkWidget *dialog = g_object_ref (s->dialog);
  answering = dialog;
  gtk_dialog_response (GTK_DIALOG (dialog), response);
  answering = NULL;
  g_object_unref (dialog);
}

static void
accepted (GDBusConnection *bus, const char *sender, const char *path, const char *iface, const char *signal,
          GVariant *params, gpointer data)
{
  State *s = data;
  const char *id = NULL;
  if (s->request && g_variant_is_of_type (params, G_VARIANT_TYPE ("(s)")))
    {
      g_variant_get (params, "(&s)", &id);
      if (g_strcmp0 (id, s->request) == 0)
        stop_waiting_ack (s);
    }
}

static gboolean
not_accepted (gpointer data)
{
  State *s = data;
  s->ack_timeout = 0;
  cancel_pick (s);
  fall_back (s);
  return G_SOURCE_REMOVE;
}

static gboolean
start_pick (gpointer data)
{
  GtkWidget *dialog = data;
  State *s = state_of (dialog, TRUE);
  s->idle = 0;
  GDBusConnection *bus = session_bus ();
  gint accept = accept_response (GTK_DIALOG (dialog));
  /* No bus, or no button to answer with: GTK's own dialog. */
  if (!bus || accept == 0)
    {
      fall_back (s);
      return G_SOURCE_REMOVE;
    }

  s->generation++;
  g_free (s->request);
  s->request = g_strdup_printf ("gtk3-%d-%u", (int) getpid (), next_request++);
  g_slist_free_full (s->files, g_object_unref);
  s->files = NULL;
  s->answered = FALSE;
  char *request = build_request (s, accept);

  if (gtk_window_get_modal (GTK_WINDOW (dialog)))
    {
      s->grab = gtk_invisible_new_for_screen (gtk_widget_get_screen (dialog));
      gtk_grab_add (s->grab);
    }

  /* Files says Accepted when it has the pick; then the person has all the
   * time they want. A shell that holds the name but doesn't take the pick
   * within ACK_SECONDS gets it taken back, and GTK's dialog shows. */
  stop_waiting_ack (s);
  s->ack_signal = g_dbus_connection_signal_subscribe (bus, PICKER_NAME, PICKER_IFACE, "Accepted", PICKER_PATH,
                                                      s->request, G_DBUS_SIGNAL_FLAGS_NONE, accepted, s, NULL);
  s->ack_timeout = g_timeout_add_seconds (ACK_SECONDS, not_accepted, s);

  Call *call = g_new0 (Call, 1);
  g_weak_ref_init (&call->dialog, dialog);
  call->generation = s->generation;
  g_dbus_connection_call (bus, PICKER_NAME, PICKER_PATH, PICKER_IFACE, "Pick",
                          g_variant_new ("(s)", request), G_VARIANT_TYPE ("(us)"),
                          G_DBUS_CALL_FLAGS_NO_AUTO_START, G_MAXINT, NULL, picked, call);
  g_free (request);
  return G_SOURCE_REMOVE;
}

/* ------------------------------------------------------------ the vfuncs */

static void
karchy_show (GtkWidget *widget)
{
  State *s = state_of (widget, TRUE);
  if (s->fell_back || gtk_widget_get_visible (widget))
    {
      orig_show (widget);
      return;
    }
  /* Realized but never mapped: gtk_window_present goes on to the
   * dialog's GdkWindow (startup notification) after showing it, and
   * realizing creates that window without putting anything on screen. */
  gtk_widget_realize (widget);
  /* Asked already, or about to be: present() again does nothing more. */
  if (s->request || s->idle)
    return;
  s->idle = g_idle_add_full (G_PRIORITY_DEFAULT_IDLE, start_pick, g_object_ref (widget), g_object_unref);
}

static void
karchy_hide (GtkWidget *widget)
{
  State *s = state_of (widget, FALSE);
  orig_hide (widget);
  if (s)
    s->fell_back = FALSE;
}

static GSList *
karchy_get_files (GtkFileChooser *chooser)
{
  State *s = state_of (chooser, FALSE);
  if (s && s->answered)
    return g_slist_copy_deep (s->files, (GCopyFunc) g_object_ref, NULL);
  return orig_get_files (chooser);
}

static GFile *
karchy_get_current_folder (GtkFileChooser *chooser)
{
  State *s = state_of (chooser, FALSE);
  if (s && s->answered && s->files)
    {
      GFile *first = s->files->data;
      if (gtk_file_chooser_get_action (chooser) == GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER)
        return g_object_ref (first);
      GFile *parent = g_file_get_parent (first);
      if (parent)
        return parent;
    }
  return orig_get_current_folder (chooser);
}

static gchar *
karchy_get_current_name (GtkFileChooser *chooser)
{
  State *s = state_of (chooser, FALSE);
  if (s && s->answered && s->files)
    return g_file_get_basename (s->files->data);
  return orig_get_current_name (chooser);
}

static void
karchy_add_choice (GtkFileChooser *chooser, const char *id, const char *label,
                   const char **options, const char **option_labels)
{
  State *s = state_of (chooser, TRUE);
  Choice *c = g_new0 (Choice, 1);
  c->id = g_strdup (id);
  c->label = g_strdup (label);
  c->options = g_ptr_array_new_with_free_func (g_free);
  c->labels = g_ptr_array_new_with_free_func (g_free);
  for (int i = 0; options && options[i]; i++)
    {
      g_ptr_array_add (c->options, g_strdup (options[i]));
      g_ptr_array_add (c->labels, g_strdup (option_labels && option_labels[i] ? option_labels[i] : options[i]));
    }
  g_ptr_array_add (s->choices, c);
  orig_add_choice (chooser, id, label, options, option_labels);
}

static void
karchy_remove_choice (GtkFileChooser *chooser, const char *id)
{
  State *s = state_of (chooser, FALSE);
  for (guint i = 0; s && i < s->choices->len; i++)
    if (g_strcmp0 (((Choice *) g_ptr_array_index (s->choices, i))->id, id) == 0)
      {
        g_ptr_array_remove_index (s->choices, i);
        break;
      }
  orig_remove_choice (chooser, id);
}

/* The dialog's own response handler lets an accept response through only
 * when its (hidden, empty) file list agrees; while Files' answer is
 * emitted, it does. */
static gboolean
karchy_should_respond (gpointer embed)
{
  if (answering && gtk_widget_get_toplevel (GTK_WIDGET (embed)) == answering)
    {
      /* Once: what the app runs from its response handler is its own. */
      answering = NULL;
      return TRUE;
    }
  return orig_should_respond (embed);
}

static gboolean
karchy_set_current_folder (GtkFileChooser *chooser, GFile *file, GError **error)
{
  State *s = state_of (chooser, TRUE);
  g_set_object (&s->folder, file);
  g_clear_object (&s->selected);
  return orig_set_current_folder (chooser, file, error);
}

static gboolean
karchy_select_file (GtkFileChooser *chooser, GFile *file, GError **error)
{
  State *s = state_of (chooser, TRUE);
  g_set_object (&s->selected, file);
  g_clear_object (&s->folder);
  return orig_select_file (chooser, file, error);
}

/* ------------------------------------------------------------ loading */

static gboolean
excluded (void)
{
  const char *off = g_getenv ("KARCHY_FILE_CHOOSER");
  if (off && g_strcmp0 (off, "gtk") == 0)
    return TRUE;
  /* GTK's portal backend draws GTK's dialog for the portal itself. */
  const char *name = g_get_prgname ();
  return name && (g_str_has_prefix (name, "xdg-desktop-portal") || g_strcmp0 (name, "karchy-files-portal") == 0);
}

G_MODULE_EXPORT void gtk_module_init (gint *argc, gchar ***argv);

G_MODULE_EXPORT void
gtk_module_init (gint *argc, gchar ***argv)
{
  static gboolean done = FALSE;
  if (done || excluded ())
    return;
  done = TRUE;

  GtkWidgetClass *dialog_class = g_type_class_ref (GTK_TYPE_FILE_CHOOSER_DIALOG);
  g_type_class_ref (GTK_TYPE_FILE_CHOOSER_WIDGET);
  GType embed_type = g_type_from_name ("GtkFileChooserEmbed");

  /* The two private layouts are GTK 3.22's to 3.24's (choices came in
   * 3.22; 3.24 is GTK 3's last series). An interface's vtable size can't
   * be asked of GObject, so the version is checked, and every slot this
   * replaces must be filled. */
  ChooserIface *chooser = g_type_interface_peek (dialog_class, GTK_TYPE_FILE_CHOOSER);
  EmbedIface *embed = embed_type ? g_type_interface_peek (g_type_class_peek (GTK_TYPE_FILE_CHOOSER_WIDGET), embed_type) : NULL;
  if (gtk_get_major_version () != 3 || gtk_get_minor_version () < 22 || gtk_get_minor_version () > 24
      || !chooser || !embed || !embed->should_respond || !chooser->set_current_folder || !chooser->select_file
      || !chooser->get_files || !chooser->get_current_folder || !chooser->get_current_name
      || !chooser->add_choice || !chooser->remove_choice || !chooser->get_choice)
    {
      g_message ("karchy-file-chooser: GTK %u.%u.%u isn't one this module knows; GTK's own dialog stays",
                 gtk_get_major_version (), gtk_get_minor_version (), gtk_get_micro_version ());
      return;
    }

  orig_show = dialog_class->show;
  orig_hide = dialog_class->hide;
  dialog_class->show = karchy_show;
  dialog_class->hide = karchy_hide;

  orig_set_current_folder = chooser->set_current_folder;
  orig_select_file = chooser->select_file;
  chooser->set_current_folder = karchy_set_current_folder;
  chooser->select_file = karchy_select_file;
  orig_get_files = chooser->get_files;
  orig_get_current_folder = chooser->get_current_folder;
  orig_get_current_name = chooser->get_current_name;
  orig_add_choice = chooser->add_choice;
  orig_remove_choice = chooser->remove_choice;
  chooser->get_files = karchy_get_files;
  chooser->get_current_folder = karchy_get_current_folder;
  chooser->get_current_name = karchy_get_current_name;
  chooser->add_choice = karchy_add_choice;
  chooser->remove_choice = karchy_remove_choice;

  orig_should_respond = embed->should_respond;
  embed->should_respond = karchy_should_respond;
}

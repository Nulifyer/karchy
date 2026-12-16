/* karchy-message-dialog: GTK 3 apps' message dialogs are the shell's card
 * (D-245).
 *
 * "Do you want to save the changes?" from VS Code and every other Electron
 * app, Mousepad, Geany: a GtkMessageDialog. This module, loaded into every
 * GTK 3 app through GTK3_MODULES beside karchy-file-chooser, hands each one
 * to the shell's prompt service (shell/plugins/prompts), which asks the same
 * question in the shell's card:
 *
 * - GtkMessageDialog's show is replaced, so the dialog is never mapped.
 *   An idle after the show (the app's code right after gtk_widget_show and
 *   inside gtk_dialog_run has run by then) reads the dialog: its title, the
 *   text and secondary text, the buttons in the order GTK lays them out
 *   (labels, response ids, which is the default, which is destructive) and
 *   the check buttons an app put in the message area (Electron's "Don't ask
 *   again"). The request goes to $XDG_RUNTIME_DIR/karchy-prompt.sock as one
 *   line of JSON. A modal dialog holds the app's input meanwhile.
 * - The answer comes back on the same connection: the check buttons are set
 *   as they were left, then the dialog's response is the chosen button's id,
 *   or GTK_RESPONSE_DELETE_EVENT for Escape or the window's close, as GTK's
 *   own dialog gives for those, and for an answer that names no button of
 *   the dialog. gtk_dialog_run returns it, and "response"
 *   handlers get it.
 * - A dialog with anything else in it (an entry, a list, an expander, a
 *   button without words) is GTK's, as before. So is every dialog when the
 *   shell isn't there or goes away during the question: the app never waits
 *   on an answer that won't come. The app destroying the dialog (as
 *   Electron does to take a question back) closes the connection, and the
 *   shell's card with it. gtk_widget_hide does nothing to a dialog GTK never
 *   showed, as with karchy-file-chooser: an app that hides one instead gets
 *   the answer when it comes.
 *   KARCHY_MESSAGE_DIALOG=gtk turns the module off for one app.
 *
 * Only GTK's public API: no private layouts.
 */

#include <gio/gunixsocketaddress.h>
#include <gtk/gtk.h>
#include <json-glib/json-glib.h>
#include <string.h>

static void (*orig_show) (GtkWidget *);
static void (*orig_hide) (GtkWidget *);

typedef struct {
  GtkWidget *dialog;
  guint idle;
  /* The question the shell has, and the generation that tells its answer
   * from an earlier question's. */
  GSocketConnection *connection;
  GDataInputStream *input;
  GCancellable *cancellable;
  guint generation;
  gboolean fell_back;
  GtkWidget *grab;
  GPtrArray *buttons;  /* GtkWidget*, in the order sent */
  GPtrArray *checks;   /* GtkWidget*, in the order sent */
} State;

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

/* Ends the question on the shell's side: closing the connection closes the
 * card. */
static void
end_question (State *s)
{
  if (s->cancellable)
    {
      g_cancellable_cancel (s->cancellable);
      g_clear_object (&s->cancellable);
    }
  g_clear_object (&s->input);
  if (s->connection)
    {
      g_io_stream_close (G_IO_STREAM (s->connection), NULL, NULL);
      g_clear_object (&s->connection);
    }
  s->generation++;
  release_grab (s);
}

static void
state_free (State *s)
{
  if (s->idle)
    g_source_remove (s->idle);
  end_question (s);
  g_ptr_array_unref (s->buttons);
  g_ptr_array_unref (s->checks);
  g_free (s);
}

static void
dialog_destroyed (GtkWidget *dialog, State *s)
{
  end_question (s);
  if (s->idle)
    {
      g_source_remove (s->idle);
      s->idle = 0;
    }
}

static State *
state_of (gpointer dialog, gboolean create)
{
  State *s = g_object_get_data (G_OBJECT (dialog), "karchy-message-dialog");
  if (!s && create)
    {
      s = g_new0 (State, 1);
      s->dialog = dialog;
      s->buttons = g_ptr_array_new ();
      s->checks = g_ptr_array_new ();
      g_object_set_data_full (G_OBJECT (dialog), "karchy-message-dialog", s, (GDestroyNotify) state_free);
      g_signal_connect (dialog, "destroy", G_CALLBACK (dialog_destroyed), s);
    }
  return s;
}

static void
fall_back (State *s)
{
  /* GTK's own dialog, as without the module; reset when it is hidden. */
  end_question (s);
  s->fell_back = TRUE;
  gtk_widget_show (s->dialog);
}

/* ------------------------------------------------------------ reading */

/* A label's words without its mnemonic underscores ("Do_n't Save" is
 * "Don't Save", "__" is "_"), and the mnemonic key, lowercased. */
static char *
plain_label (const char *text, gboolean use_underline, char **mnemonic)
{
  GString *out = g_string_new (NULL);
  *mnemonic = NULL;
  for (const char *p = text ? text : ""; *p; p = g_utf8_next_char (p))
    {
      if (use_underline && *p == '_')
        {
          if (p[1] == '_')
            {
              g_string_append_c (out, '_');
              p++;
              continue;
            }
          if (p[1] && !*mnemonic)
            {
              gunichar c = g_unichar_tolower (g_utf8_get_char (p + 1));
              char buf[8] = { 0 };
              g_unichar_to_utf8 (c, buf);
              *mnemonic = g_strdup (buf);
            }
          continue;
        }
      g_string_append_unichar (out, g_utf8_get_char (p));
    }
  char *s = g_string_free (out, FALSE);
  return g_strstrip (s);
}

/* What a button says: its label, or a stock item's ("gtk-ok"), as GTK
 * draws it. NULL when it shows no words. */
static char *
button_label (GtkButton *button, char **mnemonic)
{
  const char *label = gtk_button_get_label (button);
  gboolean underline = gtk_button_get_use_underline (button);
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkStockItem item;
  if (label && gtk_button_get_use_stock (button) && gtk_stock_lookup (label, &item))
    {
      label = item.label;
      underline = TRUE;
    }
  G_GNUC_END_IGNORE_DEPRECATIONS
  if (!label || !*label)
    {
      /* A button an app filled itself: the label inside it, if that is all
       * it shows. */
      GtkWidget *child = gtk_bin_get_child (GTK_BIN (button));
      if (child && GTK_IS_LABEL (child))
        {
          label = gtk_label_get_label (GTK_LABEL (child));
          underline = gtk_label_get_use_underline (GTK_LABEL (child));
        }
    }
  if (!label || !*label)
    return NULL;
  char *text = plain_label (label, underline, mnemonic);
  if (!*text)
    {
      g_free (text);
      g_clear_pointer (mnemonic, g_free);
      return NULL;
    }
  return text;
}

/* The dialog's text as words: markup taken out. */
static char *
plain_text (const char *text, gboolean markup)
{
  if (!text)
    return g_strdup ("");
  if (!markup)
    return g_strdup (text);
  char *out = NULL;
  if (pango_parse_markup (text, -1, 0, NULL, &out, NULL, NULL))
    return out;
  return g_strdup (text);
}

typedef struct {
  State *s;
  GtkWidget *primary;
  GtkWidget *secondary;
  GtkWidget *action_area;
  gboolean unknown;
} Walk;

/* Everything the dialog shows besides its own two labels, its image and its
 * buttons must be a check button the shell can draw; anything else leaves
 * the dialog to GTK. */
static void
walk (GtkWidget *widget, Walk *w)
{
  if (w->unknown || !gtk_widget_get_visible (widget))
    return;
  if (widget == w->action_area)
    return;
  if (widget == w->primary || widget == w->secondary)
    return;
  if (GTK_IS_IMAGE (widget))
    return;
  if (GTK_IS_CHECK_BUTTON (widget) && !GTK_IS_RADIO_BUTTON (widget))
    {
      char *mnemonic = NULL;
      char *label = button_label (GTK_BUTTON (widget), &mnemonic);
      g_free (mnemonic);
      if (!label)
        w->unknown = TRUE;
      else
        g_ptr_array_add (w->s->checks, widget);
      g_free (label);
      return;
    }
  if (GTK_IS_BOX (widget))
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (widget));
      for (GList *l = children; l; l = l->next)
        walk (l->data, w);
      g_list_free (children);
      return;
    }
  w->unknown = TRUE;
}

static void
add_member_string (JsonBuilder *b, const char *name, const char *value)
{
  json_builder_set_member_name (b, name);
  json_builder_add_string_value (b, value ? value : "");
}

static void
add_member_bool (JsonBuilder *b, const char *name, gboolean value)
{
  json_builder_set_member_name (b, name);
  json_builder_add_boolean_value (b, value);
}

static const char *
message_type (GtkMessageType type)
{
  switch (type)
    {
    case GTK_MESSAGE_INFO: return "info";
    case GTK_MESSAGE_WARNING: return "warning";
    case GTK_MESSAGE_QUESTION: return "question";
    case GTK_MESSAGE_ERROR: return "error";
    default: return "other";
    }
}

static char *
app_name (void)
{
  const char *name = g_get_application_name ();
  if (name && *name)
    return g_strdup (name);
  return g_strdup (g_get_prgname () ? g_get_prgname () : "");
}

/* The request, or NULL when the shell can't ask this dialog's question. */
static char *
build_request (State *s)
{
  GtkMessageDialog *dialog = GTK_MESSAGE_DIALOG (s->dialog);
  g_ptr_array_set_size (s->buttons, 0);
  g_ptr_array_set_size (s->checks, 0);

  /* The buttons, where GTK puts them: the action area, or the header bar
   * of a dialog that uses one. */
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkWidget *area = gtk_dialog_get_action_area (GTK_DIALOG (dialog));
  G_GNUC_END_IGNORE_DEPRECATIONS
  GList *buttons = area ? gtk_container_get_children (GTK_CONTAINER (area)) : NULL;
  GtkWidget *header = gtk_dialog_get_header_bar (GTK_DIALOG (dialog));
  if (header && gtk_widget_get_visible (header))
    buttons = g_list_concat (buttons, gtk_container_get_children (GTK_CONTAINER (header)));

  /* What the message area holds. GTK's two labels are its first two
   * children (gtkmessagedialog.ui). */
  GtkWidget *message_area = gtk_message_dialog_get_message_area (dialog);
  GList *labels = gtk_container_get_children (GTK_CONTAINER (message_area));
  Walk w = { s, NULL, NULL, area, FALSE };
  if (labels && GTK_IS_LABEL (labels->data))
    w.primary = labels->data;
  if (labels && labels->next && GTK_IS_LABEL (labels->next->data))
    w.secondary = labels->next->data;
  g_list_free (labels);
  walk (gtk_dialog_get_content_area (GTK_DIALOG (dialog)), &w);

  JsonBuilder *b = json_builder_new ();
  json_builder_begin_object (b);
  add_member_string (b, "kind", "message");
  char *app = app_name ();
  add_member_string (b, "app", app);
  g_free (app);
  add_member_string (b, "title", gtk_window_get_title (GTK_WINDOW (dialog)));
  GtkMessageType type = GTK_MESSAGE_OTHER;
  g_object_get (dialog, "message-type", &type, NULL);
  add_member_string (b, "type", message_type (type));

  char *text = NULL, *secondary = NULL;
  gboolean text_markup = FALSE, secondary_markup = FALSE;
  g_object_get (dialog, "text", &text, "use-markup", &text_markup,
                "secondary-text", &secondary, "secondary-use-markup", &secondary_markup, NULL);
  char *plain = plain_text (text, text_markup);
  add_member_string (b, "text", plain);
  g_free (plain);
  plain = plain_text (secondary, secondary_markup);
  add_member_string (b, "detail", plain);
  g_free (plain);
  g_free (text);
  g_free (secondary);

  GtkWidget *def = gtk_window_get_default_widget (GTK_WINDOW (dialog));
  json_builder_set_member_name (b, "buttons");
  json_builder_begin_array (b);
  for (GList *l = buttons; l && !w.unknown; l = l->next)
    {
      GtkWidget *button = l->data;
      if (!gtk_widget_get_visible (button))
        continue;
      gint response = GTK_IS_BUTTON (button) ? gtk_dialog_get_response_for_widget (GTK_DIALOG (dialog), button) : GTK_RESPONSE_NONE;
      if (response == GTK_RESPONSE_NONE)
        {
          /* Not one of the dialog's answers (a header bar's title, a
           * button the app wires itself): GTK's dialog shows it. */
          if (l->data != NULL && GTK_IS_BUTTON (button))
            w.unknown = TRUE;
          continue;
        }
      char *mnemonic = NULL;
      char *label = button_label (GTK_BUTTON (button), &mnemonic);
      if (!label)
        {
          w.unknown = TRUE;
          break;
        }
      GtkStyleContext *style = gtk_widget_get_style_context (button);
      char *id = g_strdup_printf ("%u", s->buttons->len);
      json_builder_begin_object (b);
      add_member_string (b, "id", id);
      add_member_string (b, "label", label);
      add_member_string (b, "mnemonic", mnemonic);
      add_member_bool (b, "default", button == def || gtk_style_context_has_class (style, "suggested-action"));
      add_member_bool (b, "destructive", gtk_style_context_has_class (style, "destructive-action"));
      add_member_bool (b, "sensitive", gtk_widget_is_sensitive (button));
      json_builder_end_object (b);
      g_ptr_array_add (s->buttons, button);
      g_free (id);
      g_free (label);
      g_free (mnemonic);
    }
  json_builder_end_array (b);
  g_list_free (buttons);

  json_builder_set_member_name (b, "checks");
  json_builder_begin_array (b);
  for (guint i = 0; i < s->checks->len; i++)
    {
      GtkWidget *check = g_ptr_array_index (s->checks, i);
      char *mnemonic = NULL;
      char *label = button_label (GTK_BUTTON (check), &mnemonic);
      char *id = g_strdup_printf ("%u", i);
      json_builder_begin_object (b);
      add_member_string (b, "id", id);
      add_member_string (b, "label", label);
      add_member_bool (b, "checked", gtk_toggle_button_get_active (GTK_TOGGLE_BUTTON (check)));
      add_member_bool (b, "sensitive", gtk_widget_is_sensitive (check));
      json_builder_end_object (b);
      g_free (id);
      g_free (label);
      g_free (mnemonic);
    }
  json_builder_end_array (b);
  json_builder_end_object (b);

  char *request = NULL;
  if (!w.unknown && s->buttons->len > 0)
    {
      JsonGenerator *gen = json_generator_new ();
      JsonNode *root = json_builder_get_root (b);
      json_generator_set_root (gen, root);
      request = json_generator_to_data (gen, NULL);
      json_node_unref (root);
      g_object_unref (gen);
    }
  g_object_unref (b);
  return request;
}

/* ------------------------------------------------------------ the answer */

typedef struct {
  GWeakRef dialog;
  guint generation;
  char *request;
} Call;

static void
call_free (Call *call)
{
  g_weak_ref_clear (&call->dialog);
  g_free (call->request);
  g_free (call);
}

/* The dialog this call is for, while the question it asked is still the
 * one asked; NULL (and the call freed) otherwise. */
static State *
current (Call *call, GtkWidget **dialog)
{
  *dialog = g_weak_ref_get (&call->dialog);
  State *s = *dialog ? state_of (*dialog, FALSE) : NULL;
  if (s && s->generation == call->generation)
    return s;
  if (*dialog)
    g_object_unref (*dialog);
  *dialog = NULL;
  call_free (call);
  return NULL;
}

/* A member of the answer when it is of `type`; NULL otherwise. */
static JsonNode *
value_member (JsonObject *o, const char *name, GType type)
{
  JsonNode *node = o ? json_object_get_member (o, name) : NULL;
  return node && JSON_NODE_HOLDS_VALUE (node) && json_node_get_value_type (node) == type ? node : NULL;
}

/* The button an answer names: digits only, one of the dialog's buttons.
 * -1 for anything else, which is taken as the dialog dismissed: a reply
 * that doesn't parse never picks a button. */
static gint
button_index (const char *button, guint count)
{
  if (!button || !*button || strlen (button) > 9)
    return -1;
  for (const char *c = button; *c; c++)
    if (!g_ascii_isdigit (*c))
      return -1;
  guint64 index = g_ascii_strtoull (button, NULL, 10);
  return index < count ? (gint) index : -1;
}

static void
answer (State *s, const char *line)
{
  JsonParser *parser = json_parser_new ();
  gint response = GTK_RESPONSE_DELETE_EVENT;
  if (line && json_parser_load_from_data (parser, line, -1, NULL)
      && JSON_NODE_HOLDS_OBJECT (json_parser_get_root (parser)))
    {
      JsonObject *o = json_node_get_object (json_parser_get_root (parser));
      JsonNode *checks_node = json_object_get_member (o, "checks");
      JsonObject *checks = checks_node && JSON_NODE_HOLDS_OBJECT (checks_node) ? json_node_get_object (checks_node) : NULL;
      for (guint i = 0; checks && i < s->checks->len; i++)
        {
          char *id = g_strdup_printf ("%u", i);
          JsonNode *checked = value_member (checks, id, G_TYPE_BOOLEAN);
          if (checked)
            gtk_toggle_button_set_active (g_ptr_array_index (s->checks, i), json_node_get_boolean (checked));
          g_free (id);
        }
      JsonNode *button = value_member (o, "button", G_TYPE_STRING);
      gint index = button_index (button ? json_node_get_string (button) : NULL, s->buttons->len);
      if (index >= 0)
        response = gtk_dialog_get_response_for_widget (GTK_DIALOG (s->dialog), g_ptr_array_index (s->buttons, index));
    }
  g_object_unref (parser);

  end_question (s);
  GtkWidget *dialog = g_object_ref (s->dialog);
  gtk_dialog_response (GTK_DIALOG (dialog), response);
  g_object_unref (dialog);
}

static void
read_answer (GObject *source, GAsyncResult *res, gpointer data)
{
  Call *call = data;
  GError *error = NULL;
  gsize length = 0;
  char *line = g_data_input_stream_read_line_finish_utf8 (G_DATA_INPUT_STREAM (source), res, &length, &error);
  GtkWidget *dialog = NULL;
  State *s = current (call, &dialog);
  if (s)
    {
      /* No answer (the shell went away, or never had one): GTK's own
       * dialog asks instead. */
      if (!line)
        fall_back (s);
      else
        answer (s, line);
      call_free (call);
      g_object_unref (dialog);
    }
  g_free (line);
  g_clear_error (&error);
}

static void
wrote_request (GObject *source, GAsyncResult *res, gpointer data)
{
  Call *call = data;
  GError *error = NULL;
  gboolean ok = g_output_stream_write_all_finish (G_OUTPUT_STREAM (source), res, NULL, &error);
  GtkWidget *dialog = NULL;
  State *s = current (call, &dialog);
  if (s)
    {
      if (!ok)
        {
          fall_back (s);
          call_free (call);
        }
      else
        g_data_input_stream_read_line_async (s->input, G_PRIORITY_DEFAULT, s->cancellable, read_answer, call);
      g_object_unref (dialog);
    }
  g_clear_error (&error);
}

static void
connected (GObject *source, GAsyncResult *res, gpointer data)
{
  Call *call = data;
  GError *error = NULL;
  GSocketConnection *connection = g_socket_client_connect_finish (G_SOCKET_CLIENT (source), res, &error);
  GtkWidget *dialog = NULL;
  State *s = current (call, &dialog);
  if (s)
    {
      if (!connection)
        {
          fall_back (s);
          call_free (call);
        }
      else
        {
          s->connection = g_object_ref (connection);
          s->input = g_data_input_stream_new (g_io_stream_get_input_stream (G_IO_STREAM (connection)));
          GOutputStream *out = g_io_stream_get_output_stream (G_IO_STREAM (connection));
          g_output_stream_write_all_async (out, call->request, strlen (call->request), G_PRIORITY_DEFAULT,
                                           s->cancellable, wrote_request, call);
        }
      g_object_unref (dialog);
    }
  g_clear_object (&connection);
  g_clear_error (&error);
}

static char *
socket_path (void)
{
  return g_build_filename (g_get_user_runtime_dir (), "karchy-prompt.sock", NULL);
}

static gboolean
start_question (gpointer data)
{
  GtkWidget *dialog = data;
  State *s = state_of (dialog, TRUE);
  s->idle = 0;

  char *path = socket_path ();
  char *request = g_file_test (path, G_FILE_TEST_EXISTS) ? build_request (s) : NULL;
  if (!request)
    {
      g_free (path);
      fall_back (s);
      return G_SOURCE_REMOVE;
    }

  end_question (s);
  s->cancellable = g_cancellable_new ();
  if (gtk_window_get_modal (GTK_WINDOW (dialog)))
    {
      s->grab = gtk_invisible_new_for_screen (gtk_widget_get_screen (dialog));
      gtk_grab_add (s->grab);
    }

  Call *call = g_new0 (Call, 1);
  g_weak_ref_init (&call->dialog, dialog);
  call->generation = s->generation;
  call->request = g_strconcat (request, "\n", NULL);
  g_free (request);

  GSocketClient *client = g_socket_client_new ();
  GSocketAddress *address = g_unix_socket_address_new (path);
  g_socket_client_connect_async (client, G_SOCKET_CONNECTABLE (address), s->cancellable, connected, call);
  g_object_unref (address);
  g_object_unref (client);
  g_free (path);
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
   * dialog's GdkWindow after showing it. */
  gtk_widget_realize (widget);
  if (s->connection || s->cancellable || s->idle)
    return;
  s->idle = g_idle_add_full (G_PRIORITY_DEFAULT_IDLE, start_question, g_object_ref (widget), g_object_unref);
}

static void
karchy_hide (GtkWidget *widget)
{
  /* Reached only for GTK's own dialog (a fallback that showed): the next
   * show asks the shell again. */
  State *s = state_of (widget, FALSE);
  orig_hide (widget);
  if (s)
    s->fell_back = FALSE;
}

/* ------------------------------------------------------------ loading */

G_MODULE_EXPORT void gtk_module_init (gint *argc, gchar ***argv);

G_MODULE_EXPORT void
gtk_module_init (gint *argc, gchar ***argv)
{
  static gboolean done = FALSE;
  const char *off = g_getenv ("KARCHY_MESSAGE_DIALOG");
  if (done || (off && g_strcmp0 (off, "gtk") == 0))
    return;
  done = TRUE;

  GtkWidgetClass *dialog_class = g_type_class_ref (GTK_TYPE_MESSAGE_DIALOG);
  orig_show = dialog_class->show;
  orig_hide = dialog_class->hide;
  dialog_class->show = karchy_show;
  dialog_class->hide = karchy_hide;
}

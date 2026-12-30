/* nixos-verbose.c - native Plymouth boot-splash plugin
 *
 * A dedicated C implementation of the NixOS verbose boot theme:
 * black screen, NixOS watermark/logo, full-screen real boot log rows,
 * determinate progress bar with sweep fallback, FileVault-style password
 * dialog and centred message strip.
 *
 * The plugin keeps the existing journal feeder protocol:
 *   @L<style><text>  log line
 *   @T<centiseconds> clock
 *   @P<permille>     real boot progress
 * so boot.nix/systemd wiring stays unchanged while the script interpreter
 * and generated theme.script are no longer used at runtime.
 */

#include "config.h"

#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>
#include <values.h>

#include "ply-boot-splash-plugin.h"
#include "ply-buffer.h"
#include "ply-event-loop.h"
#include "ply-image.h"
#include "ply-key-file.h"
#include "ply-label.h"
#include "ply-list.h"
#include "ply-logger.h"
#include "ply-pixel-buffer.h"
#include "ply-pixel-display.h"
#include "ply-text-display.h"
#include "ply-trigger.h"
#include "ply-utils.h"

#include <linux/kd.h>

#define NIX_MAX_ROWS 64
#define NIX_QUEUE_SIZE 48
#define NIX_BUFLETS_MAX 21
#define NIX_FRAMES_PER_SECOND 50
/* Keep the indeterminate sweep + scrolling logs on screen before a real
 * journal milestone switches the bar to determinate fill.  Fast boots can
 * deliver the first milestone together with the first log window, and the
 * display may still be coming up; without this dwell the sweep screen is
 * effectively invisible on real hardware. */
#define NIX_SWEEP_HOLD_SECONDS 1.5

typedef enum
{
        NIX_DISPLAY_NORMAL,
        NIX_DISPLAY_QUESTION_ENTRY,
        NIX_DISPLAY_PASSWORD_ENTRY
} nix_disply_state_t;

typedef struct
{
        ply_pixel_buffer_t *buf;
        int                w;
        int                h;
} nix_text_line_t;

struct _ply_boot_splash_plugin
{
        ply_event_loop_t          *loop;
        ply_boot_splash_mode_t     mode;
        ply_pixel_display_t       *display;
        char                      *image_dir;
        char                      *font;
        int                        boot_mode;
        nix_disply_state_t         state;

        int                        layout_w;
        int                        layout_h;
        double                     scale;
        int                        font_pt;
        double                     char_w;
        int                        line_h;
        int                        top;
        int                        left;
        int                        rows;
        int                        glyph_h;
        int                        cursor_dy;

        ply_pixel_buffer_t        *wm_buf;
        ply_pixel_buffer_t        *logo_buf;
        ply_pixel_buffer_t        *pw_logo_buf;
        ply_pixel_buffer_t        *track_buf;
        ply_pixel_buffer_t        *fill_base;
        ply_pixel_buffer_t        *fill_view;
        ply_pixel_buffer_t        *entry_buf;
        ply_pixel_buffer_t        *bullet_buf;
        ply_pixel_buffer_t        *cursor_buf;
        int                        wm_size;
        int                        wm_x;
        int                        wm_y;
        int                        logo_size;
        int                        logo_x;
        int                        logo_y;
        int                        pw_size;
        int                        pw_x;
        int                        pw_y;
        int                        bar_w;
        int                        bar_h;
        int                        bar_x;
        int                        bar_y;
        int                        chuk_w;
        int                        bar_span;
        int                        bar_travel;
        int                        bar_fade;
        int                        fill_w;
        int                        entry_w;
        int                        entry_h;
        int                        entry_x;
        int                        entry_y;
        int                        bul_size;
        int                        bul_gap;
        int                        bul_pitch;
        int                        bul_y;
        int                        bul_show;

        int                        password_shown;
        int                        bar_visible;
        int                        logs_visible;
        int                        real_mode;

        int                        progress_mode;
        double                     progress_target;
        double                     progress;
        double                     last_progress_time;
        int                        progress_hold_armed;
        double                     progress_hold_until;

        int                        clock_got;
        double                     clock_base;
        int                        clock_frame;
        int                        frame;
        double                     last_tick_t;
        double                     log_credit;
        int                        cursor_shown;

        char                      *queue[NIX_QUEUE_SIZE];
        int                        q_head;
        int                        q_len;
        nix_text_line_t            log_rows[NIX_MAX_ROWS];
        int                        row_count;

        nix_text_line_t            message;
        int                        message_visible;

        ply_label_t               *text_label;
        int                        is_animating;
        int                        dirty;
};

ply_boot_splash_plugin_interface_t *ply_boot_splash_plugin_get_interface (void);
static void on_timeout (ply_boot_splash_plugin_t *plugin);
static void detach_from_event_loop (ply_boot_splash_plugin_t *plugin);

static int
nix_digit (char c)
{
        if (c >= '0' && c <= '9')
                return c - '0';
        return -1;
}

static int
nix_parse_uint (const char *text, int start)
{
        int v = 0;
        int i = start;
        int n = (int) strlen (text);

        while (i < n) {
                int d = nix_digit (text[i]);
                if (d < 0)
                        break;
                v = v * 10 + d;
                if (v > 1000000)
                        return 1000000;
                i++;
        }
        return v;
}

static bool
nix_starts (const char *text, const char *prefix)
{
        if (text == NULL || prefix == NULL)
                return false;

        int n = (int) strlen (prefix);
        for (int i = 0; i < n; i++)
                if (text[i] == '\0' || text[i] != prefix[i])
                        return false;
        return true;
}

static void
nix_free_text_line (nix_text_line_t *line)
{
        if (line->buf != NULL) {
                ply_pixel_buffer_free (line->buf);
                line->buf = NULL;
        }
        line->w = 0;
        line->h = 0;
}

static void
nix_free_rows (ply_boot_splash_plugin_t *plugin)
{
        for (int i = 0; i < plugin->row_count && i < NIX_MAX_ROWS; i++)
                nix_free_text_line (&plugin->log_rows[i]);
        plugin->row_count = 0;
}

static void
nix_free_queue (ply_boot_splash_plugin_t *plugin)
{
        for (int i = 0; i < NIX_QUEUE_SIZE; i++) {
                free (plugin->queue[i]);
                plugin->queue[i] = NULL;
        }
        plugin->q_head = 0;
        plugin->q_len = 0;
}

static ply_pixel_buffer_t *
nix_load_buffer (ply_boot_splash_plugin_t *plugin,
                 const char               *name,
                 int                       width,
                 int                       height)
{
        char *path = NULL;
        ply_image_t *image;
        ply_pixel_buffer_t *buffer;
        ply_pixel_buffer_t *resized;

        if (plugin->image_dir == NULL || plugin->image_dir[0] == '\0')
                return NULL;

        asprintf (&path, "%s/%s", plugin->image_dir, name);
        image = ply_image_new (path);
        free (path);

        if (!ply_image_load (image)) {
                ply_image_free (image);
                return NULL;
        }

        buffer = ply_image_convert_to_pixel_buffer (image);

        if (width > 0 && height > 0) {
                resized = ply_pixel_buffer_resize (buffer, width, height);
                ply_pixel_buffer_free (buffer);
                return resized;
        }
        return buffer;
}

static bool
nix_render_text (ply_boot_splash_plugin_t *plugin,
                 const char               *text,
                 double                    red,
                 double                    green,
                 double                    blue,
                 double                    alpha,
                 ply_label_alignment_t     alignment,
                 nix_text_line_t          *out)
{
        ply_label_t *label = plugin->text_label;
        int w, h;

        out->buf = NULL;
        out->w = 0;
        out->h = 0;

        if (label == NULL || text == NULL || text[0] == '\0')
                return false;

        ply_label_set_text (label, text);
        ply_label_set_font (label, plugin->font);
        ply_label_set_alignment (label, alignment);
        ply_label_set_color (label, red, green, blue, alpha);
        if (!ply_label_show (label, NULL, 0, 0))
                return false;

        w = (int) ply_label_get_width (label);
        h = (int) ply_label_get_height (label);
        if (w <= 0 || h <= 0)
                return false;

        out->buf = ply_pixel_buffer_new (w, h);
        out->w = w;
        out->h = h;
        ply_label_draw_area (label, out->buf, 0, 0, w, h);
        return true;
}

static bool
nix_render_simple_text (ply_boot_splash_plugin_t *plugin,
                        const char               *text,
                        double                    red,
                        double                    green,
                        double                    blue,
                        ply_label_alignment_t     alignment,
                        nix_text_line_t          *out)
{
        return nix_render_text (plugin, text, red, green, blue, 1.0, alignment, out);
}

static void
nix_setup_layout (ply_boot_splash_plugin_t *plugin,
                  ply_pixel_display_t      *display)
{
        int w, h;
        int font_pt;
        int probe_w, probe_h;
        int row_count;

        if (display == NULL)
                return;
        w = (int) ply_pixel_display_get_width (display);
        h = (int) ply_pixel_display_get_height (display);
        if (w <= 0 || h <= 0)
                return;
        if (plugin->layout_w == w && plugin->layout_h == h && plugin->wm_buf != NULL)
                return;

        if (plugin->text_label == NULL)
                plugin->text_label = ply_label_new ();
        else
                ply_label_hide (plugin->text_label);

        nix_free_rows (plugin);
        nix_free_text_line (&plugin->message);
        plugin->message_visible = 0;

        if (plugin->wm_buf) { ply_pixel_buffer_free (plugin->wm_buf); plugin->wm_buf = NULL; }
        if (plugin->logo_buf) { ply_pixel_buffer_free (plugin->logo_buf); plugin->logo_buf = NULL; }
        if (plugin->pw_logo_buf) { ply_pixel_buffer_free (plugin->pw_logo_buf); plugin->pw_logo_buf = NULL; }
        if (plugin->pw_logo_buf) { ply_pixel_buffer_free (plugin->pw_logo_buf); plugin->pw_logo_buf = NULL; }
        if (plugin->track_buf) { ply_pixel_buffer_free (plugin->track_buf); plugin->track_buf = NULL; }
        if (plugin->fill_base) { ply_pixel_buffer_free (plugin->fill_base); plugin->fill_base = NULL; }
        if (plugin->fill_view) { ply_pixel_buffer_free (plugin->fill_view); plugin->fill_view = NULL; }
        if (plugin->entry_buf) { ply_pixel_buffer_free (plugin->entry_buf); plugin->entry_buf = NULL; }
        if (plugin->bullet_buf) { ply_pixel_buffer_free (plugin->bullet_buf); plugin->bullet_buf = NULL; }
        if (plugin->cursor_buf) { ply_pixel_buffer_free (plugin->cursor_buf); plugin->cursor_buf = NULL; }
        plugin->fill_w = -1;

        plugin->layout_w = w;
        plugin->layout_h = h;
        plugin->display = display;
        plugin->scale = MIN ((double) w / 1920.0, (double) h / 1080.0);
        font_pt = (int) (24.0 * plugin->scale + 0.5);
        if (font_pt < 8)
                font_pt = 8;
        plugin->font_pt = font_pt;
        free (plugin->font);
        plugin->font = NULL;
        asprintf (&plugin->font, "Terminus (TTF) %d", font_pt);

        ply_label_set_text (plugin->text_label, "0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000");
        ply_label_set_font (plugin->text_label, plugin->font);
        ply_label_set_alignment (plugin->text_label, PLY_LABEL_ALIGN_LEFT);
        ply_label_set_color (plugin->text_label, 0, 0, 0, 0);
        ply_label_show (plugin->text_label, NULL, 0, 0);
        probe_w = (int) ply_label_get_width (plugin->text_label);
        plugin->char_w = (double) probe_w / 100.0;

        ply_label_set_text (plugin->text_label, "Ag");
        ply_label_show (plugin->text_label, NULL, 0, 0);
        probe_h = (int) ply_label_get_height (plugin->text_label);
        plugin->glyph_h = probe_h;

        plugin->line_h = (int) (font_pt * 4.0 / 3.0 + 0.5);
        if (plugin->line_h < 1)
                plugin->line_h = 1;
        plugin->top = (int) (20.0 * plugin->scale);
        plugin->left = (int) (28.0 * plugin->scale);
        plugin->rows = (int) ((h - plugin->top - (int) (64.0 * plugin->scale)) / plugin->line_h);
        if (plugin->rows < 1)
                plugin->rows = 1;
        if (plugin->rows > NIX_MAX_ROWS)
                plugin->rows = NIX_MAX_ROWS;
        plugin->cursor_dy = (int) (plugin->glyph_h * 0.13 + 0.5);

        plugin->bar_w = (int) (520.0 * plugin->scale + 0.5);
        plugin->bar_h = (int) (5.0 * plugin->scale + 0.5);
        if (plugin->bar_h < 3)
                plugin->bar_h = 3;
        plugin->bar_x = (w - plugin->bar_w) / 2;
        plugin->bar_y = h - (int) (38.0 * plugin->scale) - plugin->bar_h;
        plugin->chuk_w = (int) (plugin->bar_w * 0.22 + 0.5);
        if (plugin->chuk_w < 12)
                plugin->chuk_w = 12;
        if (plugin->chuk_w > plugin->bar_w)
                plugin->chuk_w = plugin->bar_w;
        plugin->bar_span = plugin->bar_w - plugin->chuk_w;
        if (plugin->bar_span < 1)
                plugin->bar_span = 1;
        plugin->bar_travel = 96;
        plugin->bar_fade = 8;

        plugin->wm_size = (int) (880.0 * plugin->scale + 0.5);
        plugin->wm_x = (w - plugin->wm_size) / 2;
        plugin->wm_y = (int) ((double) h * 0.5 - plugin->wm_size / 2.0);
        plugin->logo_size = (int) (270.0 * plugin->scale + 0.5);
        plugin->logo_x = (w - plugin->logo_size) / 2;
        plugin->logo_y = (int) ((double) h * 0.46 - plugin->logo_size / 2.0);
        plugin->pw_size = (int) (240.0 * plugin->scale + 0.5);
        plugin->pw_x = (w - plugin->pw_size) / 2;
        plugin->pw_y = (int) ((double) h * 0.42 - plugin->pw_size / 2.0);

        plugin->entry_w = (int) (440.0 * plugin->scale + 0.5);
        plugin->entry_h = (int) (52.0 * plugin->scale + 0.5);
        if (plugin->entry_h < 30)
                plugin->entry_h = 30;
        plugin->entry_x = (w - plugin->entry_w) / 2;
        plugin->entry_y = plugin->pw_y + plugin->pw_size + (int) (64.0 * plugin->scale);
        plugin->bul_size = (int) (10.0 * plugin->scale + 0.5);
        if (plugin->bul_size < 6)
                plugin->bul_size = 6;
        plugin->bul_gap = (int) (4.0 * plugin->scale + 0.5);
        if (plugin->bul_gap < 2)
                plugin->bul_gap = 2;
        plugin->bul_pitch = plugin->bul_size + plugin->bul_gap;
        plugin->bul_y = plugin->entry_y + (plugin->entry_h - plugin->bul_size) / 2;

        plugin->wm_buf = nix_load_buffer (plugin, "watermark.png", plugin->wm_size, plugin->wm_size);
        plugin->logo_buf = nix_load_buffer (plugin, "logo.png", plugin->logo_size, plugin->logo_size);
        plugin->pw_logo_buf = nix_load_buffer (plugin, "logo.png", plugin->pw_size, plugin->pw_size);
        plugin->track_buf = nix_load_buffer (plugin, "bar-track.png", plugin->bar_w, plugin->bar_h);
        plugin->fill_base = nix_load_buffer (plugin, "bar-fill.png", 0, 0);
        plugin->entry_buf = nix_load_buffer (plugin, "entry.png", plugin->entry_w, plugin->entry_h);
        plugin->bullet_buf = nix_load_buffer (plugin, "bullet.png", plugin->bul_size, plugin->bul_size);

        plugin->cursor_buf = nix_load_buffer (
                plugin, "cursor.png",
                MAX (1, (int) (plugin->char_w * 0.56 + 0.5)),
                MAX (1, (int) (plugin->glyph_h * 0.80 + 0.5)));

        plugin->cursor_shown = -1;
        plugin->dirty = 1;
}

static double
nix_theme_time (ply_boot_splash_plugin_t *plugin)
{
        if (plugin->clock_got) {
                double d = (plugin->frame - plugin->clock_frame) * 0.02;
                if (d < 0.0)
                        d = 0.0;
                return plugin->clock_base + d;
        }
        return plugin->frame * 0.02;
}

static double
nix_monotonic_time (void)
{
        struct timespec ts;

        if (clock_gettime (CLOCK_MONOTONIC, &ts) != 0)
                return 0.0;
        return (double) ts.tv_sec + (double) ts.tv_nsec / 1000000000.0;
}

static void
nix_begin_progress (ply_boot_splash_plugin_t *plugin)
{
        double target;

        if (plugin->progress_mode == 1)
                return;
        target = plugin->progress_target;
        if (target < 0.0)
                target = 0.0;
        if (target > 1000.0)
                target = 1000.0;
        plugin->progress_mode = 1;
        plugin->progress = target;
        plugin->last_progress_time = nix_theme_time (plugin);
        plugin->fill_w = -1;
        plugin->dirty = 1;
}

static void
nix_ensure_fill_view (ply_boot_splash_plugin_t *plugin,
                      int                       width)
{
        if (width <= 0) {
                if (plugin->fill_view) {
                        ply_pixel_buffer_free (plugin->fill_view);
                        plugin->fill_view = NULL;
                }
                plugin->fill_w = 0;
                return;
        }
        if (width == plugin->fill_w)
                return;
        if (plugin->fill_view) {
                ply_pixel_buffer_free (plugin->fill_view);
                plugin->fill_view = NULL;
        }
        if (plugin->fill_base != NULL) {
                plugin->fill_view = ply_pixel_buffer_resize (plugin->fill_base, width, plugin->bar_h);
                plugin->fill_w = width;
        }
}

static void
nix_draw_buffer (ply_pixel_buffer_t *canvas,
                 ply_pixel_buffer_t *source,
                 int                 x,
                 int                 y,
                 ply_rectangle_t    *clip_area,
                 double              opacity)
{
        if (source != NULL && opacity > 0.011)
                ply_pixel_buffer_fill_with_buffer_at_opacity_with_clip (canvas, source,
                                                                        x, y, clip_area, opacity);
}

static void
nix_draw_image (ply_boot_splash_plugin_t *plugin,
                ply_pixel_buffer_t       *canvas,
                ply_pixel_buffer_t       *image,
                int                       x,
                int                       y,
                ply_rectangle_t          *clip_area)
{
        nix_draw_buffer (canvas, image, x, y, clip_area, 1.0);
}

static void
nix_draw_centered_message (ply_boot_splash_plugin_t *plugin,
                           ply_pixel_buffer_t       *pixel_buffer,
                           ply_rectangle_t          *clip_area)
{
        int my, pad;
        ply_rectangle_t bg;

        if (!plugin->message_visible || plugin->message.buf == NULL)
                return;

        my = plugin->bar_y - plugin->message.h - (int) (18.0 * plugin->scale);
        if (plugin->password_shown)
                my = plugin->entry_y + plugin->entry_h + (int) (22.0 * plugin->scale);
        pad = (int) (10.0 * plugin->scale + 0.5);
        if (pad < 4)
                pad = 4;

        bg.x = 0;
        bg.y = my - pad;
        bg.width = plugin->layout_w;
        bg.height = plugin->message.h + pad * 2;
        ply_pixel_buffer_fill_with_hex_color (pixel_buffer, &bg, 0x000000);

        nix_draw_image (plugin, pixel_buffer, plugin->message.buf,
                        (plugin->layout_w - plugin->message.w) / 2, my, clip_area);
}

static void
nix_on_draw (void                *user_data,
             ply_pixel_buffer_t  *pixel_buffer,
             int                  x,
             int                  y,
             int                  width,
             int                  height,
             ply_pixel_display_t *display)
{
        ply_boot_splash_plugin_t *plugin = (ply_boot_splash_plugin_t *) user_data;
        ply_rectangle_t clip_area;
        int tick;

        if (plugin == NULL)
                return;
        nix_setup_layout (plugin, display);

        clip_area.x = x;
        clip_area.y = y;
        clip_area.width = width;
        clip_area.height = height;
        tick = (int) (nix_theme_time (plugin) * 50.0);

        ply_pixel_buffer_fill_with_hex_color (pixel_buffer, &clip_area, 0x000000);

        if (plugin->boot_mode) {
                if (!plugin->password_shown)
                        nix_draw_image (plugin, pixel_buffer, plugin->wm_buf,
                                        plugin->wm_x, plugin->wm_y, &clip_area);
        } else {
                nix_draw_image (plugin, pixel_buffer, plugin->logo_buf,
                                plugin->logo_x, plugin->logo_y, &clip_area);
        }

        if (plugin->boot_mode && plugin->logs_visible && !plugin->password_shown) {
                for (int i = 0; i < plugin->row_count && i < plugin->rows; i++) {
                        nix_text_line_t *line = &plugin->log_rows[i];
                        nix_draw_image (plugin, pixel_buffer, line->buf,
                                        plugin->left, plugin->top + i * plugin->line_h, &clip_area);
                }

                if (plugin->row_count > 0) {
                        nix_text_line_t *last = &plugin->log_rows[plugin->row_count - 1];
                        int cx = plugin->left + last->w + 1;
                        int cy = plugin->top + (plugin->row_count - 1) * plugin->line_h + plugin->cursor_dy;
                        if (plugin->cursor_shown)
                                nix_draw_buffer (pixel_buffer, plugin->cursor_buf, cx, cy, &clip_area, 0.9);
                }
        }

        if (plugin->bar_visible && !plugin->password_shown) {
                nix_draw_image (plugin, pixel_buffer, plugin->track_buf,
                                plugin->bar_x, plugin->bar_y, &clip_area);

                if (plugin->progress_mode == 1) {
                        int fill_w = (int) (plugin->bar_w * plugin->progress / 1000.0 + 0.5);
                        if (fill_w > plugin->bar_w)
                                fill_w = plugin->bar_w;
                        nix_ensure_fill_view (plugin, fill_w);
                        if (fill_w > 0)
                                nix_draw_image (plugin, pixel_buffer, plugin->fill_view,
                                                plugin->bar_x, plugin->bar_y, &clip_area);
                } else {
                        int phase = tick % plugin->bar_travel;
                        int offset = (int) ((double) plugin->bar_span * phase / plugin->bar_travel);
                        double op = 1.0;
                        nix_ensure_fill_view (plugin, plugin->chuk_w);
                        if (plugin->fill_view != NULL) {
                                if (phase < plugin->bar_fade)
                                        op = (double) phase / plugin->bar_fade;
                                else if (phase >= plugin->bar_travel - plugin->bar_fade)
                                        op = (double) (plugin->bar_travel - 1 - phase) / plugin->bar_fade;
                                if (op < 0.0) op = 0.0;
                                if (op > 1.0) op = 1.0;
                                nix_draw_buffer (pixel_buffer, plugin->fill_view,
                                                 plugin->bar_x + offset, plugin->bar_y, &clip_area, op);
                        }
                }
        }

        if (plugin->password_shown) {
                int bullets = plugin->bul_show;
                int run_width, start_x;

                nix_draw_image (plugin, pixel_buffer, plugin->pw_logo_buf,
                                plugin->pw_x, plugin->pw_y, &clip_area);
                nix_draw_image (plugin, pixel_buffer, plugin->entry_buf,
                                plugin->entry_x, plugin->entry_y, &clip_area);
                if (bullets > NIX_BUFLETS_MAX)
                        bullets = NIX_BUFLETS_MAX;
                if (bullets < 0)
                        bullets = 0;
                run_width = bullets * plugin->bul_size;
                if (bullets > 1)
                        run_width += (bullets - 1) * plugin->bul_gap;
                start_x = (plugin->layout_w - run_width) / 2;
                for (int i = 0; i < bullets; i++) {
                        nix_draw_image (plugin, pixel_buffer, plugin->bullet_buf,
                                        start_x + i * plugin->bul_pitch,
                                        plugin->bul_y, &clip_area);
                }
        }

        nix_draw_centered_message (plugin, pixel_buffer, &clip_area);
}

static void
nix_redraw (ply_boot_splash_plugin_t *plugin)
{
        int w, h;

        if (plugin->display == NULL)
                return;
        w = (int) ply_pixel_display_get_width (plugin->display);
        h = (int) ply_pixel_display_get_height (plugin->display);
        ply_pixel_display_pause_updates (plugin->display);
        ply_pixel_display_draw_area (plugin->display, 0, 0, w, h);
        ply_pixel_display_unpause_updates (plugin->display);
}

static bool
nix_add_text_line (ply_boot_splash_plugin_t *plugin,
                   const char               *line,
                   int                       style)
{
        static const double palette[6][3] = {
                { 230.0 / 255.0, 236.0 / 255.0, 245.0 / 255.0 },
                { 110.0 / 255.0, 120.0 / 255.0, 138.0 / 255.0 },
                { 255.0 / 255.0, 199.0 / 255.0,  89.0 / 255.0 },
                { 255.0 / 255.0, 107.0 / 255.0, 115.0 / 255.0 },
                {  90.0 / 255.0, 224.0 / 255.0, 128.0 / 255.0 },
                { 102.0 / 255.0, 199.0 / 255.0, 250.0 / 255.0 },
        };
        int cid = 0;
        nix_text_line_t newline;

        if (style == 'd') cid = 1;
        else if (style == 'w') cid = 2;
        else if (style == 'e') cid = 3;
        else if (style == 'o') cid = 4;
        else if (style == 'a') cid = 5;

        if (!nix_render_simple_text (plugin, line,
                                     palette[cid][0], palette[cid][1], palette[cid][2],
                                     PLY_LABEL_ALIGN_LEFT, &newline))
                return false;

        if (plugin->row_count >= plugin->rows) {
                nix_free_text_line (&plugin->log_rows[0]);
                for (int i = 1; i < plugin->rows; i++)
                        plugin->log_rows[i - 1] = plugin->log_rows[i];
                plugin->row_count = plugin->rows - 1;
        }
        if (plugin->row_count < NIX_MAX_ROWS) {
                plugin->log_rows[plugin->row_count++] = newline;
        }
        return true;
}

static void
nix_enqueue_real_line (ply_boot_splash_plugin_t *plugin,
                      const char               *msg)
{
        int len = (int) strlen (msg);
        char *copy;
        int tail;

        if (len < 4)
                return;

        if (!plugin->real_mode) {
                plugin->real_mode = 1;
                plugin->q_head = 0;
                plugin->q_len = 0;
                nix_free_rows (plugin);
        }

        copy = strdup (msg + 2); /* style char + clipped text */
        if (plugin->q_len >= NIX_QUEUE_SIZE) {
                free (plugin->queue[plugin->q_head]);
                plugin->queue[plugin->q_head] = NULL;
                plugin->q_head = (plugin->q_head + 1) % NIX_QUEUE_SIZE;
                plugin->q_len--;
        }
        tail = (plugin->q_head + plugin->q_len) % NIX_QUEUE_SIZE;
        plugin->queue[tail] = copy;
        plugin->q_len++;
}

static void
nix_process_queue (ply_boot_splash_plugin_t *plugin,
                   int                       tick)
{
        int drawn;

        if (!plugin->boot_mode || !plugin->logs_visible || plugin->password_shown)
                return;
        if (plugin->q_len <= 0)
                return;

        if (plugin->q_len > 14) {
                drawn = 0;
                while (plugin->q_len > 0 && drawn < 2) {
                        char *s = plugin->queue[plugin->q_head];
                        plugin->queue[plugin->q_head] = NULL;
                        plugin->q_head = (plugin->q_head + 1) % NIX_QUEUE_SIZE;
                        plugin->q_len--;
                        if (s != NULL && s[0] != '\0') {
                                nix_add_text_line (plugin, s + 1, s[0]);
                                plugin->dirty = 1;
                        }
                        free (s);
                        drawn++;
                }
                plugin->log_credit = 0.0;
                plugin->last_tick_t = 0.0;
        } else {
                double t = nix_theme_time (plugin);
                double dt;
                if (plugin->clock_got) {
                        if (plugin->last_tick_t <= 0.0)
                                plugin->last_tick_t = t - 0.02;
                        dt = t - plugin->last_tick_t;
                        if (dt < 0.0) dt = 0.0;
                        if (dt > 0.25) dt = 0.25;
                        plugin->last_tick_t = t;
                        plugin->log_credit += dt;
                } else {
                        plugin->log_credit += 0.02;
                }
                drawn = 0;
                while (plugin->q_len > 0 && plugin->log_credit >= 0.04 && drawn < 4) {
                        char *s = plugin->queue[plugin->q_head];
                        plugin->queue[plugin->q_head] = NULL;
                        plugin->q_head = (plugin->q_head + 1) % NIX_QUEUE_SIZE;
                        plugin->q_len--;
                        if (s != NULL && s[0] != '\0') {
                                nix_add_text_line (plugin, s + 1, s[0]);
                                plugin->dirty = 1;
                        }
                        free (s);
                        plugin->log_credit -= 0.04;
                        drawn++;
                }
                if (plugin->log_credit > 0.25)
                        plugin->log_credit = 0.25;
        }
}

static void
nix_display_password_callback (ply_boot_splash_plugin_t *plugin,
                               const char               *prompt,
                               int                       bullets)
{
        (void) prompt;
        plugin->state = NIX_DISPLAY_PASSWORD_ENTRY;
        plugin->password_shown = 1;
        plugin->logs_visible = 0;
        plugin->bar_visible = 0;
        plugin->bul_show = bullets;
        if (plugin->bul_show < 0)
                plugin->bul_show = 0;
        if (plugin->bul_show > NIX_BUFLETS_MAX)
                plugin->bul_show = NIX_BUFLETS_MAX;
        plugin->dirty = 1;
}

static void
nix_display_normal_callback (ply_boot_splash_plugin_t *plugin)
{
        plugin->state = NIX_DISPLAY_NORMAL;
        plugin->password_shown = 0;
        plugin->logs_visible = 1;
        plugin->bar_visible = 1;
        plugin->dirty = 1;
}

static void
nix_centered_message (ply_boot_splash_plugin_t *plugin,
                      const char               *text)
{
        nix_free_text_line (&plugin->message);
        if (nix_render_simple_text (plugin,
                                    text ?: "",
                                    0.98, 0.99, 1.0,
                                    PLY_LABEL_ALIGN_LEFT, &plugin->message)) {
                plugin->message_visible = 1;
        } else {
                plugin->message_visible = 0;
        }
        plugin->dirty = 1;
}

static void
nix_display_message_callback (ply_boot_splash_plugin_t *plugin,
                              const char               *text)
{
        int v;

        if (text == NULL)
                return;

        if (nix_starts (text, "@L") && strlen (text) >= 4) {
                nix_enqueue_real_line (plugin, text);
                return;
        }
        if (nix_starts (text, "@T") && strlen (text) >= 3 && nix_digit (text[2]) >= 0) {
                v = nix_parse_uint (text, 2);
                plugin->clock_base = (double) v / 100.0;
                plugin->clock_frame = plugin->frame;
                plugin->clock_got = 1;
                return;
        }
        if (nix_starts (text, "@P") && strlen (text) >= 3 && nix_digit (text[2]) >= 0) {
                v = nix_parse_uint (text, 2);
                if (v < 0) v = 0;
                if (v > 1000) v = 1000;
                if ((double) v > plugin->progress_target)
                        plugin->progress_target = (double) v;
                if (plugin->progress_mode == 0) {
                        double now = nix_monotonic_time ();
                        if (!plugin->progress_hold_armed) {
                                plugin->progress_hold_armed = 1;
                                plugin->progress_hold_until = now + NIX_SWEEP_HOLD_SECONDS;
                        }
                        /* A real final milestone must hand off immediately so
                         * the quit wrapper's short render delay still shows
                         * the completed bar. */
                        if (plugin->progress_target >= 1000.0 ||
                            now >= plugin->progress_hold_until)
                                nix_begin_progress (plugin);
                }
                plugin->dirty = 1;
                return;
        }

        nix_centered_message (plugin, text);
}

static void
nix_display_hide_message (ply_boot_splash_plugin_t *plugin,
                          const char               *message)
{
        (void) message;
        nix_free_text_line (&plugin->message);
        plugin->message_visible = 0;
        plugin->dirty = 1;
}

static void
nix_update_progress (ply_boot_splash_plugin_t *plugin)
{
        double t;

        if (plugin->progress_mode == 0) {
                if (!plugin->progress_hold_armed)
                        return;
                if (plugin->progress_target < 1000.0 &&
                    nix_monotonic_time () < plugin->progress_hold_until)
                        return;
                nix_begin_progress (plugin);
        }
        if (plugin->progress_mode != 1)
                return;
        t = nix_theme_time (plugin);
        if (plugin->progress < plugin->progress_target) {
                double dt = t - plugin->last_progress_time;
                double speed = 3500.0;
                if (dt < 0.0) dt = 0.0;
                if (dt > 0.3) dt = 0.3;
                plugin->last_progress_time = t;
                if (plugin->progress_target >= 1000.0)
                        speed = 5500.0;
                plugin->progress += dt * speed;
                if (plugin->progress > plugin->progress_target)
                        plugin->progress = plugin->progress_target;
                plugin->dirty = 1;
        } else {
                plugin->last_progress_time = t;
        }
}

static void
nix_on_timeout (ply_boot_splash_plugin_t *plugin)
{
        int tick;
        int cursor_show;

        plugin->frame++;
        tick = (int) (nix_theme_time (plugin) * 50.0);

        if (plugin->boot_mode && plugin->logs_visible && !plugin->password_shown &&
            plugin->row_count > 0) {
                cursor_show = ((tick % 50) < 31);
                if (cursor_show != plugin->cursor_shown) {
                        plugin->cursor_shown = cursor_show;
                        plugin->dirty = 1;
                }
        }

        if (plugin->bar_visible && !plugin->password_shown &&
            (plugin->progress_mode != 1 || plugin->progress < plugin->progress_target))
                plugin->dirty = 1;

        nix_process_queue (plugin, tick);
        nix_update_progress (plugin);

        if (plugin->dirty) {
                nix_redraw (plugin);
                plugin->dirty = 0;
        }

        if (plugin->loop != NULL)
                ply_event_loop_watch_for_timeout (plugin->loop,
                                                 1.0 / NIX_FRAMES_PER_SECOND,
                                                 (ply_event_loop_timeout_handler_t) nix_on_timeout,
                                                 plugin);
}

static void
nix_detach_from_event_loop (ply_boot_splash_plugin_t *plugin)
{
        plugin->loop = NULL;
}

static void
nix_trigger_idle (ply_boot_splash_plugin_t *plugin,
                  ply_trigger_t            *idle_trigger)
{
        (void) plugin;
        if (idle_trigger != NULL)
                ply_trigger_pull (idle_trigger, NULL);
}

static ply_boot_splash_plugin_t *
nix_create_plugin (ply_key_file_t *key_file)
{
        ply_boot_splash_plugin_t *plugin;

        plugin = calloc (1, sizeof(ply_boot_splash_plugin_t));
        plugin->state = NIX_DISPLAY_NORMAL;
        plugin->bar_visible = 1;
        plugin->logs_visible = 1;
        plugin->boot_mode = 1;
        plugin->cursor_shown = -1;
        plugin->fill_w = -1;
        plugin->progress_mode = 0;
        plugin->image_dir = ply_key_file_get_value (key_file, "nixos-verbose", "ImageDir");
        if (plugin->image_dir == NULL || plugin->image_dir[0] == '\0') {
                free (plugin->image_dir);
                plugin->image_dir = strdup ("/etc/plymouth/themes/nixos-verbose");
        }
        plugin->text_label = ply_label_new ();
        plugin->dirty = 1;
        return plugin;
}

static void
nix_destroy_plugin (ply_boot_splash_plugin_t *plugin)
{
        if (plugin == NULL)
                return;

        if (plugin->loop != NULL) {
                ply_event_loop_stop_watching_for_timeout (
                        plugin->loop,
                        (ply_event_loop_timeout_handler_t) nix_on_timeout,
                        plugin);
                ply_event_loop_stop_watching_for_exit (
                        plugin->loop,
                        (ply_event_loop_exit_handler_t) nix_detach_from_event_loop,
                        plugin);
                plugin->loop = NULL;
        }

        nix_free_rows (plugin);
        nix_free_queue (plugin);
        nix_free_text_line (&plugin->message);
        if (plugin->wm_buf) ply_pixel_buffer_free (plugin->wm_buf);
        if (plugin->logo_buf) ply_pixel_buffer_free (plugin->logo_buf);
        if (plugin->pw_logo_buf) ply_pixel_buffer_free (plugin->pw_logo_buf);
        if (plugin->track_buf) ply_pixel_buffer_free (plugin->track_buf);
        if (plugin->fill_base) ply_pixel_buffer_free (plugin->fill_base);
        if (plugin->fill_view) ply_pixel_buffer_free (plugin->fill_view);
        if (plugin->entry_buf) ply_pixel_buffer_free (plugin->entry_buf);
        if (plugin->bullet_buf) ply_pixel_buffer_free (plugin->bullet_buf);
        if (plugin->cursor_buf) ply_pixel_buffer_free (plugin->cursor_buf);
        if (plugin->text_label) ply_label_free (plugin->text_label);
        free (plugin->font);
        free (plugin->image_dir);
        free (plugin);
}

static void
nix_add_pixel_display (ply_boot_splash_plugin_t *plugin,
                       ply_pixel_display_t      *display)
{
        plugin->display = display;
        ply_pixel_display_set_draw_handler (display,
                                            (ply_pixel_display_draw_handler_t) nix_on_draw,
                                            plugin);
        nix_setup_layout (plugin, display);
        plugin->dirty = 1;
}

static void
nix_remove_pixel_display (ply_boot_splash_plugin_t *plugin,
                          ply_pixel_display_t      *display)
{
        if (plugin->display == display) {
                ply_pixel_display_set_draw_handler (display, NULL, NULL);
                plugin->display = NULL;
        }
}

static bool
nix_show_splash_screen (ply_boot_splash_plugin_t *plugin,
                        ply_event_loop_t         *loop,
                        ply_buffer_t             *boot_buffer,
                        ply_boot_splash_mode_t    mode)
{
        (void) boot_buffer;
        plugin->loop = loop;
        plugin->mode = mode;
        plugin->boot_mode = (mode == PLY_BOOT_SPLASH_MODE_BOOT_UP);

        if (plugin->is_animating)
                return true;

        ply_event_loop_watch_for_exit (loop,
                                       (ply_event_loop_exit_handler_t) nix_detach_from_event_loop,
                                       plugin);
        plugin->is_animating = 1;
        plugin->dirty = 1;
        nix_redraw (plugin);

        ply_event_loop_watch_for_timeout (loop,
                                         1.0 / NIX_FRAMES_PER_SECOND,
                                         (ply_event_loop_timeout_handler_t) nix_on_timeout,
                                         plugin);
        return true;
}

static void
nix_hide_splash_screen (ply_boot_splash_plugin_t *plugin,
                        ply_event_loop_t         *loop)
{
        if (plugin->loop != NULL) {
                if (plugin->is_animating) {
                        plugin->is_animating = 0;
                        ply_event_loop_stop_watching_for_timeout (
                                loop,
                                (ply_event_loop_timeout_handler_t) nix_on_timeout,
                                plugin);
                }
                ply_event_loop_stop_watching_for_exit (
                        loop,
                        (ply_event_loop_exit_handler_t) nix_detach_from_event_loop,
                        plugin);
                plugin->loop = NULL;
        }
}

static void
nix_display_message_entry (ply_boot_splash_plugin_t *plugin,
                           const char               *message)
{
        nix_display_message_callback (plugin, message);
}

static void
nix_update_status_callback (ply_boot_splash_plugin_t *plugin,
                            const char               *status)
{
        (void) plugin;
        (void) status;
}

static void
nix_display_question_callback (ply_boot_splash_plugin_t *plugin,
                               const char               *prompt,
                               const char               *entry_text)
{
        (void) entry_text;
        nix_display_password_callback (plugin, prompt, 0);
}

static bool
nix_validate_input (ply_boot_splash_plugin_t *plugin,
                    const char               *entry_text,
                    const char               *add_text)
{
        (void) plugin;
        (void) entry_text;
        (void) add_text;
        return true;
}

ply_boot_splash_plugin_interface_t *
ply_boot_splash_plugin_get_interface (void)
{
        static ply_boot_splash_plugin_interface_t plugin_interface = {
                .create_plugin        = nix_create_plugin,
                .destroy_plugin       = nix_destroy_plugin,
                .add_pixel_display    = nix_add_pixel_display,
                .remove_pixel_display = nix_remove_pixel_display,
                .show_splash_screen   = nix_show_splash_screen,
                .update_status        = nix_update_status_callback,
                .hide_splash_screen   = nix_hide_splash_screen,
                .become_idle          = nix_trigger_idle,
                .display_normal       = nix_display_normal_callback,
                .display_password     = nix_display_password_callback,
                .display_question     = nix_display_question_callback,
                .display_message      = nix_display_message_entry,
                .hide_message         = nix_display_hide_message,
                .validate_input       = nix_validate_input,
        };
        return &plugin_interface;
}

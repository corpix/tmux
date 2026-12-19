/* $OpenBSD$ */

/*
 * Copyright (c) 2026 Dmitry Moskowski <me@corpix.ru>
 *
 * Permission to use, copy, modify, and distribute this software for any
 * purpose with or without fee is hereby granted, provided that the above
 * copyright notice and this permission notice appear in all copies.
 *
 * THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
 * WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
 * MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
 * ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
 * WHATSOEVER RESULTING FROM LOSS OF MIND, USE, DATA OR PROFITS, WHETHER
 * IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING
 * OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
 */

#include <sys/types.h>

#include <stdlib.h>

#include "tmux.h"

/*
 * Shade or unshade a floating pane: only its header is drawn, the content
 * is hidden and the pane does not cover the panes below it.
 */

static enum cmd_retval	cmd_shade_pane_exec(struct cmd *, struct cmdq_item *);

const struct cmd_entry cmd_shade_pane_entry = {
	.name = "shade-pane",
	.description = "Toggle the shading of a floating pane.",
	.alias = "shadep",

	.args = { "t:u", 0, 0, NULL },
	.usage = "[-u] " CMD_TARGET_PANE_USAGE,

	.target = { 't', CMD_FIND_PANE, 0 },

	.flags = 0,
	.exec = cmd_shade_pane_exec
};

/* Is the mouse on the pane's header row? */
static int
cmd_shade_pane_mouse_on_header(struct window_pane *wp, struct mouse_event *m)
{
	int	x, y;

	x = m->x + m->ox;
	y = m->y + m->oy;
	if (m->statusat == 0 && y >= m->statuslines)
		y -= m->statuslines;
	if (m->sideat == 0 && x >= m->sidewidth)
		x -= m->sidewidth;

	if (x < wp->xoff - 1 || x > wp->xoff + (int)wp->sx)
		return (0);

	/*
	 * Shaded panes always show their title on the top border row; an
	 * unshaded pane shows its title where pane-border-status puts it.
	 */
	if (window_pane_get_pane_status(wp) == PANE_STATUS_BOTTOM)
		return (y == wp->yoff + (int)wp->sy);
	return (y == wp->yoff - 1);
}

static enum cmd_retval
cmd_shade_pane_exec(struct cmd *self, struct cmdq_item *item)
{
	struct args		*args = cmd_get_args(self);
	struct cmd_find_state	*target = cmdq_get_target(item);
	struct window_pane	*wp = target->wp;
	struct mouse_event	*m = &cmdq_get_event(item)->m;
	struct window		*w = wp->window;
	int			 mouse = m->valid;

	if (w->flags & WINDOW_ZOOMED) {
		if (!mouse) {
			cmdq_error(item,
			    "can't shade a pane while window is zoomed");
			return (CMD_RETURN_ERROR);
		}
		return (CMD_RETURN_NORMAL);
	}
	if (!window_pane_is_floating(wp)) {
		if (!mouse) {
			cmdq_error(item, "pane is not floating");
			return (CMD_RETURN_ERROR);
		}
		return (CMD_RETURN_NORMAL);
	}

	/* The header row must be inside the window. */
	if (wp->yoff == 0) {
		if (!mouse) {
			cmdq_error(item, "pane's header is outside the window");
			return (CMD_RETURN_ERROR);
		}
		return (CMD_RETURN_NORMAL);
	}

	/* An open prompt is drawn inside the pane. */
	if (wp->prompt != NULL) {
		if (!mouse) {
			cmdq_error(item, "pane has an open prompt");
			return (CMD_RETURN_ERROR);
		}
		return (CMD_RETURN_NORMAL);
	}

	/*
	 * From a mouse binding, only act on a click on the pane's header row
	 * and stay silent otherwise, so the default double click binding can
	 * be used on any border.
	 */
	if (mouse && !cmd_shade_pane_mouse_on_header(wp, m))
		return (CMD_RETURN_NORMAL);

	if (args_has(args, 'u'))
		window_pane_set_shaded(wp, 0);
	else
		window_pane_set_shaded(wp, !window_pane_is_shaded(wp));
	return (CMD_RETURN_NORMAL);
}

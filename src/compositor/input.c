/*
 * Hyper compositor bootstrap, derived from wlroots TinyWL 0.20.2.
 * TinyWL is released under CC0-1.0. This derivative is being modularized
 * before product-specific policy and shell IPC are added.
 */
#include "server.h"

static void update_seat_capabilities(struct hyper_server *server);

void focus_toplevel(struct hyper_toplevel *toplevel) {
	/* Note: this function only deals with keyboard focus. */
	if (toplevel == NULL) {
		return;
	}
	struct hyper_server *server = toplevel->server;
	if (server->session_locked) {
		session_lock_raise(server);
		return;
	}
	struct wlr_seat *seat = server->seat;
	struct wlr_surface *prev_surface = seat->keyboard_state.focused_surface;
	struct wlr_surface *surface = toplevel->xdg_toplevel->base->surface;
	if (prev_surface == surface) {
		/* Don't re-focus an already focused surface. */
		return;
	}
	if (prev_surface) {
		/*
		 * Deactivate the previously focused surface. This lets the client know
		 * it no longer has focus and the client will repaint accordingly, e.g.
		 * stop displaying a caret.
		 */
		struct wlr_xdg_toplevel *prev_toplevel =
			wlr_xdg_toplevel_try_from_wlr_surface(prev_surface);
		if (prev_toplevel != NULL) {
			wlr_xdg_toplevel_set_activated(prev_toplevel, false);
		}
		struct wlr_xwayland_surface *prev_xwayland =
			wlr_xwayland_surface_try_from_wlr_surface(prev_surface);
		if (prev_xwayland != NULL) {
			wlr_xwayland_surface_activate(prev_xwayland, false);
		}
	}
	struct wlr_keyboard *keyboard = wlr_seat_get_keyboard(seat);
	/* Move the toplevel to the front */
	wlr_scene_node_raise_to_top(&toplevel->scene_tree->node);
	wl_list_remove(&toplevel->link);
	wl_list_insert(&server->toplevels, &toplevel->link);
	/* Activate the new surface */
	wlr_xdg_toplevel_set_activated(toplevel->xdg_toplevel, true);
	ipc_surface_focused(toplevel);
	/*
	 * Tell the seat to have the keyboard enter this surface. wlroots will keep
	 * track of this and automatically send key events to the appropriate
	 * clients without additional work on your part.
	 */
	if (keyboard != NULL) {
		wlr_seat_keyboard_notify_enter(seat, surface,
			keyboard->keycodes, keyboard->num_keycodes, &keyboard->modifiers);
	}
	text_input_set_focus(server, surface);
	protocols_update_shortcuts_inhibition(server);
}

static void keyboard_handle_modifiers(
		struct wl_listener *listener, void *data) {
	(void)data;
	/* This event is raised when a modifier key, such as shift or alt, is
	 * pressed. We simply communicate this to the client. */
	struct hyper_keyboard *keyboard =
		wl_container_of(listener, keyboard, modifiers);
	protocols_notify_activity(keyboard->server);
	struct wlr_input_method_keyboard_grab_v2 *input_method_grab =
		text_input_keyboard_grab(keyboard->server);
	if (input_method_grab != NULL) {
		wlr_input_method_keyboard_grab_v2_set_keyboard(
			input_method_grab, keyboard->wlr_keyboard);
		wlr_input_method_keyboard_grab_v2_send_modifiers(
			input_method_grab, &keyboard->wlr_keyboard->modifiers);
		return;
	}
	/*
	 * A seat can only have one keyboard, but this is a limitation of the
	 * Wayland protocol - not wlroots. We assign all connected keyboards to the
	 * same seat. You can swap out the underlying wlr_keyboard like this and
	 * wlr_seat handles this transparently.
	 */
	wlr_seat_set_keyboard(keyboard->server->seat, keyboard->wlr_keyboard);
	/* Send modifiers to the client. */
	wlr_seat_keyboard_notify_modifiers(keyboard->server->seat,
		&keyboard->wlr_keyboard->modifiers);
}

static bool close_focused_toplevel(struct hyper_server *server) {
	struct wlr_surface *surface = server->seat->keyboard_state.focused_surface;
	if (surface == NULL) {
		return false;
	}
	struct wlr_xdg_toplevel *xdg_toplevel =
		wlr_xdg_toplevel_try_from_wlr_surface(surface);
	if (xdg_toplevel == NULL) {
		struct wlr_xwayland_surface *xsurface =
			wlr_xwayland_surface_try_from_wlr_surface(surface);
		if (xsurface != NULL) {
			wlr_log(WLR_INFO, "closing focused X11 window %s",
				xsurface->class == NULL ? "unidentified" :
					xsurface->class);
			wlr_xwayland_surface_close(xsurface);
			return true;
		}
		return false;
	}
	if (xdg_toplevel->base->surface->data == NULL) {
		return false;
	}
	struct hyper_toplevel *toplevel = xdg_toplevel->base->surface->data;
	if (toplevel->is_shell) {
		return false;
	}
	wlr_xdg_toplevel_send_close(xdg_toplevel);
	return true;
}

static bool handle_keybinding(struct hyper_server *server,
		xkb_keysym_t sym, uint32_t modifiers) {
	/*
	 * Here we handle compositor keybindings. This is when the compositor is
	 * processing keys, rather than passing them on to the client for its own
	 * processing.
	 *
	 * This function assumes Alt is held down.
	 */
	if ((modifiers & (WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL)) ==
			(WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL)) {
		switch (sym) {
		case XKB_KEY_t:
		case XKB_KEY_T:
			ipc_launch_requested(server, "terminal");
			return true;
		case XKB_KEY_a:
		case XKB_KEY_A:
			ipc_launch_requested(server, "ai");
			return true;
		case XKB_KEY_w:
		case XKB_KEY_W:
			return close_focused_toplevel(server);
		default:
			break;
		}
	}

	switch (sym) {
	case XKB_KEY_Escape:
		if ((modifiers & (WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL)) ==
				(WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL)) {
			wl_display_terminate(server->wl_display);
			return true;
		}
		return false;
	case XKB_KEY_F1:
		/* Cycle to the next toplevel */
		if (wl_list_length(&server->toplevels) < 2) {
			break;
		}
		struct hyper_toplevel *next_toplevel =
			wl_container_of(server->toplevels.prev, next_toplevel, link);
		focus_toplevel(next_toplevel);
		break;
	default:
		return false;
	}
	return true;
}

static void keyboard_handle_key(
		struct wl_listener *listener, void *data) {
	/* This event is raised when a key is pressed or released. */
	struct hyper_keyboard *keyboard =
		wl_container_of(listener, keyboard, key);
	struct hyper_server *server = keyboard->server;
	struct wlr_keyboard_key_event *event = data;
	struct wlr_seat *seat = server->seat;
	protocols_notify_activity(server);

	/* Translate libinput keycode -> xkbcommon */
	uint32_t keycode = event->keycode + 8;
	/* Get a list of keysyms based on the keymap for this keyboard */
	const xkb_keysym_t *syms;
	int nsyms = xkb_state_key_get_syms(
			keyboard->wlr_keyboard->xkb_state, keycode, &syms);

	bool handled = false;
	uint32_t modifiers = wlr_keyboard_get_modifiers(keyboard->wlr_keyboard);
	if (!server->session_locked && (modifiers & WLR_MODIFIER_ALT) &&
			event->state == WL_KEYBOARD_KEY_STATE_PRESSED) {
		/* If alt is held down and this button was _pressed_, we attempt to
		 * process it as a compositor keybinding. */
		for (int i = 0; i < nsyms; i++) {
			const bool emergency = syms[i] == XKB_KEY_Escape &&
				(modifiers & (WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL)) ==
					(WLR_MODIFIER_ALT | WLR_MODIFIER_CTRL);
			if (emergency || !protocols_shortcuts_inhibited(server)) {
				handled = handle_keybinding(server, syms[i], modifiers);
			}
		}
	}

	if (!handled) {
		struct wlr_input_method_keyboard_grab_v2 *input_method_grab =
			text_input_keyboard_grab(server);
		if (input_method_grab != NULL) {
			wlr_input_method_keyboard_grab_v2_set_keyboard(
				input_method_grab, keyboard->wlr_keyboard);
			wlr_input_method_keyboard_grab_v2_send_key(input_method_grab,
				event->time_msec, event->keycode, event->state);
			return;
		}
		/* Otherwise, we pass it along to the client. */
		wlr_seat_set_keyboard(seat, keyboard->wlr_keyboard);
		wlr_seat_keyboard_notify_key(seat, event->time_msec,
			event->keycode, event->state);
	}
}

static void keyboard_handle_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	/* This event is raised by the keyboard base wlr_input_device to signal
	 * the destruction of the wlr_keyboard. It will no longer receive events
	 * and should be destroyed.
	 */
	struct hyper_keyboard *keyboard =
		wl_container_of(listener, keyboard, destroy);
	struct hyper_server *server = keyboard->server;
	wl_list_remove(&keyboard->modifiers.link);
	wl_list_remove(&keyboard->key.link);
	wl_list_remove(&keyboard->destroy.link);
	wl_list_remove(&keyboard->link);
	free(keyboard);
	update_seat_capabilities(server);
}

static void server_new_keyboard(struct hyper_server *server,
		struct wlr_input_device *device) {
	struct wlr_keyboard *wlr_keyboard = wlr_keyboard_from_input_device(device);

	struct hyper_keyboard *keyboard = calloc(1, sizeof(*keyboard));
	keyboard->server = server;
	keyboard->wlr_keyboard = wlr_keyboard;

	/* We need to prepare an XKB keymap and assign it to the keyboard. This
	 * assumes the defaults (e.g. layout = "us"). */
	struct xkb_context *context = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_keymap *keymap = xkb_keymap_new_from_names(context, NULL,
		XKB_KEYMAP_COMPILE_NO_FLAGS);

	wlr_keyboard_set_keymap(wlr_keyboard, keymap);
	xkb_keymap_unref(keymap);
	xkb_context_unref(context);
	wlr_keyboard_set_repeat_info(wlr_keyboard, 25, 600);

	/* Here we set up listeners for keyboard events. */
	keyboard->modifiers.notify = keyboard_handle_modifiers;
	wl_signal_add(&wlr_keyboard->events.modifiers, &keyboard->modifiers);
	keyboard->key.notify = keyboard_handle_key;
	wl_signal_add(&wlr_keyboard->events.key, &keyboard->key);
	keyboard->destroy.notify = keyboard_handle_destroy;
	wl_signal_add(&device->events.destroy, &keyboard->destroy);

	wlr_seat_set_keyboard(server->seat, keyboard->wlr_keyboard);

	/* And add the keyboard to our list of keyboards */
	wl_list_insert(&server->keyboards, &keyboard->link);
}

static void server_new_pointer(struct hyper_server *server,
		struct wlr_input_device *device) {
	/* We don't do anything special with pointers. All of our pointer handling
	 * is proxied through wlr_cursor. On another compositor, you might take this
	 * opportunity to do libinput configuration on the device to set
	 * acceleration, etc. */
	wlr_cursor_attach_input_device(server->cursor, device);
}

static void update_seat_capabilities(struct hyper_server *server) {
	/* Hyper always exposes its compositor cursor even on touch-only systems. */
	uint32_t capabilities = WL_SEAT_CAPABILITY_POINTER;
	if (!wl_list_empty(&server->keyboards)) {
		capabilities |= WL_SEAT_CAPABILITY_KEYBOARD;
	}
	if (server->touch_device_count > 0) {
		capabilities |= WL_SEAT_CAPABILITY_TOUCH;
	}
	wlr_seat_set_capabilities(server->seat, capabilities);
}

static void touch_device_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_touch *touch = wl_container_of(listener, touch, destroy);
	struct hyper_server *server = touch->server;
	wl_list_remove(&touch->destroy.link);
	wl_list_remove(&touch->link);
	assert(server->touch_device_count > 0);
	server->touch_device_count--;
	free(touch);
	update_seat_capabilities(server);
}

static void server_new_touch(struct hyper_server *server,
		struct wlr_input_device *device) {
	struct hyper_touch *touch = calloc(1, sizeof(*touch));
	if (touch == NULL) {
		wlr_log(WLR_ERROR, "failed to track touch device");
		return;
	}
	touch->server = server;
	touch->device = device;
	touch->destroy.notify = touch_device_destroyed;
	wl_signal_add(&device->events.destroy, &touch->destroy);
	wl_list_insert(&server->touches, &touch->link);
	server->touch_device_count++;
	wlr_cursor_attach_input_device(server->cursor, device);
}

void server_new_input(struct wl_listener *listener, void *data) {
	/* This event is raised by the backend when a new input device becomes
	 * available. */
	struct hyper_server *server =
		wl_container_of(listener, server, new_input);
	struct wlr_input_device *device = data;
	wlr_log(WLR_INFO, "input device added: type=%d name=%s", device->type,
		device->name != NULL ? device->name : "unknown");
	switch (device->type) {
	case WLR_INPUT_DEVICE_KEYBOARD:
		server_new_keyboard(server, device);
		break;
	case WLR_INPUT_DEVICE_POINTER:
		server_new_pointer(server, device);
		break;
	case WLR_INPUT_DEVICE_TOUCH:
		server_new_touch(server, device);
		break;
	default:
		break;
	}
	/* We need to let the wlr_seat know what our capabilities are, which is
	 * communiciated to the client. In TinyWL we always have a cursor, even if
	 * there are no pointer devices, so we always include that capability. */
	update_seat_capabilities(server);
}

void seat_request_cursor(struct wl_listener *listener, void *data) {
	struct hyper_server *server = wl_container_of(
			listener, server, request_cursor);
	/* This event is raised by the seat when a client provides a cursor image */
	struct wlr_seat_pointer_request_set_cursor_event *event = data;
	struct wlr_seat_client *focused_client =
		server->seat->pointer_state.focused_client;
	/* This can be sent by any client, so we check to make sure this one is
	 * actually has pointer focus first. */
	if (focused_client == event->seat_client) {
		/* Once we've vetted the client, we can tell the cursor to use the
		 * provided surface as the cursor image. It will set the hardware cursor
		 * on the output that it's currently on and continue to do so as the
		 * cursor moves between outputs. */
		wlr_cursor_set_surface(server->cursor, event->surface,
				event->hotspot_x, event->hotspot_y);
	}
}

void seat_pointer_focus_change(struct wl_listener *listener, void *data) {
	struct hyper_server *server = wl_container_of(
			listener, server, pointer_focus_change);
	/* This event is raised when the pointer focus is changed, including when the
	 * client is closed. We set the cursor image to its default if target surface
	 * is NULL */
	struct wlr_seat_pointer_focus_change_event *event = data;
	protocols_update_pointer_constraint(server, event->new_surface);
	if (event->new_surface == NULL) {
		wlr_cursor_set_xcursor(server->cursor, server->cursor_mgr, "default");
	}
}

void seat_request_set_selection(struct wl_listener *listener, void *data) {
	/* This event is raised by the seat when a client wants to set the selection,
	 * usually when the user copies something. wlroots allows compositors to
	 * ignore such requests if they so choose, but in hyper we always honor
	 */
	struct hyper_server *server = wl_container_of(
			listener, server, request_set_selection);
	struct wlr_seat_request_set_selection_event *event = data;
	wlr_seat_set_selection(server->seat, event->source, event->serial);
}

static struct hyper_toplevel *desktop_toplevel_at(
		struct hyper_server *server, double lx, double ly,
		struct wlr_surface **surface, double *sx, double *sy) {
	/* This returns the topmost node in the scene at the given layout coords.
	 * We only care about surface nodes as we are specifically looking for a
	 * surface in the surface tree of a hyper_toplevel. */
	struct wlr_scene_node *node = wlr_scene_node_at(
		&server->scene->tree.node, lx, ly, sx, sy);
	if (node == NULL || node->type != WLR_SCENE_NODE_BUFFER) {
		return NULL;
	}
	struct wlr_scene_buffer *scene_buffer = wlr_scene_buffer_from_node(node);
	struct wlr_scene_surface *scene_surface =
		wlr_scene_surface_try_from_buffer(scene_buffer);
	if (!scene_surface) {
		return NULL;
	}

	*surface = scene_surface->surface;
	struct wlr_xdg_toplevel *xdg_toplevel =
		wlr_xdg_toplevel_try_from_wlr_surface(*surface);
	return xdg_toplevel == NULL ? NULL : xdg_toplevel->base->surface->data;
}

void reset_cursor_mode(struct hyper_server *server) {
	/* Reset the cursor mode to passthrough. */
	server->cursor_mode = TINYWL_CURSOR_PASSTHROUGH;
	server->grabbed_toplevel = NULL;
}

static void process_cursor_move(struct hyper_server *server) {
	/* Move the grabbed toplevel to the new position. */
	struct hyper_toplevel *toplevel = server->grabbed_toplevel;
	wlr_scene_node_set_position(&toplevel->scene_tree->node,
		server->cursor->x - server->grab_x,
		server->cursor->y - server->grab_y);
}

static void process_cursor_resize(struct hyper_server *server) {
	/*
	 * Resizing the grabbed toplevel can be a little bit complicated, because we
	 * could be resizing from any corner or edge. This not only resizes the
	 * toplevel on one or two axes, but can also move the toplevel if you resize
	 * from the top or left edges (or top-left corner).
	 *
	 * Note that some shortcuts are taken here. In a more fleshed-out
	 * compositor, you'd wait for the client to prepare a buffer at the new
	 * size, then commit any movement that was prepared.
	 */
	struct hyper_toplevel *toplevel = server->grabbed_toplevel;
	double border_x = server->cursor->x - server->grab_x;
	double border_y = server->cursor->y - server->grab_y;
	int new_left = server->grab_geobox.x;
	int new_right = server->grab_geobox.x + server->grab_geobox.width;
	int new_top = server->grab_geobox.y;
	int new_bottom = server->grab_geobox.y + server->grab_geobox.height;

	if (server->resize_edges & WLR_EDGE_TOP) {
		new_top = border_y;
		if (new_top >= new_bottom) {
			new_top = new_bottom - 1;
		}
	} else if (server->resize_edges & WLR_EDGE_BOTTOM) {
		new_bottom = border_y;
		if (new_bottom <= new_top) {
			new_bottom = new_top + 1;
		}
	}
	if (server->resize_edges & WLR_EDGE_LEFT) {
		new_left = border_x;
		if (new_left >= new_right) {
			new_left = new_right - 1;
		}
	} else if (server->resize_edges & WLR_EDGE_RIGHT) {
		new_right = border_x;
		if (new_right <= new_left) {
			new_right = new_left + 1;
		}
	}

	struct wlr_box *geo_box = &toplevel->xdg_toplevel->base->geometry;
	wlr_scene_node_set_position(&toplevel->scene_tree->node,
		new_left - geo_box->x, new_top - geo_box->y);

	int new_width = new_right - new_left;
	int new_height = new_bottom - new_top;
	wlr_xdg_toplevel_set_size(toplevel->xdg_toplevel, new_width, new_height);
}

static void process_cursor_motion(struct hyper_server *server, uint32_t time) {
	/* If the mode is non-passthrough, delegate to those functions. */
	if (server->cursor_mode == TINYWL_CURSOR_MOVE) {
		process_cursor_move(server);
		return;
	} else if (server->cursor_mode == TINYWL_CURSOR_RESIZE) {
		process_cursor_resize(server);
		return;
	}

	/* Otherwise, find the toplevel under the pointer and send the event along. */
	double sx, sy;
	struct wlr_seat *seat = server->seat;
	struct wlr_surface *surface = NULL;
	struct hyper_toplevel *toplevel = desktop_toplevel_at(server,
			server->cursor->x, server->cursor->y, &surface, &sx, &sy);
	if (!toplevel) {
		/* If there's no toplevel under the cursor, set the cursor image to a
		 * default. This is what makes the cursor image appear when you move it
		 * around the screen, not over any toplevels. */
		wlr_cursor_set_xcursor(server->cursor, server->cursor_mgr, "default");
	}
	if (surface) {
		/*
		 * Send pointer enter and motion events.
		 *
		 * The enter event gives the surface "pointer focus", which is distinct
		 * from keyboard focus. You get pointer focus by moving the pointer over
		 * a window.
		 *
		 * Note that wlroots will avoid sending duplicate enter/motion events if
		 * the surface has already has pointer focus or if the client is already
		 * aware of the coordinates passed.
		 */
		wlr_seat_pointer_notify_enter(seat, surface, sx, sy);
		wlr_seat_pointer_notify_motion(seat, time, sx, sy);
	} else {
		/* Clear pointer focus so future button events and such are not sent to
		 * the last client to have the cursor over it. */
		wlr_seat_pointer_clear_focus(seat);
	}
}

void server_cursor_motion(struct wl_listener *listener, void *data) {
	/* This event is forwarded by the cursor when a pointer emits a _relative_
	 * pointer motion event (i.e. a delta) */
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_motion);
	struct wlr_pointer_motion_event *event = data;
	protocols_notify_activity(server);
	wlr_relative_pointer_manager_v1_send_relative_motion(
		server->relative_pointer_manager, server->seat,
		(uint64_t)event->time_msec * 1000, event->delta_x, event->delta_y,
		event->unaccel_dx, event->unaccel_dy);
	/* The cursor doesn't move unless we tell it to. The cursor automatically
	 * handles constraining the motion to the output layout, as well as any
	 * special configuration applied for the specific input device which
	 * generated the event. You can pass NULL for the device if you want to move
	 * the cursor around without any input. */
	protocols_cursor_move_relative(server, &event->pointer->base,
		event->delta_x, event->delta_y);
	dnd_update_position(server, server->cursor->x, server->cursor->y);
	process_cursor_motion(server, event->time_msec);
}

void server_cursor_motion_absolute(
		struct wl_listener *listener, void *data) {
	/* This event is forwarded by the cursor when a pointer emits an _absolute_
	 * motion event, from 0..1 on each axis. This happens, for example, when
	 * wlroots is running under a Wayland window rather than KMS+DRM, and you
	 * move the mouse over the window. You could enter the window from any edge,
	 * so we have to warp the mouse there. There is also some hardware which
	 * emits these events. */
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_motion_absolute);
	struct wlr_pointer_motion_absolute_event *event = data;
	protocols_notify_activity(server);
	protocols_cursor_move_absolute(server, &event->pointer->base, event->x,
		event->y);
	dnd_update_position(server, server->cursor->x, server->cursor->y);
	process_cursor_motion(server, event->time_msec);
}

void server_cursor_button(struct wl_listener *listener, void *data) {
	/* This event is forwarded by the cursor when a pointer emits a button
	 * event. */
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_button);
	struct wlr_pointer_button_event *event = data;
	protocols_notify_activity(server);
	/* Notify the client with pointer focus that a button press has occurred */
	wlr_seat_pointer_notify_button(server->seat,
			event->time_msec, event->button, event->state);
	if (event->state == WL_POINTER_BUTTON_STATE_RELEASED) {
		/* If you released any buttons, we exit interactive move/resize mode. */
		reset_cursor_mode(server);
	} else {
		/* Focus that client if the button was _pressed_ */
		double sx, sy;
		struct wlr_surface *surface = NULL;
		struct hyper_toplevel *toplevel = desktop_toplevel_at(server,
				server->cursor->x, server->cursor->y, &surface, &sx, &sy);
		if (toplevel != NULL) {
			focus_toplevel(toplevel);
		} else if (surface != NULL) {
			focus_xwayland_surface(server,
				wlr_xwayland_surface_try_from_wlr_surface(surface));
		}
	}
}

void server_cursor_axis(struct wl_listener *listener, void *data) {
	/* This event is forwarded by the cursor when a pointer emits an axis event,
	 * for example when you move the scroll wheel. */
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_axis);
	struct wlr_pointer_axis_event *event = data;
	protocols_notify_activity(server);
	/* Notify the client with pointer focus of the axis event. */
	wlr_seat_pointer_notify_axis(server->seat,
			event->time_msec, event->orientation, event->delta,
			event->delta_discrete, event->source, event->relative_direction);
}

void server_cursor_frame(struct wl_listener *listener, void *data) {
	(void)data;
	/* This event is forwarded by the cursor when a pointer emits an frame
	 * event. Frame events are sent after regular pointer events to group
	 * multiple events together. For instance, two axis events may happen at the
	 * same time, in which case a frame event won't be sent in between. */
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_frame);
	/* Notify the client with pointer focus of the frame event. */
	wlr_seat_pointer_notify_frame(server->seat);
}

void server_cursor_swipe_begin(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_swipe_begin);
	struct wlr_pointer_swipe_begin_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_swipe_begin(server->pointer_gestures,
		server->seat, event->time_msec, event->fingers);
}

void server_cursor_swipe_update(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_swipe_update);
	struct wlr_pointer_swipe_update_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_swipe_update(server->pointer_gestures,
		server->seat, event->time_msec, event->dx, event->dy);
}

void server_cursor_swipe_end(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_swipe_end);
	struct wlr_pointer_swipe_end_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_swipe_end(server->pointer_gestures,
		server->seat, event->time_msec, event->cancelled);
}

void server_cursor_pinch_begin(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_pinch_begin);
	struct wlr_pointer_pinch_begin_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_pinch_begin(server->pointer_gestures,
		server->seat, event->time_msec, event->fingers);
}

void server_cursor_pinch_update(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_pinch_update);
	struct wlr_pointer_pinch_update_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_pinch_update(server->pointer_gestures,
		server->seat, event->time_msec, event->dx, event->dy,
		event->scale, event->rotation);
}

void server_cursor_pinch_end(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_pinch_end);
	struct wlr_pointer_pinch_end_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_pinch_end(server->pointer_gestures,
		server->seat, event->time_msec, event->cancelled);
}

void server_cursor_hold_begin(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_hold_begin);
	struct wlr_pointer_hold_begin_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_hold_begin(server->pointer_gestures,
		server->seat, event->time_msec, event->fingers);
}

void server_cursor_hold_end(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_hold_end);
	struct wlr_pointer_hold_end_event *event = data;
	protocols_notify_activity(server);
	wlr_pointer_gestures_v1_send_hold_end(server->pointer_gestures,
		server->seat, event->time_msec, event->cancelled);
}

struct touch_surface_search {
	struct wlr_surface *surface;
	bool found;
	int lx;
	int ly;
};

static void find_touch_surface(struct wlr_scene_buffer *buffer,
		int lx, int ly, void *data) {
	struct touch_surface_search *search = data;
	if (search->found) {
		return;
	}
	struct wlr_scene_surface *scene_surface =
		wlr_scene_surface_try_from_buffer(buffer);
	if (scene_surface != NULL && scene_surface->surface == search->surface) {
		search->found = true;
		search->lx = lx;
		search->ly = ly;
	}
}

static bool touch_surface_coordinates(struct hyper_server *server,
		struct wlr_surface *surface, double lx, double ly,
		double *sx, double *sy) {
	struct touch_surface_search search = {
		.surface = surface,
	};
	wlr_scene_node_for_each_buffer(&server->scene->tree.node,
		find_touch_surface, &search);
	if (!search.found) {
		return false;
	}
	*sx = lx - search.lx;
	*sy = ly - search.ly;
	return true;
}

void server_cursor_touch_down(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_touch_down);
	struct wlr_touch_down_event *event = data;
	protocols_notify_activity(server);
	double lx, ly;
	wlr_cursor_absolute_to_layout_coords(server->cursor, &event->touch->base,
		event->x, event->y, &lx, &ly);
	dnd_update_position(server, lx, ly);
	double sx, sy;
	struct wlr_surface *surface = NULL;
	struct hyper_toplevel *toplevel = desktop_toplevel_at(server,
		lx, ly, &surface, &sx, &sy);
	if (surface == NULL) {
		return;
	}
	if (toplevel != NULL) {
		focus_toplevel(toplevel);
	} else {
		focus_xwayland_surface(server,
			wlr_xwayland_surface_try_from_wlr_surface(surface));
	}
	wlr_seat_touch_notify_down(server->seat, surface, event->time_msec,
		event->touch_id, sx, sy);
}

void server_cursor_touch_up(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_touch_up);
	struct wlr_touch_up_event *event = data;
	protocols_notify_activity(server);
	wlr_seat_touch_notify_up(server->seat, event->time_msec, event->touch_id);
}

void server_cursor_touch_motion(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_touch_motion);
	struct wlr_touch_motion_event *event = data;
	protocols_notify_activity(server);
	struct wlr_touch_point *point =
		wlr_seat_touch_get_point(server->seat, event->touch_id);
	if (point == NULL || point->surface == NULL) {
		return;
	}
	double lx, ly;
	wlr_cursor_absolute_to_layout_coords(server->cursor, &event->touch->base,
		event->x, event->y, &lx, &ly);
	dnd_update_position(server, lx, ly);
	double sx, sy;
	if (!touch_surface_coordinates(server, point->surface,
			lx, ly, &sx, &sy)) {
		wlr_seat_touch_notify_clear_focus(server->seat,
			event->time_msec, event->touch_id);
		return;
	}
	wlr_seat_touch_notify_motion(server->seat, event->time_msec,
		event->touch_id, sx, sy);
}

void server_cursor_touch_cancel(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_touch_cancel);
	struct wlr_touch_cancel_event *event = data;
	protocols_notify_activity(server);
	struct wlr_touch_point *point =
		wlr_seat_touch_get_point(server->seat, event->touch_id);
	if (point != NULL && point->client != NULL) {
		wlr_seat_touch_notify_cancel(server->seat, point->client);
	}
}

void server_cursor_touch_frame(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, cursor_touch_frame);
	wlr_seat_touch_notify_frame(server->seat);
}

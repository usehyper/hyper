#include "server.h"

#include <limits.h>

struct hyper_xwayland_surface {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_xwayland_surface *xsurface;
	struct wlr_scene_tree *scene_tree;
	bool associated;
	bool mapped;
	struct wl_listener associate;
	struct wl_listener dissociate;
	struct wl_listener map;
	struct wl_listener unmap;
	struct wl_listener destroy;
	struct wl_listener request_configure;
	struct wl_listener request_activate;
	struct wl_listener request_close;
};

static struct hyper_xwayland_surface *surface_from_xwayland(
		struct wlr_xwayland_surface *xsurface) {
	return xsurface == NULL ? NULL : xsurface->data;
}

static void managed_geometry(struct hyper_xwayland_surface *surface,
		int *x, int *y, int *width, int *height) {
	struct wlr_box box;
	wlr_output_layout_get_box(surface->server->output_layout, NULL, &box);
	*x = box.x + 88;
	*y = box.y + 54;
	*width = box.width > 88 ? box.width - 88 : 1;
	*height = box.height > 54 ? box.height - 54 : 1;
}

static void configure_managed_surface(
		struct hyper_xwayland_surface *surface) {
	if (surface->xsurface->override_redirect) {
		if (surface->scene_tree != NULL) {
			wlr_scene_node_set_position(&surface->scene_tree->node,
				surface->xsurface->x, surface->xsurface->y);
		}
		return;
	}
	int x, y, width, height;
	managed_geometry(surface, &x, &y, &width, &height);
	wlr_xwayland_surface_set_maximized(surface->xsurface, true, true);
	wlr_xwayland_surface_configure(surface->xsurface, x, y,
		(uint16_t)(width > UINT16_MAX ? UINT16_MAX : width),
		(uint16_t)(height > UINT16_MAX ? UINT16_MAX : height));
	if (surface->scene_tree != NULL) {
		wlr_scene_node_set_position(&surface->scene_tree->node, x, y);
	}
}

void xwayland_configure_all(struct hyper_server *server) {
	if (server->xwayland == NULL) {
		return;
	}
	struct hyper_xwayland_surface *surface;
	wl_list_for_each(surface, &server->xwayland_surfaces, link) {
		if (surface->associated) {
			configure_managed_surface(surface);
		}
	}
}

void focus_xwayland_surface(struct hyper_server *server,
		struct wlr_xwayland_surface *xsurface) {
	struct hyper_xwayland_surface *surface = surface_from_xwayland(xsurface);
	if (server->session_locked || surface == NULL || !surface->mapped ||
			xsurface->surface == NULL || xsurface->override_redirect) {
		session_lock_raise(server);
		return;
	}

	struct wlr_surface *previous =
		server->seat->keyboard_state.focused_surface;
	if (previous == xsurface->surface) {
		return;
	}
	struct wlr_xdg_toplevel *previous_xdg = previous == NULL ? NULL :
		wlr_xdg_toplevel_try_from_wlr_surface(previous);
	if (previous_xdg != NULL) {
		wlr_xdg_toplevel_set_activated(previous_xdg, false);
	}
	struct wlr_xwayland_surface *previous_xwayland = previous == NULL ? NULL :
		wlr_xwayland_surface_try_from_wlr_surface(previous);
	if (previous_xwayland != NULL) {
		wlr_xwayland_surface_activate(previous_xwayland, false);
	}

	wlr_xwayland_surface_activate(xsurface, true);
	wlr_xwayland_surface_restack(xsurface, NULL, XCB_STACK_MODE_ABOVE);
	wlr_scene_node_raise_to_top(&surface->scene_tree->node);
	struct wlr_keyboard *keyboard = wlr_seat_get_keyboard(server->seat);
	if (keyboard != NULL) {
		wlr_seat_keyboard_notify_enter(server->seat, xsurface->surface,
			keyboard->keycodes, keyboard->num_keycodes,
			&keyboard->modifiers);
	}
	text_input_set_focus(server, NULL);
	protocols_update_shortcuts_inhibition(server);
	wlr_log(WLR_INFO, "focused X11 window %s",
		xsurface->class == NULL ? "unidentified" : xsurface->class);
}

static void xwayland_surface_map(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, map);
	surface->mapped = true;
	wlr_scene_node_set_enabled(&surface->scene_tree->node, true);
	configure_managed_surface(surface);
	if (!surface->xsurface->override_redirect) {
		focus_xwayland_surface(surface->server, surface->xsurface);
	}
	session_lock_raise(surface->server);
}

static void restore_wayland_focus(struct hyper_server *server) {
	struct hyper_toplevel *toplevel;
	struct hyper_toplevel *shell = NULL;
	wl_list_for_each(toplevel, &server->toplevels, link) {
		if (toplevel->is_shell) {
			shell = toplevel;
			continue;
		}
		focus_toplevel(toplevel);
		return;
	}
	focus_toplevel(shell);
}

static void xwayland_surface_unmap(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, unmap);
	bool focused = surface->server->seat->keyboard_state.focused_surface ==
		surface->xsurface->surface;
	surface->mapped = false;
	wlr_scene_node_set_enabled(&surface->scene_tree->node, false);
	if (focused) {
		wlr_seat_keyboard_notify_clear_focus(surface->server->seat);
		restore_wayland_focus(surface->server);
	}
}

static void xwayland_surface_associate(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, associate);
	if (surface->associated || surface->xsurface->surface == NULL) {
		return;
	}
	surface->scene_tree = wlr_scene_subsurface_tree_create(
		&surface->server->scene->tree, surface->xsurface->surface);
	if (surface->scene_tree == NULL) {
		wlr_log(WLR_ERROR, "failed to create X11 scene surface");
		return;
	}
	wlr_scene_node_set_enabled(&surface->scene_tree->node, false);
	surface->map.notify = xwayland_surface_map;
	wl_signal_add(&surface->xsurface->surface->events.map, &surface->map);
	surface->unmap.notify = xwayland_surface_unmap;
	wl_signal_add(&surface->xsurface->surface->events.unmap, &surface->unmap);
	surface->associated = true;
	configure_managed_surface(surface);
}

static void xwayland_surface_dissociate(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, dissociate);
	if (!surface->associated) {
		return;
	}
	if (surface->mapped) {
		xwayland_surface_unmap(&surface->unmap, NULL);
	}
	wl_list_remove(&surface->map.link);
	wl_list_remove(&surface->unmap.link);
	/* wlr_scene_subsurface_tree_create() owns the scene subtree for the
	 * associated wl_surface and destroys it with that surface. The XWayland
	 * dissociate event is delivered after that teardown on client exit, so
	 * destroying the node here would double-destroy it. */
	surface->scene_tree = NULL;
	surface->associated = false;
}

static void xwayland_request_configure(
		struct wl_listener *listener, void *data) {
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, request_configure);
	const struct wlr_xwayland_surface_configure_event *event = data;
	if (surface->xsurface->override_redirect) {
		wlr_xwayland_surface_configure(surface->xsurface,
			event->x, event->y, event->width, event->height);
		if (surface->scene_tree != NULL) {
			wlr_scene_node_set_position(&surface->scene_tree->node,
				event->x, event->y);
		}
	} else {
		configure_managed_surface(surface);
	}
}

static void xwayland_request_activate(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, request_activate);
	if (surface->server->seat->keyboard_state.focused_surface ==
			surface->xsurface->surface) {
		return;
	}
	wlr_xwayland_surface_set_demands_attention(surface->xsurface, true);
	wlr_log(WLR_INFO, "X11 window requested attention: %s",
		surface->xsurface->class == NULL ? "unidentified" :
			surface->xsurface->class);
}

static void xwayland_request_close(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, request_close);
	wlr_xwayland_surface_close(surface->xsurface);
}

static void xwayland_surface_destroy(
		struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_xwayland_surface *surface =
		wl_container_of(listener, surface, destroy);
	if (surface->associated) {
		xwayland_surface_dissociate(&surface->dissociate, NULL);
	}
	wl_list_remove(&surface->associate.link);
	wl_list_remove(&surface->dissociate.link);
	wl_list_remove(&surface->destroy.link);
	wl_list_remove(&surface->request_configure.link);
	wl_list_remove(&surface->request_activate.link);
	wl_list_remove(&surface->request_close.link);
	wl_list_remove(&surface->link);
	surface->xsurface->data = NULL;
	free(surface);
}

static void new_xwayland_surface(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, new_xwayland_surface);
	struct wlr_xwayland_surface *xsurface = data;
	struct hyper_xwayland_surface *surface = calloc(1, sizeof(*surface));
	if (surface == NULL) {
		wlr_log(WLR_ERROR, "failed to track X11 window");
		return;
	}
	surface->server = server;
	surface->xsurface = xsurface;
	xsurface->data = surface;
	wl_list_insert(&server->xwayland_surfaces, &surface->link);
	surface->associate.notify = xwayland_surface_associate;
	wl_signal_add(&xsurface->events.associate, &surface->associate);
	surface->dissociate.notify = xwayland_surface_dissociate;
	wl_signal_add(&xsurface->events.dissociate, &surface->dissociate);
	surface->destroy.notify = xwayland_surface_destroy;
	wl_signal_add(&xsurface->events.destroy, &surface->destroy);
	surface->request_configure.notify = xwayland_request_configure;
	wl_signal_add(&xsurface->events.request_configure,
		&surface->request_configure);
	surface->request_activate.notify = xwayland_request_activate;
	wl_signal_add(&xsurface->events.request_activate,
		&surface->request_activate);
	surface->request_close.notify = xwayland_request_close;
	wl_signal_add(&xsurface->events.request_close,
		&surface->request_close);
}

static void xwayland_ready(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, xwayland_ready);
	wlr_xwayland_set_seat(server->xwayland, server->seat);
	wlr_log(WLR_INFO, "XWayland ready on DISPLAY=%s",
		server->xwayland->display_name);
}

bool xwayland_initialize(struct hyper_server *server) {
	wl_list_init(&server->xwayland_surfaces);
	server->xwayland = wlr_xwayland_create(server->wl_display,
		server->compositor, true);
	if (server->xwayland == NULL) {
		unsetenv("DISPLAY");
		return false;
	}
	server->new_xwayland_surface.notify = new_xwayland_surface;
	wl_signal_add(&server->xwayland->events.new_surface,
		&server->new_xwayland_surface);
	server->xwayland_ready.notify = xwayland_ready;
	wl_signal_add(&server->xwayland->events.ready, &server->xwayland_ready);
	if (setenv("DISPLAY", server->xwayland->display_name, true) != 0) {
		wlr_xwayland_destroy(server->xwayland);
		server->xwayland = NULL;
		return false;
	}
	return true;
}

void xwayland_finish(struct hyper_server *server) {
	if (server->xwayland == NULL) {
		return;
	}
	wl_list_remove(&server->new_xwayland_surface.link);
	wl_list_remove(&server->xwayland_ready.link);
	wlr_xwayland_destroy(server->xwayland);
	server->xwayland = NULL;
	unsetenv("DISPLAY");
}

#include "server.h"

struct hyper_session_lock_surface {
	struct wl_list link;
	struct hyper_server *server;
	struct wlr_session_lock_surface_v1 *lock_surface;
	struct wlr_scene_tree *container;
	struct wl_listener map;
	struct wl_listener destroy;
};

static void focus_lock_surface(struct hyper_server *server,
		struct wlr_surface *surface) {
	struct wlr_keyboard *keyboard = wlr_seat_get_keyboard(server->seat);
	if (keyboard != NULL) {
		wlr_seat_keyboard_notify_enter(server->seat, surface,
			keyboard->keycodes, keyboard->num_keycodes,
			&keyboard->modifiers);
	}
	text_input_set_focus(server, surface);
	protocols_update_shortcuts_inhibition(server);
}

void session_lock_raise(struct hyper_server *server) {
	if (server->session_locked && server->session_lock_tree != NULL) {
		wlr_scene_node_raise_to_top(&server->session_lock_tree->node);
	}
}

static void configure_lock_surface(
		struct hyper_session_lock_surface *surface) {
	struct wlr_box box;
	wlr_output_layout_get_box(surface->server->output_layout,
		surface->lock_surface->output, &box);
	if (box.width <= 0 || box.height <= 0) {
		return;
	}
	wlr_scene_node_set_position(&surface->container->node, box.x, box.y);
	wlr_session_lock_surface_v1_configure(surface->lock_surface,
		box.width, box.height);
}

void session_lock_update(struct hyper_server *server) {
	if (server->session_lock_tree == NULL) {
		return;
	}
	struct wlr_box box;
	wlr_output_layout_get_box(server->output_layout, NULL, &box);
	int width = box.width > 0 ? box.width : 1;
	int height = box.height > 0 ? box.height : 1;
	wlr_scene_node_set_position(&server->session_lock_background->node,
		box.x, box.y);
	wlr_scene_rect_set_size(server->session_lock_background, width, height);

	struct hyper_session_lock_surface *surface;
	wl_list_for_each(surface, &server->session_lock_surfaces, link) {
		configure_lock_surface(surface);
	}
	session_lock_raise(server);
}

static void lock_surface_map(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_session_lock_surface *surface =
		wl_container_of(listener, surface, map);
	focus_lock_surface(surface->server, surface->lock_surface->surface);
	session_lock_raise(surface->server);
}

static void lock_surface_destroy(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_session_lock_surface *surface =
		wl_container_of(listener, surface, destroy);
	struct hyper_server *server = surface->server;
	if (server->seat->keyboard_state.focused_surface ==
			surface->lock_surface->surface) {
		text_input_set_focus(server, NULL);
		wlr_seat_keyboard_notify_clear_focus(server->seat);
	}
	if (server->seat->pointer_state.focused_surface ==
			surface->lock_surface->surface) {
		wlr_seat_pointer_notify_clear_focus(server->seat);
	}
	wl_list_remove(&surface->map.link);
	wl_list_remove(&surface->destroy.link);
	wl_list_remove(&surface->link);
	wlr_scene_node_destroy(&surface->container->node);
	free(surface);
}

static void session_lock_new_surface(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, session_lock_new_surface);
	struct wlr_session_lock_surface_v1 *lock_surface = data;
	struct hyper_session_lock_surface *surface = calloc(1, sizeof(*surface));
	if (surface == NULL) {
		wlr_log(WLR_ERROR, "failed to track session-lock surface");
		return;
	}

	surface->server = server;
	surface->lock_surface = lock_surface;
	surface->container = wlr_scene_tree_create(server->session_lock_tree);
	if (surface->container == NULL ||
			wlr_scene_subsurface_tree_create(surface->container,
				lock_surface->surface) == NULL) {
		if (surface->container != NULL) {
			wlr_scene_node_destroy(&surface->container->node);
		}
		free(surface);
		wlr_log(WLR_ERROR, "failed to create session-lock scene surface");
		return;
	}

	surface->map.notify = lock_surface_map;
	wl_signal_add(&lock_surface->surface->events.map, &surface->map);
	surface->destroy.notify = lock_surface_destroy;
	wl_signal_add(&lock_surface->events.destroy, &surface->destroy);
	wl_list_insert(&server->session_lock_surfaces, &surface->link);
	configure_lock_surface(surface);
	session_lock_raise(server);
}

static void cleanup_lock_surfaces(struct hyper_server *server) {
	struct hyper_session_lock_surface *surface, *next;
	wl_list_for_each_safe(surface, next, &server->session_lock_surfaces, link) {
		wl_list_remove(&surface->map.link);
		wl_list_remove(&surface->destroy.link);
		wl_list_remove(&surface->link);
		wlr_scene_node_destroy(&surface->container->node);
		free(surface);
	}
}

static void detach_active_lock(struct hyper_server *server) {
	cleanup_lock_surfaces(server);
	if (server->session_lock != NULL) {
		wl_list_remove(&server->session_lock_new_surface.link);
		wl_list_remove(&server->session_lock_unlock.link);
		wl_list_remove(&server->session_lock_destroy.link);
		server->session_lock = NULL;
	}
}

static void restore_toplevel_focus(struct hyper_server *server) {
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

static void session_lock_unlock(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, session_lock_unlock);
	detach_active_lock(server);
	server->session_locked = false;
	wlr_scene_node_set_enabled(&server->session_lock_tree->node, false);
	wlr_seat_pointer_notify_clear_focus(server->seat);
	wlr_seat_keyboard_notify_clear_focus(server->seat);
	text_input_set_focus(server, NULL);
	restore_toplevel_focus(server);
	protocols_update_shortcuts_inhibition(server);
	wlr_log(WLR_INFO, "session unlocked");
}

static void session_lock_destroyed(struct wl_listener *listener, void *data) {
	(void)data;
	struct hyper_server *server =
		wl_container_of(listener, server, session_lock_destroy);
	detach_active_lock(server);
	/* Fail closed: the opaque lock tree stays enabled. A replacement locker
	 * may claim the abandoned lock and provide fresh authentication UI. */
	server->session_locked = true;
	wlr_seat_pointer_notify_clear_focus(server->seat);
	wlr_seat_keyboard_notify_clear_focus(server->seat);
	text_input_set_focus(server, NULL);
	protocols_update_shortcuts_inhibition(server);
	session_lock_raise(server);
	wlr_log(WLR_ERROR, "session locker disappeared; remaining locked");
}

static void new_session_lock(struct wl_listener *listener, void *data) {
	struct hyper_server *server =
		wl_container_of(listener, server, new_session_lock);
	struct wlr_session_lock_v1 *lock = data;
	if (server->session_lock != NULL) {
		wlr_log(WLR_ERROR, "rejecting a second active session locker");
		wlr_session_lock_v1_destroy(lock);
		return;
	}

	cleanup_lock_surfaces(server);
	server->session_lock = lock;
	server->session_locked = true;
	wlr_scene_node_set_enabled(&server->session_lock_tree->node, true);
	session_lock_update(server);

	struct wlr_surface *focused =
		server->seat->keyboard_state.focused_surface;
	struct wlr_xdg_toplevel *focused_toplevel = focused == NULL ? NULL :
		wlr_xdg_toplevel_try_from_wlr_surface(focused);
	if (focused_toplevel != NULL) {
		wlr_xdg_toplevel_set_activated(focused_toplevel, false);
	}
	struct wlr_xwayland_surface *focused_xwayland = focused == NULL ? NULL :
		wlr_xwayland_surface_try_from_wlr_surface(focused);
	if (focused_xwayland != NULL) {
		wlr_xwayland_surface_activate(focused_xwayland, false);
	}
	protocols_update_pointer_constraint(server, NULL);
	dnd_cancel(server);
	wlr_seat_pointer_notify_clear_focus(server->seat);
	wlr_seat_keyboard_notify_clear_focus(server->seat);
	text_input_set_focus(server, NULL);
	protocols_update_shortcuts_inhibition(server);

	server->session_lock_new_surface.notify = session_lock_new_surface;
	wl_signal_add(&lock->events.new_surface,
		&server->session_lock_new_surface);
	server->session_lock_unlock.notify = session_lock_unlock;
	wl_signal_add(&lock->events.unlock, &server->session_lock_unlock);
	server->session_lock_destroy.notify = session_lock_destroyed;
	wl_signal_add(&lock->events.destroy, &server->session_lock_destroy);
	wlr_session_lock_v1_send_locked(lock);
	wlr_log(WLR_INFO, "session locked");
}

bool session_lock_initialize(struct hyper_server *server) {
	server->session_lock_manager =
		wlr_session_lock_manager_v1_create(server->wl_display);
	server->session_lock_tree =
		wlr_scene_tree_create(&server->scene->tree);
	if (server->session_lock_manager == NULL ||
			server->session_lock_tree == NULL) {
		return false;
	}
	const float black[4] = {0.0f, 0.0f, 0.0f, 1.0f};
	server->session_lock_background = wlr_scene_rect_create(
		server->session_lock_tree, 1, 1, black);
	if (server->session_lock_background == NULL) {
		return false;
	}
	wl_list_init(&server->session_lock_surfaces);
	wlr_scene_node_set_enabled(&server->session_lock_tree->node, false);
	server->new_session_lock.notify = new_session_lock;
	wl_signal_add(&server->session_lock_manager->events.new_lock,
		&server->new_session_lock);
	return true;
}

void session_lock_finish(struct hyper_server *server) {
	detach_active_lock(server);
	wl_list_remove(&server->new_session_lock.link);
}
